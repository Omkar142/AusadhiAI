import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../domain/models.dart';

/// Client-side mirror of the gateway caps (services/gateway/src/validate.js)
/// so oversized requests are rejected before anything leaves the phone.
const int maxGatewayTextChars = 8000;
const int maxGatewayBodyBytes = 10 * 1024 * 1024;
const int maxGatewayImageBytes = 2 * 1024 * 1024;
const int maxGatewayAudioBytes = 4 * 1024 * 1024;
const int maxGatewayImages = 2;
const int maxGatewayAudio = 1;
const int maxGatewayMedia = 3;
const double maxGatewayAudioSeconds = 60;

/// Encrypted evidence payload resolved for upload. MIME type is always
/// sniffed from bytes, never trusted from a filename or stored label.
class GatewayEvidence {
  const GatewayEvidence({
    this.kind,
    required this.bytes,
    this.durationSeconds,
  });
  final String? kind;
  final List<int> bytes;
  final double? durationSeconds;
}

typedef MediaResolver = Future<GatewayEvidence?> Function(String evidenceId);

abstract interface class GatewayTokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> clear();
}

/// Stores the gateway bearer token in Android Keystore-backed secure storage.
class SecureGatewayTokenStore implements GatewayTokenStore {
  SecureGatewayTokenStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();
  static const _key = 'aushadhi_gateway_token_v1';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// Identifies only the MIME types the gateway accepts and verifies the same
/// way (magic bytes). Anything else returns null so callers skip it fail-safe.
String? sniffGatewayMime(List<int> b) {
  bool starts(List<int> prefix, [int at = 0]) {
    if (b.length < at + prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (b[at + i] != prefix[i]) return false;
    }
    return true;
  }

  if (starts(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return 'image/png';
  }
  if (starts(const [0x52, 0x49, 0x46, 0x46]) &&
      starts(const [0x57, 0x45, 0x42, 0x50], 8)) {
    return 'image/webp';
  }
  if (starts(const [0x66, 0x74, 0x79, 0x70], 4)) return 'audio/mp4';
  if (starts(const [0x4F, 0x67, 0x67, 0x53])) return 'audio/ogg';
  if (starts(const [0x52, 0x49, 0x46, 0x46]) &&
      starts(const [0x57, 0x41, 0x56, 0x45], 8)) {
    return 'audio/wav';
  }
  if (starts(const [0x66, 0x4C, 0x61, 0x43])) return 'audio/flac';
  if (starts(const [0x49, 0x44, 0x33])) return 'audio/mpeg';
  if (b.length >= 2 && b[0] == 0xFF && (b[1] & 0xF6) == 0xF0) {
    return 'audio/aac';
  }
  if (b.length >= 2 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) {
    return 'audio/mpeg';
  }
  return null;
}

String _normalizeBaseUrl(String baseUrl) {
  final uri = Uri.tryParse(baseUrl);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw ArgumentError.value(baseUrl, 'baseUrl', 'Gateway URL must be https');
  }
  return baseUrl.replaceAll(RegExp(r'/+$'), '');
}

String? _errorCode(http.Response res) {
  try {
    final j = jsonDecode(res.body);
    if (j is Map && j['error'] is String) return j['error'] as String;
  } catch (_) {
    // Non-JSON error body: fall back to status-only mapping.
  }
  return null;
}

class GatewayClient {
  GatewayClient({
    required String baseUrl,
    required this.tokenStore,
    required this.mediaResolver,
    http.Client? httpClient,
    this.consentVersion = 'v1',
    this.mode = 'synthetic',
    this.requestTimeout = const Duration(seconds: 70),
    this.enrollTimeout = const Duration(seconds: 20),
  })  : httpClient = httpClient ?? http.Client(),
        _base = _normalizeBaseUrl(baseUrl);

  final GatewayTokenStore tokenStore;
  final MediaResolver mediaResolver;
  final http.Client httpClient;
  final String consentVersion;
  final String mode;
  final Duration requestTimeout;
  final Duration enrollTimeout;
  final String _base;

  Future<bool> isEnrolled() async {
    final token = await tokenStore.read();
    return token != null && token.isNotEmpty;
  }

  Uri _url(String path) => Uri.parse('$_base$path');

  /// One-tap connect (no invite typing): posts device_id to
  /// /v1/quick-enroll. Gateway must have QUICK_ENROLL=1; otherwise the
  /// server answers 404 and the caller falls back to invite enroll.
  Future<void> quickEnroll({required String deviceId}) async {
    final http.Response res;
    try {
      res = await httpClient.post(
        _url('/v1/quick-enroll'),
        headers: const {
          'content-type': 'application/json; charset=utf-8',
          'accept': 'application/json',
        },
        body: jsonEncode({'device_id': deviceId}),
      ).timeout(enrollTimeout);
    } on TimeoutException {
      throw const AiProviderException('network',
          message: 'Connection timed out');
    } catch (_) {
      throw const AiProviderException('network');
    }
    if (res.statusCode == 200) {
      String? token;
      try {
        final j = jsonDecode(res.body);
        if (j is Map && j['token'] is String) token = j['token'] as String;
      } catch (_) {
        token = null;
      }
      if (token == null || token.isEmpty) {
        throw const AiProviderException('malformed_output',
            message: 'Connect reply was not understandable');
      }
      await tokenStore.write(token);
      return;
    }
    final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
    switch (res.statusCode) {
      case 404:
        throw const AiProviderException('quick_disabled');
      case 401:
      case 422:
        throw const AiProviderException('invalid');
      case 429:
        throw AiProviderException('rate_limited',
            retryAfterSeconds: retryAfter);
      default:
        if (res.statusCode >= 500) {
          throw const AiProviderException('ai_unavailable');
        }
        throw const AiProviderException('network');
    }
  }

  /// Verify a freshly stored token can actually analyze (one tiny
  /// ping). Prevents the false "Connected" state where enroll succeeds
  /// but analyze then fails quota/503/token-store on real phones.
  /// Returns true only on a 200 proposal response.
  Future<bool> verifyToken() async {
    try {
      await analyze(AnalyzeRequest(
        requestId: 'verify-${DateTime.now().microsecondsSinceEpoch}',
        draftRevision: 0,
        evidenceSnapshotId: 'verify-1',
        localeHint: 'en',
        text: 'ping',
        mediaEvidenceIds: const [],
      ));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> enroll({required String invite, required String deviceId}) async {
    final http.Response res;
    try {
      res = await httpClient.post(
        _url('/v1/enroll'),
        headers: const {
          'content-type': 'application/json; charset=utf-8',
          'accept': 'application/json',
        },
        body: jsonEncode({'invite': invite, 'device_id': deviceId}),
      ).timeout(enrollTimeout);
    } on TimeoutException {
      throw const AiProviderException('network',
          message: 'Connection timed out');
    } catch (_) {
      throw const AiProviderException('network');
    }
    if (res.statusCode == 200) {
      String? token;
      try {
        final j = jsonDecode(res.body);
        if (j is Map && j['token'] is String) token = j['token'] as String;
      } catch (_) {
        token = null;
      }
      if (token == null || token.isEmpty) {
        throw const AiProviderException('malformed_output',
            message: 'Enrollment reply was not understandable');
      }
      await tokenStore.write(token);
      return;
    }
    final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
    switch (res.statusCode) {
      case 401:
        throw const AiProviderException('unauthorized',
            message: 'Invite not accepted');
      case 422:
        throw const AiProviderException('invalid');
      case 429:
        throw AiProviderException('rate_limited',
            retryAfterSeconds: retryAfter);
      default:
        if (res.statusCode >= 500) {
          throw const AiProviderException('ai_unavailable');
        }
        throw const AiProviderException('network');
    }
  }

  /// Best-effort server revoke; the local token is always cleared.
  Future<void> revoke() async {
    try {
      final token = await tokenStore.read();
      if (token != null && token.isNotEmpty) {
        await httpClient.post(
          _url('/v1/revoke'),
          headers: {
            'authorization': 'Bearer $token',
            'content-type': 'application/json; charset=utf-8',
            'accept': 'application/json',
          },
          body: '{}',
        ).timeout(enrollTimeout);
      }
    } catch (_) {
      // Best-effort server revoke; the local token is always cleared.
    } finally {
      await tokenStore.clear();
    }
  }

  Future<Proposal> analyze(AnalyzeRequest request) async {
    final token = await tokenStore.read();
    if (token == null || token.isEmpty) {
      throw const AiProviderException('unauthorized',
          message: 'Not connected');
    }
    final text = (request.text ?? '').trim();
    if (text.length > maxGatewayTextChars) {
      throw const AiProviderException('too_large',
          message: 'Text is over the gateway limit');
    }

    var images = 0;
    var audios = 0;
    final media = <Map<String, dynamic>>[];
    for (final id in request.mediaEvidenceIds) {
      GatewayEvidence? ev;
      try {
        ev = await mediaResolver(id);
      } catch (_) {
        ev = null;
      }
      if (ev == null || ev.kind == 'text') continue;
      if (ev.kind != 'photo' && ev.kind != 'audio') continue;
      final mime = sniffGatewayMime(ev.bytes);
      if (mime == null) continue;
      final isImage = mime.startsWith('image/');
      final isAudio = mime.startsWith('audio/');
      if (ev.kind == 'photo' && !isImage) continue;
      if (ev.kind == 'audio' && !isAudio) continue;
      if (isImage) {
        images++;
        if (images > maxGatewayImages ||
            ev.bytes.isEmpty ||
            ev.bytes.length > maxGatewayImageBytes) {
          throw const AiProviderException('too_large',
              message: 'Image is over the gateway limit');
        }
      } else if (isAudio) {
        audios++;
        if (audios > maxGatewayAudio ||
            ev.bytes.isEmpty ||
            ev.bytes.length > maxGatewayAudioBytes ||
            (ev.durationSeconds != null &&
                ev.durationSeconds! > maxGatewayAudioSeconds)) {
          throw const AiProviderException('too_large',
              message: 'Recording is over the gateway limit');
        }
      }
      final item = <String, dynamic>{
        'evidence_id': id,
        'mime': mime,
        'base64': base64Encode(ev.bytes),
      };
      if (ev.durationSeconds != null) {
        item['duration_seconds'] = ev.durationSeconds;
      }
      media.add(item);
    }
    if (media.length > maxGatewayMedia) {
      throw const AiProviderException('too_large',
          message: 'Too many attachments');
    }

    final body = <String, dynamic>{
      'schema_version': Proposal.schemaVersion,
      'request_id': request.requestId,
      'draft_revision': request.draftRevision,
      'evidence_snapshot_id': request.evidenceSnapshotId,
      'locale_hint': request.localeHint,
      'mode': mode,
      'text': text,
      'media': media,
      'context': const [],
      'consent_version': consentVersion,
    };
    final encoded = utf8.encode(jsonEncode(body));
    if (encoded.length > maxGatewayBodyBytes) {
      throw const AiProviderException('too_large',
          message: 'Request is over the gateway limit');
    }

    final http.Response res;
    try {
      res = await httpClient.post(
        _url('/v1/analyze'),
        headers: {
          'authorization': 'Bearer $token',
          'content-type': 'application/json; charset=utf-8',
          'accept': 'application/json',
        },
        body: encoded,
      ).timeout(requestTimeout);
    } on TimeoutException {
      throw const AiProviderException('ai_timeout');
    } on http.ClientException {
      throw const AiProviderException('network');
    } catch (_) {
      throw const AiProviderException('network');
    }

    if (res.statusCode != 200) {
      final serverError = _errorCode(res);
      final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
      switch (res.statusCode) {
        case 401:
          await tokenStore.clear();
          throw const AiProviderException('unauthorized',
              message: 'Re-enrollment required');
        case 409:
          throw const AiProviderException('duplicate_request');
        case 413:
          throw const AiProviderException('too_large');
        case 422:
          throw AiProviderException('invalid', message: serverError);
        case 429:
          final code = serverError == 'busy' || serverError == 'quota_exceeded'
              ? serverError!
              : 'rate_limited';
          throw AiProviderException(code, retryAfterSeconds: retryAfter);
        case 503:
          throw const AiProviderException('ai_unavailable');
        case 504:
          throw const AiProviderException('ai_timeout');
        default:
          if (res.statusCode >= 500) {
            throw const AiProviderException('ai_unavailable');
          }
          throw AiProviderException('invalid', message: serverError);
      }
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(res.body);
    } catch (_) {
      throw const AiProviderException('malformed_output',
          message: 'Reply was not valid JSON');
    }
    if (decoded is! Map) {
      throw const AiProviderException('malformed_output',
          message: 'Reply was not an object');
    }
    final Proposal proposal;
    try {
      proposal = Proposal.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      throw const AiProviderException('malformed_output',
          message: 'Reply did not match the proposal shape');
    }
    final target = request.mediaEvidenceIds.isEmpty
        ? null
        : request.mediaEvidenceIds.first;
    return target == null
        ? proposal
        : _applyEvidenceRemap(proposal, request.requestId, target);
  }
}

/// The gateway/Gemini cites typed text as `text:<requestId>`; the app records
/// text evidence under a local evidence id. Remap before SafetyPolicy checks
/// provenance against known evidence ids.
Proposal _applyEvidenceRemap(Proposal p, String requestId, String target) {
  final cite = 'text:$requestId';
  final drafts = <ProposalDraft>[];
  for (final d in p.drafts) {
    final provenance = d.provenance.map((x) {
      if (x.evidenceId != cite) return x;
      return FieldProvenance(
        field: x.field,
        evidenceId: target,
        sourceKind: x.sourceKind,
        excerpt: x.excerpt,
        certainty: x.certainty,
      );
    }).toList();
    var fields = d.fields;
    if (fields.administrations.any((a) => a.evidenceIds.contains(cite))) {
      fields = fields.copyWith(
        administrations: fields.administrations.map((a) {
          if (!a.evidenceIds.contains(cite)) return a;
          return AdministrationSlot(
            slotRef: a.slotRef,
            doseQuantity: a.doseQuantity,
            doseUnit: a.doseUnit,
            route: a.route,
            reportedTiming: a.reportedTiming,
            mealRelation: a.mealRelation,
            meal: a.meal,
            alertLocalTime: a.alertLocalTime,
            evidenceIds:
                a.evidenceIds.map((e) => e == cite ? target : e).toList(),
          );
        }).toList(),
      );
    }
    drafts.add(ProposalDraft(
      fields: fields,
      provenance: provenance,
      identityStatus: d.identityStatus,
      missingFields: d.missingFields,
      conflicts: d.conflicts,
    ));
  }
  return Proposal(
    intent: p.intent,
    detectedLocale: p.detectedLocale,
    reply: p.reply,
    drafts: drafts,
    clarifications: p.clarifications,
    flags: p.flags,
    draftRevision: p.draftRevision,
    evidenceSnapshotId: p.evidenceSnapshotId,
  );
}

class GatewayAiProvider implements AiProvider {
  const GatewayAiProvider({required this.client});
  final GatewayClient client;

  @override
  Future<Proposal> analyze(AnalyzeRequest request) => client.analyze(request);
}
