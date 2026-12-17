import 'dart:convert';

import 'package:aushadhi_ai/data/gateway_ai_provider.dart';
import 'package:aushadhi_ai/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemTokenStore implements GatewayTokenStore {
  _MemTokenStore([this.token]);
  String? token;

  @override
  Future<String?> read() async => token;

  @override
  Future<void> write(String t) async {
    token = t;
  }

  @override
  Future<void> clear() async {
    token = null;
  }
}

const _base = 'https://gateway.example.test';

const _png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0];
const _m4a = [0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x4D, 0x34, 0x41, 0x20];
const _ogg = [0x4F, 0x67, 0x67, 0x53, 0, 2, 0, 0, 0, 0, 0, 0];

Map<String, dynamic> _proposalJson(String evidenceId) {
  const fields = [
    'medicine_label',
    'printed_strength',
    'recurrence_kind',
    'start_date',
    'end_date',
    'ongoing_explicit',
    'administrations.slot1.dose_quantity',
    'administrations.slot1.dose_unit',
    'administrations.slot1.route',
    'administrations.slot1.alert_local_time',
    'administrations.slot1.meal_relation',
  ];
  return {
    'schema_version': '1.1',
    'intent': 'capture',
    'detected_locale': 'en',
    'reply': 'Got it.',
    'drafts': [
      {
        'fields': {
          'medicine_label': 'Metformin',
          'printed_strength': '500 mg',
          'dose_quantity': '1',
          'dose_unit': 'tablet',
          'route': 'by mouth',
          'frequency': 'daily',
          'weekdays': null,
          'interval_days': null,
          'meal_relation': 'with',
          'meal': 'food',
          'duration_reported': '5 days',
          'start_date': '2026-12-01',
          'end_date': '2026-12-05',
          'ongoing_explicit': false,
          'alert_preference': '08:00',
          'recurrence_kind': 'daily',
          'administrations': [
            {
              'slot_ref': 'slot1',
              'dose_quantity': '1',
              'dose_unit': 'tablet',
              'route': 'by mouth',
              'reported_timing': 'with food',
              'meal_relation': 'with',
              'meal': 'food',
              'alert_local_time': '08:00',
              'evidence_ids': [evidenceId],
            }
          ],
        },
        'provenance': [
          for (final f in fields)
            {
              'field': f,
              'evidence_id': evidenceId,
              'source_kind': 'patient_report',
              'excerpt': 'x',
              'certainty': 'clear',
            }
        ],
        'identity_status': 'patient_reported',
        'missing_fields': [],
        'conflicts': [],
      }
    ],
    'clarifications': [],
    'flags': [],
    'draft_revision': 1,
    'evidence_snapshot_id': 'snap',
  };
}

AnalyzeRequest _req({
  String requestId = 'req-1',
  String text = 'Metformin 500 mg daily',
  List<String> media = const [],
}) =>
    AnalyzeRequest(
      requestId: requestId,
      draftRevision: 0,
      evidenceSnapshotId: 'snap',
      localeHint: 'en',
      text: text,
      mediaEvidenceIds: media,
    );

Matcher _aiError(String code) => throwsA(
      isA<AiProviderException>().having((e) => e.code, 'code', code),
    );

void main() {
  test('GatewayClient rejects non-https and malformed base URLs', () {
    final store = _MemTokenStore();
    Future<GatewayEvidence?> none(String id) async => null;
    expect(
      () => GatewayClient(
          baseUrl: 'http://gateway.example.test',
          tokenStore: store,
          mediaResolver: none),
      throwsArgumentError,
    );
    expect(
      () => GatewayClient(
          baseUrl: 'not a url', tokenStore: store, mediaResolver: none),
      throwsArgumentError,
    );
  });

  test('enroll posts invite + device id and stores the token', () async {
    final store = _MemTokenStore();
    late http.Request captured;
    final client = GatewayClient(
      baseUrl: '$_base/',
      tokenStore: store,
      mediaResolver: (_) async => null,
      httpClient: MockClient((request) async {
        captured = request;
        return http.Response(
            jsonEncode({'token': 'tok-1', 'expires_at': 'later'}), 200,
            headers: {'content-type': 'application/json'});
      }),
    );
    expect(await client.isEnrolled(), isFalse);
    await client.enroll(invite: 'inv-abc', deviceId: 'device-12345');
    expect(captured.method, 'POST');
    expect(captured.url.toString(), '$_base/v1/enroll');
    expect(jsonDecode(captured.body), {
      'invite': 'inv-abc',
      'device_id': 'device-12345',
    });
    expect(store.token, 'tok-1');
    expect(await client.isEnrolled(), isTrue);
  });

  test('enroll 401 maps to unauthorized and stores nothing', () async {
    final store = _MemTokenStore();
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: store,
      mediaResolver: (_) async => null,
      httpClient: MockClient(
          (_) async => http.Response(jsonEncode({'error': 'unauthorized'}), 401)),
    );
    await expectLater(
      client.enroll(invite: 'inv-abc', deviceId: 'device-12345'),
      _aiError('unauthorized'),
    );
    expect(store.token, isNull);
  });

  test('enroll 429 surfaces retry-after seconds', () async {
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore(),
      mediaResolver: (_) async => null,
      httpClient: MockClient((_) async => http.Response(
          jsonEncode({'error': 'rate_limited'}), 429,
          headers: {'retry-after': '42'})),
    );
    await expectLater(
      client.enroll(invite: 'inv-abc', deviceId: 'device-12345'),
      throwsA(isA<AiProviderException>()
          .having((e) => e.code, 'code', 'rate_limited')
          .having((e) => e.retryAfterSeconds, 'retryAfter', 42)),
    );
  });

  test('analyze without a token fails unauthorized before any network call',
      () async {
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore(),
      mediaResolver: (_) async => null,
      httpClient: MockClient((_) async =>
          throw StateError('network should not be called without a token')),
    );
    await expectLater(client.analyze(_req()), throwsA(isA<AiProviderException>()
        .having((e) => e.code, 'code', 'unauthorized')
        .having((e) => e.needsReenroll, 'needsReenroll', isTrue)));
  });

  test('analyze sends the contract body with text and sniffed media', () async {
    final store = _MemTokenStore('tok-1');
    late http.Request captured;
    final evidence = <String, GatewayEvidence>{
      'e-text': GatewayEvidence(kind: 'text', bytes: const [1, 2, 3]),
      'e-photo': GatewayEvidence(kind: 'photo', bytes: _png),
      'e-audio': GatewayEvidence(kind: 'audio', bytes: _m4a),
    };
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: store,
      mediaResolver: (id) async => evidence[id],
      httpClient: MockClient((request) async {
        captured = request;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
            jsonEncode(_proposalJson('text:${body['request_id']}')), 200);
      }),
    );
    final proposal = await client.analyze(
        _req(text: 'Metformin 500 mg', media: ['e-text', 'e-photo', 'e-audio']));
    expect(captured.method, 'POST');
    expect(captured.url.toString(), '$_base/v1/analyze');
    expect(captured.headers['authorization'], 'Bearer tok-1');
    expect(captured.headers['content-type'], contains('application/json'));
    expect(captured.headers['accept'], contains('application/json'));
    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    expect(body['schema_version'], '1.1');
    expect(body['request_id'], 'req-1');
    expect(body['draft_revision'], 0);
    expect(body['evidence_snapshot_id'], 'snap');
    expect(body['locale_hint'], 'en');
    expect(body['mode'], 'synthetic');
    expect(body['text'], 'Metformin 500 mg');
    expect(body['context'], isEmpty);
    expect(body['consent_version'], 'v1');
    final media = body['media'] as List;
    expect(media.length, 2, reason: 'text-kind evidence is never uploaded');
    expect(media[0], {
      'evidence_id': 'e-photo',
      'mime': 'image/png',
      'base64': base64Encode(_png),
    });
    expect(media[1], {
      'evidence_id': 'e-audio',
      'mime': 'audio/mp4',
      'base64': base64Encode(_m4a),
    });
    expect(proposal.intent, 'capture');
    expect(proposal.drafts, hasLength(1));
  });

  test('analyze remaps the gateway text evidence id to the real text id',
      () async {
    final evidence = <String, GatewayEvidence>{
      'e-text': GatewayEvidence(kind: 'text', bytes: const [1, 2, 3]),
    };
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (id) async => evidence[id],
      httpClient: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
            jsonEncode(_proposalJson('text:${body['request_id']}')), 200);
      }),
    );
    final p = await client.analyze(_req(media: ['e-text']));
    final draft = p.drafts.first;
    expect(draft.provenance, isNotEmpty);
    expect(draft.provenance.every((x) => x.evidenceId == 'e-text'), isTrue,
        reason: '${draft.provenance.map((x) => x.evidenceId).toList()}');
    expect(draft.fields.administrations.first.evidenceIds, ['e-text']);
    expect(p.draftRevision, 1);
    expect(p.evidenceSnapshotId, 'snap');
  });

  test('analyze remap falls back to the first media id for photo input',
      () async {
    final evidence = <String, GatewayEvidence>{
      'e-photo': GatewayEvidence(kind: 'photo', bytes: _png),
    };
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (id) async => evidence[id],
      httpClient: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
            jsonEncode(_proposalJson('text:${body['request_id']}')), 200);
      }),
    );
    final p = await client.analyze(_req(media: ['e-photo']));
    final draft = p.drafts.first;
    expect(draft.provenance.every((x) => x.evidenceId == 'e-photo'), isTrue);
    expect(draft.fields.administrations.first.evidenceIds, ['e-photo']);
  });

  test('analyze leaves ids untouched when there is no evidence to remap to',
      () async {
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (_) async => null,
      httpClient: MockClient(
          (_) async => http.Response(jsonEncode(_proposalJson('text:req-9')), 200)),
    );
    final p = await client.analyze(_req(requestId: 'req-9'));
    expect(p.drafts.first.provenance.first.evidenceId, 'text:req-9');
  });

  test('analyze 401 clears the token and signals re-enrollment', () async {
    final store = _MemTokenStore('tok-1');
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: store,
      mediaResolver: (_) async => null,
      httpClient: MockClient(
          (_) async => http.Response(jsonEncode({'error': 'unauthorized'}), 401)),
    );
    await expectLater(client.analyze(_req()), throwsA(isA<AiProviderException>()
        .having((e) => e.code, 'code', 'unauthorized')
        .having((e) => e.needsReenroll, 'needsReenroll', isTrue)));
    expect(store.token, isNull);
    expect(await client.isEnrolled(), isFalse);
  });

  test('analyze maps gateway error codes without retrying', () async {
    final cases = <({int status, String error})>[
      (status: 409, error: 'duplicate_request'),
      (status: 413, error: 'too_large'),
      (status: 422, error: 'invalid'),
      (status: 503, error: 'ai_unavailable'),
      (status: 504, error: 'ai_timeout'),
      (status: 429, error: 'busy'),
      (status: 429, error: 'quota_exceeded'),
    ];
    for (final c in cases) {
      var calls = 0;
      final client = GatewayClient(
        baseUrl: _base,
        tokenStore: _MemTokenStore('tok-1'),
        mediaResolver: (_) async => null,
        httpClient: MockClient((_) async {
          calls++;
          return http.Response(jsonEncode({'error': c.error}), c.status);
        }),
      );
      await expectLater(
        client.analyze(_req()),
        _aiError(c.error),
        reason: 'HTTP ${c.status} ${c.error}',
      );
      expect(calls, 1, reason: 'client never retries on its own');
    }
  });

  test('analyze 429 rate_limited carries retry-after seconds', () async {
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (_) async => null,
      httpClient: MockClient((_) async => http.Response(
          jsonEncode({'error': 'rate_limited'}), 429,
          headers: {'retry-after': '45'})),
    );
    await expectLater(
        client.analyze(_req()),
        throwsA(isA<AiProviderException>()
            .having((e) => e.code, 'code', 'rate_limited')
            .having((e) => e.retryAfterSeconds, 'retryAfter', 45)));
  });

  test('analyze malformed 200 replies map to malformed_output', () async {
    for (final payload in ['not json', '[]', '{"drafts": "nope"}']) {
      final client = GatewayClient(
        baseUrl: _base,
        tokenStore: _MemTokenStore('tok-1'),
        mediaResolver: (_) async => null,
        httpClient: MockClient((_) async => http.Response(payload, 200)),
      );
      await expectLater(client.analyze(_req()), _aiError('malformed_output'),
          reason: payload);
    }
  });

  test('analyze timeout maps to ai_timeout', () async {
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (_) async => null,
      requestTimeout: const Duration(milliseconds: 30),
      httpClient: MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return http.Response(jsonEncode(_proposalJson('text:req-1')), 200);
      }),
    );
    await expectLater(client.analyze(_req()), _aiError('ai_timeout'));
  });

  test('analyze network failure maps to network', () async {
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (_) async => null,
      httpClient: MockClient(
          (_) async => throw http.ClientException('offline')),
    );
    await expectLater(client.analyze(_req()), _aiError('network'));
  });

  test('analyze rejects text longer than the gateway cap before sending',
      () async {
    var calls = 0;
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (_) async => null,
      httpClient: MockClient((_) async {
        calls++;
        return http.Response(jsonEncode(_proposalJson('text:req-1')), 200);
      }),
    );
    await expectLater(client.analyze(_req(text: 'a' * 8001)),
        _aiError('too_large'));
    expect(calls, 0);
  });

  test('analyze rejects oversized or unsupported media before sending',
      () async {
    var calls = 0;
    final big = <String, GatewayEvidence>{
      'e-big': GatewayEvidence(
          kind: 'photo',
          bytes: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List<int>.filled(2 * 1024 * 1024, 0)]),
      'e-unknown': GatewayEvidence(kind: 'photo', bytes: const [1, 2, 3, 4]),
      'e-audio-long': GatewayEvidence(
          kind: 'audio', bytes: _ogg, durationSeconds: 61),
    };
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (id) async => big[id],
      httpClient: MockClient((_) async {
        calls++;
        return http.Response(jsonEncode(_proposalJson('text:req-1')), 200);
      }),
    );
    await expectLater(
        client.analyze(_req(media: ['e-big'])), _aiError('too_large'));
    await expectLater(client.analyze(_req(media: ['e-audio-long'])),
        _aiError('too_large'));
    expect(calls, 0);
    // Unrecognisable bytes are skipped fail-safe instead of sent with a guess.
    final p = await client.analyze(_req(media: ['e-unknown']));
    expect(p.drafts, hasLength(1));
    expect(calls, 1);
  });

  test('analyze rejects a body over the gateway byte cap', () async {
    var calls = 0;
    final bigImg = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List<int>.filled((2 * 1024 * 1024) - 8, 0)];
    final bigAud = [0x4F, 0x67, 0x67, 0x53, ...List<int>.filled((4 * 1024 * 1024) - 4, 0)];
    final evidence = <String, GatewayEvidence>{
      'p1': GatewayEvidence(kind: 'photo', bytes: bigImg),
      'p2': GatewayEvidence(kind: 'photo', bytes: bigImg),
      'a1': GatewayEvidence(kind: 'audio', bytes: bigAud),
    };
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (id) async => evidence[id],
      httpClient: MockClient((_) async {
        calls++;
        return http.Response(jsonEncode(_proposalJson('text:req-1')), 200);
      }),
    );
    await expectLater(
      client.analyze(_req(media: ['p1', 'p2', 'a1'])),
      _aiError('too_large'),
    );
    expect(calls, 0);
  });

  test('analyze forwards audio duration_seconds when provided', () async {
    late http.Request captured;
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (id) async => GatewayEvidence(
          kind: 'audio', bytes: _ogg, durationSeconds: 30),
      httpClient: MockClient((request) async {
        captured = request;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
            jsonEncode(_proposalJson('text:${body['request_id']}')), 200);
      }),
    );
    await client.analyze(_req(media: ['e-audio']));
    final body = jsonDecode(captured.body) as Map<String, dynamic>;
    final media = (body['media'] as List).single as Map<String, dynamic>;
    expect(media['mime'], 'audio/ogg');
    expect(media['duration_seconds'], 30);
  });

  test('analyze rejects more media than the gateway allows', () async {
    var calls = 0;
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (_) async => GatewayEvidence(kind: 'photo', bytes: _png),
      httpClient: MockClient((_) async {
        calls++;
        return http.Response(jsonEncode(_proposalJson('text:req-1')), 200);
      }),
    );
    await expectLater(
        client.analyze(_req(media: ['a', 'b', 'c'])), _aiError('too_large'));
    expect(calls, 0);
  });

  test('sniffGatewayMime identifies only the gateway allow-list', () {
    expect(sniffGatewayMime(_png), 'image/png');
    expect(sniffGatewayMime(const [0xFF, 0xD8, 0xFF, 0xE0]), 'image/jpeg');
    expect(
        sniffGatewayMime(const [
          0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50, //
        ]),
        'image/webp');
    expect(sniffGatewayMime(_m4a), 'audio/mp4');
    expect(sniffGatewayMime(_ogg), 'audio/ogg');
    expect(
        sniffGatewayMime(const [
          0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x41, 0x56, 0x45, //
        ]),
        'audio/wav');
    expect(sniffGatewayMime(const [0x66, 0x4C, 0x61, 0x43]), 'audio/flac');
    expect(sniffGatewayMime(const [0x49, 0x44, 0x33, 3, 0]), 'audio/mpeg');
    expect(sniffGatewayMime(const [0xFF, 0xFB, 0x90, 0x00]), 'audio/mpeg');
    expect(sniffGatewayMime(const [0xFF, 0xF1, 0x50, 0x80]), 'audio/aac');
    expect(sniffGatewayMime(const [1, 2, 3]), isNull);
    expect(sniffGatewayMime(const []), isNull);
  });

  test('revoke posts the bearer token and clears it, even on failure', () async {
    final store = _MemTokenStore('tok-1');
    late http.Request captured;
    final ok = GatewayClient(
      baseUrl: _base,
      tokenStore: store,
      mediaResolver: (_) async => null,
      httpClient: MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );
    await ok.revoke();
    expect(captured.method, 'POST');
    expect(captured.url.toString(), '$_base/v1/revoke');
    expect(captured.headers['authorization'], 'Bearer tok-1');
    expect(store.token, isNull);

    final failing = _MemTokenStore('tok-2');
    final down = GatewayClient(
      baseUrl: _base,
      tokenStore: failing,
      mediaResolver: (_) async => null,
      httpClient: MockClient((_) async => throw http.ClientException('offline')),
    );
    await down.revoke();
    expect(failing.token, isNull);

    var calls = 0;
    final none = _MemTokenStore();
    final idle = GatewayClient(
      baseUrl: _base,
      tokenStore: none,
      mediaResolver: (_) async => null,
      httpClient: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    await idle.revoke();
    expect(calls, 0);
  });

  test('GatewayAiProvider delegates to the client behind AiProvider', () async {
    final client = GatewayClient(
      baseUrl: _base,
      tokenStore: _MemTokenStore('tok-1'),
      mediaResolver: (_) async => null,
      httpClient: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
            jsonEncode(_proposalJson('text:${body['request_id']}')), 200);
      }),
    );
    final provider = GatewayAiProvider(client: client);
    expect(provider, isA<AiProvider>());
    final p = await provider.analyze(_req());
    expect(p.intent, 'capture');
  });
}
