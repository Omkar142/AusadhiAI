import 'dart:convert';

import 'package:aushadhi_ai/app_controller.dart';
import 'package:aushadhi_ai/data/gateway_ai_provider.dart';
import 'package:aushadhi_ai/data/repository.dart';
import 'package:aushadhi_ai/data/vault.dart';
import 'package:aushadhi_ai/domain/mock_ai_provider.dart';
import 'package:aushadhi_ai/features/chat_screen.dart';
import 'package:aushadhi_ai/platform/alarm_scheduler.dart';
import 'package:flutter/material.dart';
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

class _Harness {
  _Harness(this.controller, this.tokenStore, this.alarms);
  final AppController controller;
  final _MemTokenStore tokenStore;
  final FakeAlarmScheduler alarms;
}

Future<_Harness> _gatewayController({
  required Future<http.Response> Function(http.Request) handler,
  String? initialToken,
  bool pingSucceeds = true,
}) async {
  final alarms = FakeAlarmScheduler();
  final store = MemoryByteStore();
  final vault = Vault(generateKeyBytes(), store);
  final files = <String, List<int>>{};
  final tokenStore = _MemTokenStore(initialToken);
  late AppController c;
  final client = GatewayClient(
    baseUrl: _base,
    tokenStore: tokenStore,
    mediaResolver: (id) => c.resolveEvidence(id),
    httpClient: MockClient((req) async {
      if (pingSucceeds && req.url.path == '/v1/analyze') {
        try {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if ((body['request_id'] as String?)?.startsWith('verify-') ??
              false) {
            return http.Response(
                jsonEncode(_proposalJson('text:${body['request_id']}')),
                200);
          }
        } catch (_) {}
      }
      return handler(req);
    }),
  );
  c = AppController(
    repo: VaultRepository(vault),
    vault: vault,
    ai: const MockAiProvider(),
    gateway: client,
    alarms: alarms,
    timeZoneId: 'Asia/Kolkata',
    writeEvidence: (id, bytes) async {
      files['$id.enc'] = await vault.encryptMedia(bytes);
      return '$id.enc';
    },
    readEvidence: (name) async => files[name],
  );
  await c.init();
  await c.completeOnboarding('Test User', 'en');
  return _Harness(c, tokenStore, alarms);
}

String _lastAssistantText(AppController c) {
  for (final m in c.messages.reversed) {
    if (m['role'] == 'assistant') return m['text'].toString();
  }
  return '';
}

void main() {
  testWidgets('chat shows one-tap Connect AI when disconnected (no Settings)',
      (tester) async {
    final h = await _gatewayController(
      handler: (req) async => http.Response('{"ok":true}', 404),
    );
    expect(h.controller.gateway, isNotNull);
    expect(h.controller.connectedAiActive, isFalse);
    await tester.pumpWidget(MaterialApp(home: ChatScreen(controller: h.controller)));
    await tester.pumpAndSettle();
    expect(find.text('Connect AI'), findsOneWidget,
        reason: 'real users must connect from Chat with one tap');
  });

  test('quickConnect succeeds via /v1/quick-enroll, no invite needed', () async {
    var sawQuick = false;
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/quick-enroll') {
          sawQuick = true;
          return http.Response(
              jsonEncode({'token': 'tok-quick-1', 'expires_at': 1}), 200);
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    expect(await h.controller.quickConnect(), isTrue);
    expect(sawQuick, isTrue);
    expect(h.controller.connectedAiActive, isTrue);
    expect(h.tokenStore.token, 'tok-quick-1');
  });

  test('quickConnect falls back with honest message when server-disabled', () async {
    final h = await _gatewayController(
      handler: (req) async => http.Response('{"error":"not_found"}', 404),
    );
    expect(await h.controller.quickConnect(), isFalse);
    expect(h.controller.connectedAiActive, isFalse);
    expect(h.controller.gatewayError, contains('Settings'));
  });

  test('quickConnect stays honest when verify-ping fails (no false Connected)', () async {
    final h = await _gatewayController(
      pingSucceeds: false,
      handler: (req) async {
        if (req.url.path == '/v1/quick-enroll') {
          return http.Response(
              jsonEncode({'token': 'tok-quick-1', 'expires_at': 1}), 200);
        }
        if (req.url.path == '/v1/analyze') {
          return http.Response('{"error":"ai_unavailable"}', 503);
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    expect(await h.controller.quickConnect(), isFalse,
        reason: 'badge must never claim Connected before analyze works');
    expect(h.controller.connectedAiActive, isFalse);
    expect(h.controller.gatewayError, contains('Saathi'),
        reason: 'error copy uses the friendlier name');
  });

  test('init restores connected gateway when a token already exists', () async {
    final h = await _gatewayController(
      initialToken: 'tok-existing',
      handler: (req) async => http.Response('{"ok":true}', 200),
    );
    expect(h.controller.gatewayConnected, isTrue);
    expect(h.controller.connectedAiActive, isTrue);
    expect(h.controller.ai, isA<GatewayAiProvider>());
  });

  test('init stays on mock when no token exists', () async {
    final h = await _gatewayController(
      handler: (req) async => http.Response('{"ok":true}', 200),
    );
    expect(h.controller.gatewayConnected, isFalse);
    expect(h.controller.connectedAiActive, isFalse);
    expect(h.controller.ai, isA<MockAiProvider>());
  });

  test('connectGateway enrolls, persists device id, and switches ai', () async {
    final deviceIds = <String>[];
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/enroll') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          deviceIds.add(body['device_id'].toString());
          expect(body['invite'], 'invite-1234567890');
          return http.Response(
              jsonEncode({'token': 'tok-1', 'expires_at': 'x'}), 200);
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    final ok = await h.controller.connectGateway('  invite-1234567890  ');
    expect(ok, isTrue);
    expect(h.tokenStore.token, 'tok-1');
    expect(h.controller.gatewayConnected, isTrue);
    expect(h.controller.connectedAiActive, isTrue);
    expect(h.controller.ai, isA<GatewayAiProvider>());
    expect(h.controller.gatewayError, isNull);
    expect(deviceIds.single,
        matches(RegExp(r'^[A-Za-z0-9._-]{8,128}$')));
    final data = await h.controller.repo.load();
    final settings = data['settings'] as Map;
    expect(settings['gateway_device_id'], deviceIds.single);
  });

  test('connectGateway reuses the persisted device id on reconnect', () async {
    final deviceIds = <String>[];
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/enroll') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          deviceIds.add(body['device_id'].toString());
          return http.Response(
              jsonEncode({'token': 'tok-1', 'expires_at': 'x'}), 200);
        }
        if (req.url.path == '/v1/revoke') {
          return http.Response('{"ok":true}', 200);
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    expect(await h.controller.connectGateway('invite-1234567890'), isTrue);
    await h.controller.disconnectGateway();
    expect(await h.controller.connectGateway('invite-1234567890'), isTrue);
    expect(deviceIds.length, 2);
    expect(deviceIds[1], deviceIds[0]);
  });

  test('connectGateway rejects an empty invite without a network call', () async {
    var calls = 0;
    final h = await _gatewayController(
      handler: (req) async {
        calls++;
        return http.Response('{"ok":true}', 200);
      },
    );
    final ok = await h.controller.connectGateway('   ');
    expect(ok, isFalse);
    expect(calls, 0);
    expect(h.controller.gatewayError, contains('Paste the invite'));
    expect(h.controller.gatewayConnected, isFalse);
  });

  test('connectGateway maps a rejected invite to a friendly error', () async {
    final h = await _gatewayController(
      handler: (req) async =>
          http.Response('{"error":"unauthorized"}', 401),
    );
    final ok = await h.controller.connectGateway('invite-1234567890');
    expect(ok, isFalse);
    expect(h.controller.gatewayConnected, isFalse);
    expect(h.controller.gatewayError, contains('Invite'));
    expect(h.tokenStore.token, isNull);
  });

  test('connectGateway maps rate limiting with retry-after', () async {
    final h = await _gatewayController(
      handler: (req) async => http.Response(
        '{"error":"rate_limited"}',
        429,
        headers: const {'retry-after': '120'},
      ),
    );
    final ok = await h.controller.connectGateway('invite-1234567890');
    expect(ok, isFalse);
    expect(h.controller.gatewayError, contains('2 minutes'));
  });

  test('full gateway flow remaps text evidence and passes safety policy',
      () async {
    Map<String, dynamic>? analyzeBody;
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/enroll') {
          return http.Response(
              jsonEncode({'token': 'tok-1', 'expires_at': 'x'}), 200);
        }
        if (req.url.path == '/v1/analyze') {
          analyzeBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(_proposalJson('text:${analyzeBody!['request_id']}')),
            200,
          );
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    expect(await h.controller.connectGateway('invite-1234567890'), isTrue);
    await h.controller.sendText('Metformin 500 mg daily');

    expect(analyzeBody, isNotNull);
    expect(analyzeBody!['mode'], 'synthetic');
    expect(analyzeBody!['consent_version'], 'v1');
    expect(analyzeBody!['text'], 'Metformin 500 mg daily');
    expect(analyzeBody!['media'], isEmpty);

    expect(h.controller.connectedAiActive, isTrue);
    expect(h.controller.pendingDraft, isNotNull);
    expect(h.controller.canConfirm, isTrue,
        reason: '${h.controller.pendingBlockers}');
    final textEvidence = h.controller.evidence
        .firstWhere((e) => e['kind'] == 'text');
    final evId = textEvidence['id'].toString();
    final draft = h.controller.pendingDraft!;
    expect(
      draft.provenance.every((x) => x.evidenceId == evId),
      isTrue,
      reason: '${draft.provenance.map((x) => x.evidenceId).toList()}',
    );
    expect(
      draft.fields.administrations.single.evidenceIds,
      [evId],
    );
    // The user's original message stays in the thread.
    expect(
      h.controller.messages.any((m) =>
          m['role'] == 'user' && m['text'] == 'Metformin 500 mg daily'),
      isTrue,
    );
  });

  test('401 during analyze reverts to mock, clears token, keeps message',
      () async {
    var analyzeCalls = 0;
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/enroll') {
          return http.Response(
              jsonEncode({'token': 'tok-1', 'expires_at': 'x'}), 200);
        }
        if (req.url.path == '/v1/analyze') {
          analyzeCalls++;
          return http.Response('{"error":"unauthorized"}', 401);
        }
        return http.Response('{"ok":true}', 200);
      },
    );
    expect(await h.controller.connectGateway('invite-1234567890'), isTrue);
    await h.controller.sendText('Metformin 500 mg daily');

    expect(h.controller.gatewayConnected, isFalse);
    expect(h.controller.connectedAiActive, isFalse);
    expect(h.controller.ai, isA<MockAiProvider>());
    expect(h.tokenStore.token, isNull);
    expect(h.controller.pendingDraft, isNull);
    expect(_lastAssistantText(h.controller), contains('set up again'));
    expect(
      h.controller.messages.any((m) =>
          m['role'] == 'user' && m['text'] == 'Metformin 500 mg daily'),
      isTrue,
    );
    // A re-enroll failure must not be retryable as the same request.
    final callsBefore = analyzeCalls;
    await h.controller.retryLastFailed();
    expect(analyzeCalls, callsBefore);
  });

  test('503 during analyze is retryable and a retry can succeed', () async {
    var analyzeCalls = 0;
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/enroll') {
          return http.Response(
              jsonEncode({'token': 'tok-1', 'expires_at': 'x'}), 200);
        }
        if (req.url.path == '/v1/analyze') {
          analyzeCalls++;
          if (analyzeCalls == 1) {
            return http.Response('{"error":"ai_unavailable"}', 503);
          }
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(_proposalJson('text:${body['request_id']}')),
            200,
          );
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    expect(await h.controller.connectGateway('invite-1234567890'), isTrue);
    await h.controller.sendText('Metformin 500 mg daily');

    expect(h.controller.connectedAiActive, isTrue);
    expect(h.controller.pendingDraft, isNull);
    expect(_lastAssistantText(h.controller), contains('busy right now'));

    await h.controller.retryLastFailed();
    expect(analyzeCalls, 2);
    expect(h.controller.pendingDraft, isNotNull);
    expect(h.controller.canConfirm, isTrue,
        reason: '${h.controller.pendingBlockers}');
  });

  test('429 rate_limited surfaces retry-after and keeps the connection',
      () async {
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/enroll') {
          return http.Response(
              jsonEncode({'token': 'tok-1', 'expires_at': 'x'}), 200);
        }
        if (req.url.path == '/v1/analyze') {
          return http.Response(
            '{"error":"rate_limited"}',
            429,
            headers: const {'retry-after': '45'},
          );
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    expect(await h.controller.connectGateway('invite-1234567890'), isTrue);
    await h.controller.sendText('Metformin 500 mg daily');

    expect(_lastAssistantText(h.controller), contains('45 seconds'));
    expect(h.controller.pendingDraft, isNull);
    expect(h.controller.connectedAiActive, isTrue);
    expect(h.tokenStore.token, 'tok-1');
  });

  test('disconnectGateway revokes and returns to the on-device demo', () async {
    var revokeCalls = 0;
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/enroll') {
          return http.Response(
              jsonEncode({'token': 'tok-1', 'expires_at': 'x'}), 200);
        }
        if (req.url.path == '/v1/revoke') {
          revokeCalls++;
          return http.Response('{"ok":true}', 200);
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    expect(await h.controller.connectGateway('invite-1234567890'), isTrue);
    await h.controller.disconnectGateway();

    expect(revokeCalls, 1);
    expect(h.tokenStore.token, isNull);
    expect(h.controller.gatewayConnected, isFalse);
    expect(h.controller.connectedAiActive, isFalse);
    expect(h.controller.ai, isA<MockAiProvider>());
    expect(h.controller.notice, contains('Disconnected'));
  });

  test('resolveEvidence returns decrypted bytes and null for unknown ids',
      () async {
    final h = await _gatewayController(
      handler: (req) async {
        if (req.url.path == '/v1/enroll') {
          return http.Response(
              jsonEncode({'token': 'tok-1', 'expires_at': 'x'}), 200);
        }
        if (req.url.path == '/v1/analyze') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(_proposalJson('text:${body['request_id']}')),
            200,
          );
        }
        return http.Response('{"ok":true}', 404);
      },
    );
    expect(await h.controller.connectGateway('invite-1234567890'), isTrue);
    await h.controller.sendText('Metformin 500 mg daily');

    expect(await h.controller.resolveEvidence('does-not-exist'), isNull);
    final evId = h.controller.evidence
        .firstWhere((e) => e['kind'] == 'text')['id']!
        .toString();
    final resolved = await h.controller.resolveEvidence(evId);
    expect(resolved, isNotNull);
    expect(resolved!.kind, 'text');
    expect(utf8.decode(resolved.bytes), 'Metformin 500 mg daily');
  });

  test('without a gateway client connect stays on-device only', () async {
    final alarms = FakeAlarmScheduler();
    final store = MemoryByteStore();
    final vault = Vault(generateKeyBytes(), store);
    final files = <String, List<int>>{};
    final c = AppController(
      repo: VaultRepository(vault),
      vault: vault,
      ai: const MockAiProvider(),
      alarms: alarms,
      timeZoneId: 'Asia/Kolkata',
      writeEvidence: (id, bytes) async {
        files['$id.enc'] = await vault.encryptMedia(bytes);
        return '$id.enc';
      },
      readEvidence: (name) async => files[name],
    );
    await c.init();
    await c.completeOnboarding('Test User', 'en');

    final ok = await c.connectGateway('invite-1234567890');
    expect(ok, isFalse);
    expect(c.gatewayError, contains('on-device only'));
    expect(c.connectedAiActive, isFalse);
    expect(c.ai, isA<MockAiProvider>());
  });
}
