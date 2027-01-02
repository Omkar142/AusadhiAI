/// Application orchestration: capture -> (mock) proposal -> deterministic
/// safety -> template read-back -> explicit snapshot-bound confirmation ->
/// encrypted save -> schedule outbox -> Android alarms -> intake logging.
/// No clinical rules live in UI widgets; this controller is the only path
/// that mutates medication state, and only via explicit user confirmation.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import 'core/l10n.dart';
import 'data/gateway_ai_provider.dart';
import 'data/repository.dart';
import 'data/vault.dart';
import 'domain/mock_ai_provider.dart';
import 'domain/models.dart';
import 'domain/proposal_validator.dart';
import 'domain/safety_policy.dart';
import 'domain/scheduler.dart';
import 'platform/alarm_scheduler.dart';
import 'platform/tts_engine.dart';

typedef EvidenceWriter = Future<String> Function(String id, List<int> bytes);
typedef EvidenceReader = Future<List<int>?> Function(String fileName);

/// Real POST_NOTIFICATIONS gate: alarms fire silently without it, so the
/// save flow must ask at the moment the first reminder is set. Any plugin
/// failure fails closed (treated as denied, surfaced in the save notice).
Future<bool> _defaultNotificationPermission() async {
  try {
    var status = await Permission.notification.status;
    if (!status.isGranted) {
      status = await Permission.notification.request();
    }
    return status.isGranted;
  } catch (_) {
    return false;
  }
}

class AppController extends ChangeNotifier {
  AppController({
    required this.repo,
    required this.vault,
    required this.ai,
    required this.alarms,
    required this.writeEvidence,
    required this.readEvidence,
    this.gateway,
    this.timeZoneId = '',
    Future<bool> Function()? notificationPermissionRequester,
  }) : _requestNotificationPermission =
           notificationPermissionRequester ?? _defaultNotificationPermission;

  final VaultRepository repo;
  final Vault vault;

  /// Active provider. Starts as the on-device mock; switches to the
  /// gateway-backed provider only after a successful enrollment (or a
  /// restored token at startup) and reverts on disconnect/401.
  AiProvider ai;
  final AlarmScheduler alarms;
  final EvidenceWriter writeEvidence;
  final EvidenceReader readEvidence;

  /// Owner-authorized gateway client when this build is configured with a
  /// GATEWAY_URL; null means fully on-device builds.
  final GatewayClient? gateway;
  final Future<bool> Function() _requestNotificationPermission;
  String timeZoneId;

  /// Aushadhi Saathi (Aushadhi Saathi) enrollment state (template UI text only).
  bool gatewayConnected = false;
  bool gatewayBusy = false;
  String? gatewayError;

  /// True only after a verified analyze ping succeeded (never on
  /// enroll alone — that was the false-"Connected" bug).
  bool get connectedAiActive => ai is GatewayAiProvider && gatewayConnected;

  /// On-device TTS. Only approved-template text may be synthesized.
  TtsEngine tts = UnsupportedTtsEngine();

  /// Speak [approvedText] (template-rendered, never raw model output).
  /// Returns false when no validated pack exists — UI falls back to text.
  Future<bool> speakApproved(String approvedText) async {
    if (!tts.supports(locale)) return false;
    try {
      final bytes = await tts.synthesize(approvedText, locale);
      await tts.play(bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Precompute the preferred-language spoken reminder phrase for one
  /// slot at confirm time (never at alarm time). Returns a file path,
  /// or null when no validated pack supports the locale — the alarm
  /// then uses the default bell. The phrase comes only from approved
  /// templates over validated fields ([alarmPhrase]).
  Future<String?> precomputeAlarmTone(
      String medName, AdministrationSlot slot, String versionId) async {
    if (!tts.supports(locale)) return null;
    try {
      final phrase = alarmPhrase(medName, slot, locale);
      final bytes = await tts.synthesize(phrase, locale);
      if (bytes.isEmpty) return null;
      final docs = await _alarmToneDir();
      final file =
          File('${docs.path}/tone_${versionId}_${slot.slotRef}.wav');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<Directory> _alarmToneDir() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/alarm_tones');
  }

  final _uuid = const Uuid();
  bool loading = true;
  String? error;
  String locale = 'en';
  bool highContrast = false;
  bool largeText = false;
  bool onboardingDone = false;
  String? activeProfileId;
  List<Map<String, dynamic>> profiles = [];
  List<Map<String, dynamic>> messages = [];
  List<Map<String, dynamic>> medications = [];
  List<Map<String, dynamic>> versions = [];
  List<Map<String, dynamic>> occurrences = [];
  List<Map<String, dynamic>> evidence = [];
  ProposalDraft? pendingDraft;
  /// Additional unconfirmed drafts from multi-medicine messages.
  /// Each keeps its own identity/blockers — never merged, never saved
  /// until individually clarified + confirmed by the user.
  final List<ProposalDraft> queuedDrafts = [];
  List<String> pendingBlockers = [];
  bool canConfirm = false;
  String? pendingEvidenceId;
  bool exactAlarmAllowed = false;
  bool notificationsAllowed = false;
  String? notice; // transient user-facing status (template text)
  String? _lastReplyStyle; // for short-follow-up style continuity

  Map<String, dynamic> get _dataOrEmpty =>
      _cache ?? {'profiles': [], 'messages': [], 'evidence': []};
  Map<String, dynamic>? _cache;

  Future<void> init() async {
    try {
      final data = await repo.load();
      _cache = data;
      final settings = (data['settings'] as Map?) ?? {};
      locale = (settings['locale'] ?? 'en').toString();
      highContrast = settings['high_contrast'] == true;
      largeText = settings['large_text'] == true;
      onboardingDone = settings['onboarding_done'] == true;
      profiles = repo.collection(data, 'profiles');
      if (profiles.isNotEmpty) {
        activeProfileId =
            (settings['active_profile_id'] ?? profiles.first['id']).toString();
      }
      await _refreshViews();
      // Restore an unfinished review draft across restarts (offline state).
      final savedDraft =
          (data['settings'] as Map?)?['pending_draft_json'] as String?;
      if (savedDraft != null && savedDraft.isNotEmpty && activeProfileId != null) {
        try {
          final decoded = jsonDecode(savedDraft) as Map<String, dynamic>;
          if (decoded['profile_id']?.toString() == activeProfileId) {
            pendingDraft = ProposalDraft.fromJson(
                Map<String, dynamic>.from(decoded['draft'] as Map));
            pendingEvidenceId =
                pendingDraft!.provenance.isEmpty ? null : pendingDraft!.provenance.first.evidenceId;
            final known = evidence.map((e) => e['id'].toString()).toSet();
            final r =
                evaluateDraft(pendingDraft!, knownEvidenceIds: known);
            pendingBlockers = r.blockers;
            canConfirm = r.canConfirm;
          }
        } catch (_) {
          pendingDraft = null; // corrupted saved draft: drop safely
        }
      }
      _restoreLastFailed(settings);
      // Upgrade safety: revalidate stored confirmed versions against
      // the CURRENT safety policy. Unsafe legacy records (created
      // before a guard existed) are quarantined — never deleted,
      // never silently edited — their alarms cancelled, and the user
      // is told to clarify before reactivation via Review/Edit.
      await _quarantineUnsafeLegacy();
    } catch (e) {
      error = 'Could not open encrypted local storage. Your data was not changed.';
      debugPrint('init failed: $e');
    }
    // Restore a previous Aushadhi Saathi enrollment only after a
    // verify ping proves analyze works (never trust token presence).
    final gw = gateway;
    if (gw != null) {
      try {
        if (await gw.isEnrolled()) {
          final ok = await gw.verifyToken();
          if (ok) {
            ai = GatewayAiProvider(client: gw);
            gatewayConnected = true;
          } else {
            gatewayConnected = false;
            gatewayError =
                'Aushadhi Saathi could not be verified just now. '
                'You are on the on-device demo — tap Connect AI again when online.';
          }
        }
      } catch (_) {
        // Token store unavailable: stay on the on-device mock.
      }
    }
    loading = false;
    notifyListeners();
  }

  Future<void> _refreshViews() async {
    final data = await repo.load();
    _cache = data;
    if (activeProfileId == null) return;
    messages = repo
        .collection(data, 'messages')
        .where((m) => m['profile_id'] == activeProfileId)
        .toList();
    medications = repo
        .collection(data, 'medications')
        .where((m) => m['profile_id'] == activeProfileId)
        .toList();
    versions = repo
        .collection(data, 'versions')
        .where((m) => m['profile_id'] == activeProfileId)
        .toList();
    occurrences = repo
        .collection(data, 'occurrences')
        .where((m) => m['profile_id'] == activeProfileId)
        .toList();
    evidence = repo
        .collection(data, 'evidence')
        .where((m) => m['profile_id'] == activeProfileId)
        .toList();
    exactAlarmAllowed = await alarms.canScheduleExact();
  }

  /// Revalidate every confirmed version in the vault against today's
  /// safety policy. Blocked versions become `quarantined` (history
  /// preserved verbatim), future occurrences lose their alarms, and
  /// [notice] names the medicines needing clarification. Idempotent:
  /// already-quarantined rows are skipped. Runs on every init, so an
  /// upgraded install cleans legacy data without a DB wipe.
  Future<void> _quarantineUnsafeLegacy() async {
    if (activeProfileId == null) return;
    final data = await repo.load();
    final allEvidence = repo
        .collection(data, 'evidence')
        .map((e) => e['id'].toString())
        .toSet();
    final meds = {
      for (final m in repo.collection(data, 'medications'))
        m['id'].toString(): (m['name'] ?? 'Medicine').toString(),
    };
    final quarantinedNames = <String>{};
    final codesToCancel = <int>[];
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await repo.transact((d) async {
      final vers = (d['versions'] as List?) ?? [];
      final occs = (d['occurrences'] as List?) ?? [];
      for (final v in vers) {
        if (v is! Map) continue;
        if (v['status'] != 'confirmed') continue;
        if (v['profile_id']?.toString() != activeProfileId) continue;
        ProposalDraft draft;
        try {
          draft = ProposalDraft.fromJson({
            'fields': v['fields'],
            'provenance': v['provenance'] ?? const [],
            'identity_status': v['identity_status'] ?? 'unknown',
            'missing_fields': const [],
            'conflicts': const [],
          });
        } catch (_) {
          continue; // unreadable row: leave for manual review, never guess
        }
        final r = evaluateDraft(draft, knownEvidenceIds: allEvidence);
        if (r.canConfirm) continue;
        v['status'] = 'quarantined';
        v['quarantine_blockers'] = r.blockers;
        v['quarantined_at'] = nowIso;
        final vid = v['id'].toString();
        quarantinedNames.add(meds[v['medication_id']?.toString()] ?? 'A medicine');
        for (final o in occs) {
          if (o is Map && o['version_id']?.toString() == vid) {
            o['alarm_status'] = 'quarantined';
            final code = (o['request_code'] as num?)?.toInt();
            if (code != null && o['intake'] == null) codesToCancel.add(code);
          }
        }
        (d['audit_events'] as List?)?.add({
          'at': nowIso,
          'event': 'version_quarantined',
          'version_id': vid,
          'blockers': r.blockers,
        });
      }
    });
    for (final code in codesToCancel) {
      await alarms.cancel(code);
    }
    if (quarantinedNames.isNotEmpty) {
      final names = quarantinedNames.join(', ');
      notice = locale == 'hi'
          ? '$names पहले की सहेजी जानकारी अब सुरक्षित नहीं मानी जा रही, इसलिए उसके अलार्म बंद कर दिए गए हैं। कृपया Medicines में उसे खोलकर फिर से जांचें।'
          : '$names from an older save no longer passes today\'s safety check, so its alarms were turned off. Please open it in Medicines and check it again before using.';
      await _refreshViews();
    }
  }

  Future<void> completeOnboarding(String name, String chosenLocale) async {
    final pid = _uuid.v4();
    await repo.transact((d) async {
      (d['profiles'] as List).add({
        'id': pid,
        'name': name.trim(), // empty = unnamed; UI labels it "Main profile"
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      final s = Map<String, dynamic>.from((d['settings'] as Map?) ?? {});
      s['locale'] = chosenLocale;
      s['onboarding_done'] = true;
      s['active_profile_id'] = pid;
      d['settings'] = s;
    });
    activeProfileId = pid;
    locale = chosenLocale;
    onboardingDone = true;
    profiles = repo.collection(await repo.load(), 'profiles');
    notifyListeners();
  }

  Future<void> switchProfile(String pid) async {
    activeProfileId = pid;
    pendingDraft = null;
    _lastFailed = null; // memory only; persisted value restores below
    await repo.transact((d) async {
      final s = Map<String, dynamic>.from((d['settings'] as Map?) ?? {});
      s['active_profile_id'] = pid;
      d['settings'] = s;
    });
    await _refreshViews();
    // Restore this profile's saved draft, if any (other profile's draft
    // stays stored under its own profile id and is ignored here).
    try {
      final data = await repo.load();
      final saved =
          (data['settings'] as Map?)?['pending_draft_json'] as String?;
      if (saved != null && saved.isNotEmpty) {
        final decoded = jsonDecode(saved) as Map<String, dynamic>;
        if (decoded['profile_id']?.toString() == activeProfileId) {
          pendingDraft = ProposalDraft.fromJson(
              Map<String, dynamic>.from(decoded['draft'] as Map));
          // Mirror init(): manual review edits bind corrections to the
          // restored draft's evidence, not a stale previous-profile id.
          pendingEvidenceId = pendingDraft!.provenance.isEmpty
              ? null
              : pendingDraft!.provenance.first.evidenceId;
          final known = evidence.map((e) => e['id'].toString()).toSet();
          final r = evaluateDraft(pendingDraft!, knownEvidenceIds: known);
          pendingBlockers = r.blockers;
          canConfirm = r.canConfirm;
        }
      }
      _restoreLastFailed((data['settings'] as Map?) ?? {});
    } catch (_) {
      pendingDraft = null;
    }
    notifyListeners();
  }

  Future<void> createProfile(String name) async {
    final pid = _uuid.v4();
    await repo.transact((d) async {
      (d['profiles'] as List).add({
        'id': pid,
        'name': name.trim().isEmpty ? 'Family member' : name.trim(),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
    profiles = repo.collection(await repo.load(), 'profiles');
    notifyListeners();
  }

  Future<void> setLocale(String v) async {
    locale = v;
    await repo.transact((d) async {
      final s = Map<String, dynamic>.from((d['settings'] as Map?) ?? {});
      s['locale'] = v;
      d['settings'] = s;
    });
    notifyListeners();
  }

  Future<void> setHighContrast(bool v) async {
    highContrast = v;
    await _persistSetting('high_contrast', v);
  }

  Future<void> setLargeText(bool v) async {
    largeText = v;
    await _persistSetting('large_text', v);
  }

  Future<void> _persistSetting(String k, Object v) async {
    await repo.transact((d) async {
      final s = Map<String, dynamic>.from((d['settings'] as Map?) ?? {});
      s[k] = v;
      d['settings'] = s;
    });
    notifyListeners();
  }

  // ---- Aushadhi Saathi (owner-authorized gateway) ------------------------------

  static final _deviceIdRe = RegExp(r'^[A-Za-z0-9._-]{8,128}$');

  /// Stable per-install gateway device id, persisted in encrypted settings.
  /// Regenerated only when missing/invalid.
  Future<String> _gatewayDeviceId() async {
    final data = await repo.load();
    final settings = (data['settings'] as Map?) ?? {};
    final existing = settings['gateway_device_id']?.toString() ?? '';
    if (_deviceIdRe.hasMatch(existing)) return existing;
    final id = _uuid.v4();
    await _persistSetting('gateway_device_id', id);
    return id;
  }

  /// Enroll with a one-time invite and switch analysis to the gateway
  /// provider. Returns false (with [gatewayError] set) on any failure; the
  /// on-device mock stays active. The invite is never stored.
  Future<bool> connectGateway(String invite) async {
    final g = gateway;
    if (g == null) {
      gatewayError =
          'This build is on-device only — Aushadhi Saathi is not configured.';
      notifyListeners();
      return false;
    }
    if (gatewayBusy) return false;
    final trimmed = invite.trim();
    if (trimmed.isEmpty) {
      gatewayError =
          'Paste the invite from your clinic or the study team first.';
      notifyListeners();
      return false;
    }
    gatewayBusy = true;
    gatewayError = null;
    notifyListeners();
    try {
      final deviceId = await _gatewayDeviceId();
      await g.enroll(invite: trimmed, deviceId: deviceId);
      final verified = await g.verifyToken();
      gatewayBusy = false;
      if (!verified) {
        gatewayError =
            'Aushadhi Saathi could not be reached just now (it may be busy). '
            'Nothing was saved. Please tap Connect again in a moment.';
        notifyListeners();
        return false;
      }
      ai = GatewayAiProvider(client: g);
      gatewayConnected = true;
      gatewayError = null;
      notifyListeners();
      return true;
    } on AiProviderException catch (e) {
      gatewayBusy = false;
      gatewayError = _gatewayEnrollErrorMessage(e);
      notifyListeners();
      return false;
    } catch (_) {
      gatewayBusy = false;
      gatewayError =
          'Could not connect. Check your internet connection and try again.';
      notifyListeners();
      return false;
    }
  }

  /// One-tap connect from Chat (no Settings, no invite typing) for
  /// real users. Falls back to invite enroll when quick-enroll is
  /// disabled server-side. Returns false with [gatewayError] set.
  Future<bool> quickConnect() async {
    final g = gateway;
    if (g == null) {
      gatewayError =
          'This build works offline only — Aushadhi Saathi is not set up.';
      notifyListeners();
      return false;
    }
    if (gatewayBusy) return false;
    gatewayBusy = true;
    gatewayError = null;
    notifyListeners();
    try {
      final deviceId = await _gatewayDeviceId();
      try {
        await g.quickEnroll(deviceId: deviceId);
      } on AiProviderException catch (e) {
        if (e.code != 'quick_disabled') rethrow;
        gatewayError =
            'One-tap connect is not switched on yet. Use Settings → '
            'Aushadhi Saathi with an invite, or ask the study team.';
        gatewayBusy = false;
        notifyListeners();
        return false;
      }
      final verified = await g.verifyToken();
      gatewayBusy = false;
      if (!verified) {
        gatewayError =
            'Aushadhi Saathi could not be reached just now (it may be busy). '
            'Nothing was saved. Please tap Connect again in a moment.';
        notifyListeners();
        return false;
      }
      ai = GatewayAiProvider(client: g);
      gatewayConnected = true;
      gatewayError = null;
      notifyListeners();
      return true;
    } on AiProviderException catch (e) {
      gatewayBusy = false;
      gatewayError = _gatewayEnrollErrorMessage(e);
      notifyListeners();
      return false;
    } catch (_) {
      gatewayBusy = false;
      gatewayError =
          'Could not connect. Check your internet connection and try again.';
      notifyListeners();
      return false;
    }
  }

  /// Revoke the gateway token (best effort) and return to the on-device
  /// mock. Local data and defaults are untouched.
  Future<void> disconnectGateway() async {
    try {
      await gateway?.revoke();
    } catch (_) {
      // Best-effort server revoke; local state reverts regardless.
    } finally {
      ai = const MockAiProvider();
      gatewayConnected = false;
      gatewayBusy = false;
      gatewayError = null;
      notice =
          'Disconnected. Back to the on-device demo — nothing new leaves your phone.';
      notifyListeners();
    }
  }

  /// Resolve one evidence record to decrypted bytes for gateway upload.
  /// Reads fresh vault state because the in-memory evidence list is only
  /// refreshed after analysis completes. Returns null on any miss/failure —
  /// the gateway client then skips that item fail-safe.
  Future<GatewayEvidence?> resolveEvidence(String evidenceId) async {
    Map<String, dynamic>? ev;
    try {
      final data = await repo.load();
      for (final e in (data['evidence'] as List?) ?? []) {
        if (e is Map && e['id'] == evidenceId) {
          ev = Map<String, dynamic>.from(e);
          break;
        }
      }
    } catch (_) {
      return null;
    }
    if (ev == null) return null;
    final fileName = ev['file_name']?.toString();
    if (fileName == null) return null;
    final stored = await readEvidence(fileName);
    if (stored == null) return null;
    try {
      return GatewayEvidence(
        kind: ev['kind']?.toString(),
        bytes: await vault.decryptMedia(stored),
        durationSeconds: (ev['duration_seconds'] as num?)?.toDouble(),
      );
    } catch (_) {
      return null;
    }
  }

  String _gatewayEnrollErrorMessage(AiProviderException e) {
    switch (e.code) {
      case 'unauthorized':
        return 'Invite not accepted. Check the invite and try again.';
      case 'rate_limited':
        final s = e.retryAfterSeconds;
        if (s != null && s > 60) {
          return 'Too many tries. Try again in about ${(s / 60).ceil()} minutes.';
        }
        if (s != null && s > 0) {
          return 'Too many tries. Try again in about $s seconds.';
        }
        return 'Too many tries. Please wait a moment and try again.';
      case 'invalid':
        return 'That invite does not look right. Check it and try again.';
      case 'network':
        return 'Could not reach Aushadhi Saathi. Check your internet connection and try again.';
      default:
        return 'Could not connect right now. Please try again.';
    }
  }

  /// Approved user-facing templates for gateway analyze failures. Only the
  /// stable error code is used — never raw server/model text.
  String _gatewayErrorMessage(AiProviderException e) {
    final s = e.retryAfterSeconds;
    final wait = (s != null && s > 60)
        ? ' — try again in about ${(s / 60).ceil()} minutes'
        : (s != null && s > 0)
            ? ' — try again in about $s seconds'
            : '';
    switch (e.code) {
      case 'unauthorized':
        return 'Aushadhi Saathi needs to be set up again. Nothing was saved — '
            'your message is kept above. Ask your clinic or the study team '
            'for a new invite, then reconnect in Settings → Advanced.';
      case 'rate_limited':
        return 'Aushadhi Saathi is busy right now$wait. Nothing was saved. '
            'Your message is kept above — tap Retry in a moment.';
      case 'busy':
        return 'Aushadhi Saathi is handling too many requests right now. '
            'Nothing was saved — tap Retry in a moment.';
      case 'quota_exceeded':
        return 'Aushadhi Saathi has reached its daily limit for this device. '
            'Nothing was saved. You can keep using the on-device demo, '
            'or try again tomorrow.';
      case 'too_large':
        return 'That request is too big for Aushadhi Saathi (text, photo, or '
            'recording is over the limit). Nothing was saved — shorten it '
            'and try again.';
      case 'invalid':
        return 'Aushadhi Saathi could not accept that request. Nothing was '
            'saved — tap Retry, or reconnect in Settings → Advanced.';
      case 'duplicate_request':
        return 'That request was already received. Nothing new was saved '
            '— tap Retry to send it again.';
      case 'ai_timeout':
        return 'Aushadhi Saathi took too long to answer. Nothing was saved. '
            'Your message is kept above — tap Retry.';
      case 'network':
        return 'Could not reach Aushadhi Saathi. Nothing was saved. Your '
            'message is kept above — check your internet connection, then '
            'tap Retry.';
      case 'malformed_output':
        return 'The Aushadhi Saathi reply was not understandable, so nothing '
            'was saved. Your message is kept above — tap Retry.';
      default:
        return 'Aushadhi Saathi is busy right now. Nothing was saved. '
            'Your message is kept above — tap Retry in a moment.';
    }
  }

  // ---- evidence + messages -------------------------------------------------

  Future<String> _storeTextEvidence(String text) async {
    final id = _uuid.v4();
    final bytes = utf8.encode(text);
    final file = await writeEvidence(id, bytes);
    await repo.transact((d) async {
      (d['evidence'] as List).add({
        'id': id,
        'profile_id': activeProfileId,
        'kind': 'text',
        'source_kind': 'patient_report',
        'file_name': file,
        'sha256': sha256Hex(bytes),
        'excerpt': text.length > 200 ? text.substring(0, 200) : text,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      (d['messages'] as List).add({
        'id': _uuid.v4(),
        'profile_id': activeProfileId,
        'role': 'user',
        'kind': 'text',
        'text': text,
        'evidence_id': id,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
    pendingEvidenceId = id;
    return id;
  }

  /// Persist (or clear) the pending draft inside the encrypted vault so a
  /// half-finished review survives app restarts.
  Future<void> persistPendingDraft() async {
    await repo.transact((d) async {
      final s = Map<String, dynamic>.from((d['settings'] as Map?) ?? {});
      if (pendingDraft == null || activeProfileId == null) {
        s.remove('pending_draft_json');
      } else {
        s['pending_draft_json'] = jsonEncode({
          'profile_id': activeProfileId,
          'draft': pendingDraft!.toJson(),
        });
      }
      d['settings'] = s;
    });
  }

  Future<void> _appendAssistant(String text, String kind) async {
    await repo.transact((d) async {
      (d['messages'] as List).add({
        'id': _uuid.v4(),
        'profile_id': activeProfileId,
        'role': 'assistant',
        'kind': kind,
        'text': text,
        'evidence_id': pendingEvidenceId,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  // ---- analyze flow ---------------------------------------------------------

  Future<void> sendText(String text) async {
    if (activeProfileId == null || text.trim().isEmpty) return;
    // V1.5 conversation router (deterministic, local, zero tokens):
    // greetings/acks/recall/topic-switches are conversation, never
    // medication extraction. Pending draft is preserved untouched.
    final intent = classifyIntent(text);
    if (intent == ChatIntent.greeting ||
        intent == ChatIntent.acknowledge ||
        intent == ChatIntent.topicSwitch) {
      await _storeTextEvidence(text.trim());
      final style = replyLocaleWithContinuity(text, locale, _lastReplyStyle);
      _lastReplyStyle = style;
      final reply = intent == ChatIntent.greeting
          ? greetingText(style)
          : intent == ChatIntent.acknowledge
              ? styleText(
                  style,
                  'Okay. Tell me in your own words what your doctor or pharmacist said — photo, voice, or text.',
                  'ठीक है। डॉक्टर या फार्मासिस्ट ने जो कहा वह अपने शब्दों में बताएं — फोटो, वॉयस, या टेक्स्ट।',
                  'Thik hai. Doctor ya pharmacist ne jo kaha woh apne shabdon mein bataiyein — photo, voice, ya text.',
                  'Thik achi. Doctor ba pharmacist kana kahithile apananka shabda re kuhantu — photo, voice, ki text.')
              : styleText(
                  style,
                  'Okay, we’ll come back to that. Your current draft is saved — tell me anytime you’re ready.',
                  'ठीक है, हम उस पर बाद में आएंगे। आपका वर्तमान ड्राफ्ट सहेजा है — जब तैयार हों बता दें।',
                  'Thik hai, hum usa par baad mein aayenge. Aapka current draft save hai — jab ready hon bata dein.',
                  'Thik achi, ame pare seha ku asiba. Apananka current draft save achi — ebe chhadau, pare kohiparibe.');
      await _appendAssistant(reply, 'text');
      await _refreshViews();
      notifyListeners();
      return;
    }
    if (intent == ChatIntent.recall) {
      await _storeTextEvidence(text.trim());
      final style = replyLocaleWithContinuity(text, locale, _lastReplyStyle);
      _lastReplyStyle = style;
      await _appendAssistant(_recallText(style), 'text');
      await _refreshViews();
      notifyListeners();
      return;
    }
    // Clarification-reminder choices (mockup buttons): local handling,
    // zero AI tokens, never a medication alarm.
    if (text.trim() == '__clarify_reminder__') {
      await _storeTextEvidence(text.trim());
      await scheduleClarificationReminder();
      return;
    }
    if (text.trim() == '__clarify_later__') {
      await _storeTextEvidence(text.trim());
      await noteClarificationUnknown();
      return;
    }
    // Spoken "I don't know" in any style ("mu janini", "mujhe nahi
    // pata", typed or tapped) is a clarification answer, NEVER a
    // medication instruction: record it, reply in the user's style,
    // spend zero AI tokens.
    if (isDontKnowText(text)) {
      final evId = await _storeTextEvidence(text.trim());
      final style = replyLocaleWithContinuity(text, locale, _lastReplyStyle);
      _lastReplyStyle = style;
      await _appendAssistant(clarifyDoneText(style), 'clarify_done');
      pendingEvidenceId = evId;
      await _refreshViews();
      notifyListeners();
      return;
    }
    // V1.4 uncertainty routing: statements like "dosage confirmed
    // nahin, photo bi nahin" mean the USER doesn't know yet — offer a
    // separate clarification reminder, never dose-time chips or a
    // guessed schedule. Zero AI tokens; safety guardrails unchanged.
    if (classifyIntent(text) == ChatIntent.clarification) {
      final evId = await _storeTextEvidence(text.trim());
      final style = replyLocaleWithContinuity(text, locale, _lastReplyStyle);
      _lastReplyStyle = style;
      await _appendAssistant(clarificationOfferText(style), 'clarify_offer');
      pendingEvidenceId = evId;
      await _refreshViews();
      notifyListeners();
      return;
    }
    final evId = await _storeTextEvidence(text.trim());
    await _analyze(text: text.trim(), mediaIds: [evId], evidenceId: evId);
    await _refreshViews();
    notifyListeners();
  }

  /// Store a finished recording LOCALLY only (encrypted evidence + chat
  /// bubble) WITHOUT any API call. Zero token cost until the user
  /// explicitly sends it for analysis — elderly users must be able to
  /// start/stop a consultation recording freely, with no cost risk and
  /// nothing leaving the phone by accident. [durationSecs] is the
  /// client-declared duration the gateway requires when it cannot
  /// measure the container itself.
  Future<String?> saveRecordingLocally(List<int> bytes,
      {double? durationSecs}) async {
    if (activeProfileId == null || bytes.isEmpty) return null;
    final id = _uuid.v4();
    final file = await writeEvidence(id, bytes);
    await repo.transact((d) async {
      (d['evidence'] as List).add({
        'id': id,
        'profile_id': activeProfileId,
        'kind': 'audio',
        'source_kind': 'patient_report',
        'file_name': file,
        'sha256': sha256Hex(bytes),
        'excerpt': '',
        'status': 'local_only',
        'duration_seconds': durationSecs,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      (d['messages'] as List).add({
        'id': _uuid.v4(),
        'profile_id': activeProfileId,
        'role': 'user',
        'kind': 'audio',
        'text': 'Voice note (saved on this phone — not sent yet)',
        'evidence_id': id,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
    await _refreshViews();
    notifyListeners();
    return id;
  }

  /// Explicitly send a locally saved recording for analysis (the ONLY
  /// point at which API tokens are spent for voice).
  Future<void> sendRecordingForAnalysis(String evidenceId) async {
    if (activeProfileId == null) return;
    pendingEvidenceId = evidenceId;
    await _analyze(text: '', mediaIds: [evidenceId], evidenceId: evidenceId);
    await _refreshViews();
    notifyListeners();
  }

  /// Discard a locally saved (never-sent) recording: removes its
  /// evidence + chat bubble. Zero API cost, nothing ever left the phone.
  Future<void> discardLocalRecording(String evidenceId) async {
    if (activeProfileId == null) return;
    final ev = evidence.where((e) => e['id'] == evidenceId).firstOrNull;
    final fileName = ev?['file_name']?.toString();
    await repo.transact((d) async {
      (d['evidence'] as List).removeWhere((e) => e['id'] == evidenceId);
      (d['messages'] as List)
          .removeWhere((m) => m['evidence_id'] == evidenceId);
    });
    if (fileName != null && fileName.isNotEmpty) {
      try {
        await readEvidence(fileName); // presence check only; file GC in vault layer
      } catch (_) {}
    }
    await _refreshViews();
    notifyListeners();
  }

  Future<void> addMediaEvidence({
    required String kind, // photo|audio
    required List<int> bytes,
    String? caption,
    String? transcript,
  }) async {
    if (activeProfileId == null) return;
    final id = _uuid.v4();
    final file = await writeEvidence(id, bytes);
    await repo.transact((d) async {
      (d['evidence'] as List).add({
        'id': id,
        'profile_id': activeProfileId,
        'kind': kind,
        'source_kind': kind == 'photo' ? 'printed_label' : 'patient_report',
        'file_name': file,
        'sha256': sha256Hex(bytes),
        'excerpt': transcript ?? (caption ?? ''),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      (d['messages'] as List).add({
        'id': _uuid.v4(),
        'profile_id': activeProfileId,
        'role': 'user',
        'kind': kind,
        'text': caption ?? (kind == 'photo' ? 'Photo added' : 'Voice note (original recording)'),
        'evidence_id': id,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
    pendingEvidenceId = id;
    await _analyze(
        text: transcript ?? caption ?? '', mediaIds: [id], evidenceId: id);
    await _refreshViews();
    notifyListeners();
  }

  /// Attach a photo directly to a saved medicine (no new AI draft created).
  Future<void> attachPhotoEvidence(
      String medicationId, List<int> bytes) async {
    if (activeProfileId == null) return;
    final id = _uuid.v4();
    final file = await writeEvidence(id, bytes);
    await repo.transact((d) async {
      (d['evidence'] as List).add({
        'id': id,
        'profile_id': activeProfileId,
        'medication_id': medicationId,
        'kind': 'photo',
        'source_kind': 'printed_label',
        'file_name': file,
        'sha256': sha256Hex(bytes),
        'excerpt': '',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
    await _refreshViews();
    notifyListeners();
  }

  /// Recall answers come from local confirmed versions only (the gateway
  /// is stateless and has no context), rendered through approved templates.
  String _recallText(String loc) {
    final byMedication = <String, ProposalDraft>{};
    for (final v in versions.where((v) => v['status'] == 'confirmed')) {
      final medId = v['medication_id']?.toString();
      if (medId == null) continue;
      byMedication[medId] = ProposalDraft.fromJson({
        'fields': v['fields'],
        'provenance': v['provenance'],
        'identity_status': v['identity_status'],
        'missing_fields': <String>[],
        'conflicts': <String>[],
      });
    }
    if (byMedication.isEmpty) {
      return switch (loc) {
        'hi' =>
          'अभी तक कोई दवा सहेजी नहीं गई है। डॉक्टर या फार्मासिस्ट ने जो कहा, वह फोटो, वॉयस नोट या संदेश भेजें, मैं उसे यहाँ सहेजूंगा।',
        'hinglish' =>
          'Abhi koi dawa save nahi hai. Doctor ya pharmacist ne jo kaha, woh photo, voice note ya message bhejein, main use yahan save karunga.',
        'onglish' =>
          'Ebe paryanta kothi osudha save heinahi. Doctor ki pharmacist jo kahithile, seha photo, voice note ki message pathantu, mu eha save karibi.',
        _ =>
          "You have no saved medicines yet. Send a photo, voice note, or message telling me what your doctor or pharmacist said, and I'll save it here.",
      };
    }
    final lines = byMedication.values
        .map((d) => renderReadBack(d.fields, loc).join('\n'))
        .join('\n\n');
    final header = switch (loc) {
      'hi' => 'आपकी सहेजी दवाइयां:',
      'hinglish' => 'Aapki save ki hui dawaaiyaan:',
      'onglish' => 'Apananka save heithiba osudha:',
      _ => 'Your saved medicines:',
    };
    return '$header\n$lines';
  }

  Future<void> _analyze({
    required String text,
    required List<String> mediaIds,
    required String evidenceId,
  }) async {
    final snapshot = sha256Hex(utf8.encode('${mediaIds.join(',')}|$text'));
    final req = AnalyzeRequest(
      requestId: _uuid.v4(),
      draftRevision: pendingDraft == null ? 0 : 1,
      evidenceSnapshotId: snapshot,
      localeHint: locale,
      text: text,
      mediaEvidenceIds: mediaIds,
    );
    final gen = _analyzeGen;
    final Proposal proposal;
    try {
      proposal = await ai.analyze(req);
    } on AiProviderException catch (e) {
      if (gen != _analyzeGen) {
        await _appendAssistant(
            'Cancelled — nothing was saved from that try. Your original message is kept above.',
            'error');
        return;
      }
      if (e.needsReenroll) {
        // Token rejected: drop back to the on-device mock. This request is
        // not retryable as-is — retrying would just fail the same way.
        gatewayConnected = false;
        ai = const MockAiProvider();
        _clearLastFailed();
      } else {
        _setLastFailed(text, mediaIds, evidenceId);
      }
      await _appendAssistant(_gatewayErrorMessage(e), 'error');
      return;
    } catch (_) {
      // The mock never throws and the gateway client maps its failures to
      // AiProviderException; this guard keeps the UI crash-free regardless.
      if (gen != _analyzeGen) {
        await _appendAssistant(
            'Cancelled — nothing was saved from that try. Your original message is kept above.',
            'error');
        return;
      }
      _setLastFailed(text, mediaIds, evidenceId);
      await _appendAssistant(
          'Something went wrong with that request, so nothing was saved. '
          'Your original message is kept above — tap Retry.',
          'error');
      return;
    }
    final shapeErrors = validateProposal(proposal);
    if (shapeErrors.isNotEmpty) {
      _setLastFailed(text, mediaIds, evidenceId);
      await _appendAssistant(
          'Simulated AI reply was not understandable, so nothing was saved. '
          'Your original message is kept above — please try rephrasing, or tap Retry.',
          'error');
      return;
    }
    _clearLastFailed();
    // Chat replies mirror the user's own style (pure vs Hinglish/Onglish
    // Roman code-mixed); Review/clinical rendering stays in [locale].
    // Short follow-ups with no signal inherit the previous style.
    final replyLocale = replyLocaleWithContinuity(text, locale, _lastReplyStyle);
    _lastReplyStyle = replyLocale;
    if (proposal.intent == 'urgent_escalation') {
      await _appendAssistant(urgentText(locale), 'urgent');
      return;
    }
    if (proposal.intent == 'intake_report') {
      await _appendAssistant(missedDoseText(locale), 'missed_dose');
      return;
    }
    if (proposal.intent == 'recall') {
      await _appendAssistant(_recallText(replyLocale), 'text');
      return;
    }
    // V1.5 multi-medicine: mentions ≥2 always queue separate
    // unconfirmed drafts (never merged, never auto-confirmed),
    // regardless of how many drafts the provider returned.
    final multiMentions = medicineMentions(text);
    if (multiMentions.length >= 2) {
      final mentions = multiMentions;
      {
        // First mention becomes the active (still unconfirmed) draft;
        // the rest queue separately — never merged, never confirmed.
        final first = mentions.first;
        pendingDraft = ProposalDraft(
          fields: DraftFields(
            medicineLabel: purposeLabel(first.purpose, replyLocale),
            administrations: [
              AdministrationSlot(
                slotRef: 'slot1',
                doseQuantity: first.quantity,
                doseUnit: 'tablet',
                mealRelation: switch (first.mealRelation) {
                  'before' => MealRelation.before,
                  'after' => MealRelation.after,
                  _ => MealRelation.unknown,
                },
                evidenceIds: [evidenceId],
              ),
            ],
          ),
          provenance: const [],
          identityStatus: 'unknown',
          missingFields: const ['medicine_label'],
          conflicts: const [],
        );
        pendingBlockers = const ['missing:medicine_label'];
        canConfirm = false;
        await persistPendingDraft();
        for (final m in mentions.skip(1)) {
          queuedDrafts.add(ProposalDraft(
            fields: DraftFields(
              medicineLabel: purposeLabel(m.purpose, replyLocale),
              administrations: [
                AdministrationSlot(
                  slotRef: 'slot1',
                  doseQuantity: m.quantity,
                  doseUnit: 'tablet',
                  mealRelation: switch (m.mealRelation) {
                    'before' => MealRelation.before,
                    'after' => MealRelation.after,
                    _ => MealRelation.unknown,
                  },
                  evidenceIds: [evidenceId],
                ),
              ],
            ),
            provenance: const [],
            identityStatus: 'unknown',
            missingFields: const ['medicine_label'],
            conflicts: const [],
          ));
        }
        await _appendAssistant(
            '${partialUnderstandingText(mentions, replyLocale)}\n'
            '${hasDoseAmbiguity(text) ? styleText(replyLocale, 'One thing to confirm: when you said “all dosage 2”, did you mean twice a day, or two tablets at once?', 'एक बात पुष्टि करें: “सब खुराक 2” का मतलब दिन में दो बार है, या एक बार में दो गोली?', 'Ek baat confirm karein: “sabu dosage 2” ka matlab din mein do baar hai, ya eka tharare dui tablet?', 'Gote katha confirm karibe? Apana “sabu dosage 2 ta” kahile, dinaku dui thara na eka tharare dui tablet?') : ''}',
            'clarify');
        return;
      }
    }
    if (proposal.drafts.isEmpty) {
      await _appendAssistant(couldNotTurnText(replyLocale), 'clarify');
      return;
    }
    // Conversational merge: a short answer to a clarification question
    // completes the existing draft instead of replacing it (§5). A fresh
    // capture (a new full instruction) or a different medicine must never
    // inherit the previous draft's fields — that produced mixed-medicine
    // reviews (old label/dose slots shown for the new medicine).
    final previous = pendingDraft;
    var draft = proposal.drafts.first;
    final prevLabel =
        (previous?.fields.medicineLabel ?? '').trim().toLowerCase();
    final newLabel =
        (draft.fields.medicineLabel ?? '').trim().toLowerCase();
    final sameMedicine =
        prevLabel.isEmpty || newLabel.isEmpty || prevLabel == newLabel;
    if (previous != null && sameMedicine && proposal.intent != 'capture') {
      draft = _mergeDrafts(previous, draft, text, evidenceId);
    }
    pendingDraft = draft;
    final known = evidence.map((e) => e['id'].toString()).toSet()
      ..add(evidenceId);
    final result = evaluateDraft(pendingDraft!, knownEvidenceIds: known);
    pendingBlockers = result.blockers;
    canConfirm = result.canConfirm;
    await persistPendingDraft();
    if (canConfirm) {
      final lines = renderReadBack(pendingDraft!.fields, replyLocale);
      await _appendAssistant(
          '${readBackIntro(replyLocale)}\n${lines.join('\n')}', 'review');
    } else {
      // Ask exactly one missing question at a time, in plain words.
      final question = pendingBlockers.isEmpty
          ? clarificationFor('medicine', replyLocale)
          : questionForBlocker(pendingBlockers.first, replyLocale);
      await _appendAssistant(
          '$question\n${clarifySuffix(replyLocale)}', 'clarify');
    }
  }

  /// Merge a follow-up extraction into the previous draft: new non-empty
  /// values win, provenance unions by field, then short-answer hints
  /// (times, food, route, dose, days, dates) fill remaining gaps.
  ProposalDraft _mergeDrafts(
      ProposalDraft prev, ProposalDraft next, String answerText, String evidenceId) {
    final pf = prev.fields;
    final nf = next.fields;
    final fields = DraftFields(
      medicineLabel: nf.medicineLabel ?? pf.medicineLabel,
      printedStrength: nf.printedStrength ?? pf.printedStrength,
      doseQuantity: nf.doseQuantity ?? pf.doseQuantity,
      doseUnit: nf.doseUnit ?? pf.doseUnit,
      route: nf.route ?? pf.route,
      frequency: nf.frequency ?? pf.frequency,
      weekdays: nf.weekdays ?? pf.weekdays,
      intervalDays: nf.intervalDays ?? pf.intervalDays,
      mealRelation: nf.mealRelation != MealRelation.unknown
          ? nf.mealRelation
          : pf.mealRelation,
      meal: nf.meal ?? pf.meal,
      durationReported: nf.durationReported ?? pf.durationReported,
      startDate: nf.startDate ?? pf.startDate,
      endDate: nf.endDate ?? pf.endDate,
      ongoingExplicit: nf.ongoingExplicit ?? pf.ongoingExplicit,
      alertPreference: nf.alertPreference ?? pf.alertPreference,
      recurrence:
          nf.recurrence != RecurrenceKind.unknown ? nf.recurrence : pf.recurrence,
      administrations: nf.administrations.isNotEmpty
          ? nf.administrations
          : pf.administrations,
    );
    final provByField = <String, FieldProvenance>{
      for (final p in prev.provenance) p.field: p,
      for (final p in next.provenance) p.field: p,
    };
    var merged = ProposalDraft(
      fields: fields,
      provenance: provByField.values.toList(),
      identityStatus:
          next.identityStatus != 'unknown' ? next.identityStatus : prev.identityStatus,
      missingFields: const [],
      conflicts: {...prev.conflicts, ...next.conflicts}.toList(),
    );
    merged = _applyAnswerHints(answerText, merged, evidenceId);
    return merged;
  }

  ProposalDraft _applyAnswerHints(
      String answerText, ProposalDraft draft, String evidenceId) {
    final lower = answerText.toLowerCase();
    var fields = draft.fields;
    var prov = [...draft.provenance];
    void setProv(String field, String excerpt) {
      prov = prov.where((p) => p.field != field).toList();
      prov.add(FieldProvenance(
        field: field,
        evidenceId: evidenceId,
        sourceKind: 'patient_correction',
        excerpt: excerpt,
        certainty: 'clear',
      ));
    }

    var slots = [...fields.administrations];
    void updateSlot(int i, AdministrationSlot s, String suffix, String excerpt) {
      if (i < 0 || i >= slots.length) return;
      slots[i] = s;
      setProv('administrations.${slots[i].slotRef}.$suffix', excerpt);
    }

    // Reminder times fill slots missing one, in order.
    final times = RegExp(r'\b([01]\d|2[0-3]):([0-5]\d)\b').allMatches(lower).toList();
    var slotIdx = 0;
    for (final m in times) {
      while (slotIdx < slots.length && slots[slotIdx].alertLocalTime != null) {
        slotIdx++;
      }
      if (slotIdx >= slots.length) break;
      final hhmm = '${m.group(1)}:${m.group(2)}';
      updateSlot(slotIdx, slots[slotIdx].copyWith(alertLocalTime: hhmm),
          'alert_local_time', hhmm);
      slotIdx++;
    }
    // Food relation (incl. Hinglish/Onglish short answers).
    MealRelation? meal;
    if (RegExp(r'before\s+(food|meal|breakfast|lunch|dinner)|खाने से पहले|khane\s+se\s+pehle|khaiba\s+agare').hasMatch(lower)) {
      meal = MealRelation.before;
    } else if (RegExp(r'after\s+(food|meal|breakfast|lunch|dinner)|खाने के बाद|khane\s+ke\s+baad|khaiba\s+pare').hasMatch(lower)) {
      meal = MealRelation.after;
    } else if (RegExp(r'with\s+(food|meal)|खाने के साथ|khane\s+ke\s+saath|khaiba\s+saathare').hasMatch(lower)) {
      meal = MealRelation.withFood;
    } else if (RegExp(r'no\s+(food|meal)|bina khane|बिना खाना|khali\s+pet').hasMatch(lower)) {
      meal = MealRelation.explicitNone;
    }
    if (meal != null) {
      for (var i = 0; i < slots.length; i++) {
        if (slots[i].mealRelation == MealRelation.unknown) {
          updateSlot(i, slots[i].copyWith(mealRelation: meal), 'meal_relation',
              mealToJson(meal));
        }
      }
    }
    // Route (incl. Hinglish/Onglish: munh se / munha ru / twacha par).
    String? route;
    if (RegExp(r'by\s+mouth|oral|मुँह|मुंह|munh\s+se|munha\s+ru').hasMatch(lower)) {
      route = 'oral';
    } else if (RegExp(r'injection|inje.?ction').hasMatch(lower)) {
      route = 'injection';
    } else if (RegExp(r'topical|on the skin|त्वचा|twacha\s+par|twacha\s+upare').hasMatch(lower)) {
      route = 'topical';
    }
    if (route != null) {
      if (slots.isEmpty) {
        // No slot yet (first clarification): record route at top level
        // with provenance instead of dropping the answer silently.
        fields = fields.copyWith(route: route);
        setProv('route', route);
      } else {
        for (var i = 0; i < slots.length; i++) {
          if ((slots[i].route ?? '').isEmpty) {
            updateSlot(i, slots[i].copyWith(route: route), 'route', route);
          }
        }
      }
    }
    // Dose quantity + unit for slots missing either (incl. Hinglish/
    // Onglish words: ek/gote = 1, do/dui = 2, aadhi = 1/2, goli = tablet).
    final doseM = RegExp(
            r'(\d+(?:\.\d+)?|half|one|two|1/2|1/4|ek|gote|ekta|do|dui|aadhi)\s*(tablets?|capsules?|ml|drops?|goli|golis|khurak)\b',
            caseSensitive: false)
        .firstMatch(answerText);
    String normQty(String raw) => switch (raw.trim().toLowerCase()) {
          'half' || 'aadhi' || '½' => '1/2',
          'one' || 'ek' || 'gote' || 'ekta' => '1',
          'two' || 'do' || 'dui' => '2',
          _ => raw.trim(),
        };
    String normUnit(String raw) {
      final u = raw.trim().toLowerCase();
      if (u.startsWith('tablet') || u == 'goli' || u == 'golis' || u == 'khurak') return 'tablet';
      if (u.startsWith('capsule')) return 'capsule';
      return u;
    }

    if (doseM != null) {
      for (var i = 0; i < slots.length; i++) {
        if ((slots[i].doseQuantity ?? '').isEmpty ||
            (slots[i].doseUnit ?? '').isEmpty) {
          updateSlot(
              i,
              slots[i].copyWith(
                  doseQuantity: normQty(doseM.group(1)!),
                  doseUnit: normUnit(doseM.group(2)!)),
              'dose_quantity',
              doseM.group(0)!);
          setProv('administrations.${slots[i].slotRef}.dose_unit', doseM.group(0)!);
          break;
        }
      }
    } else {
      // Bare count answer ("ek", "aadhi") fills quantity only.
      final bare = RegExp(r'^\s*(ek|gote|ekta|one|two|do|dui|aadhi|half|1/2|1/4)\s*$',
              caseSensitive: false)
          .firstMatch(lower);
      if (bare != null) {
        for (var i = 0; i < slots.length; i++) {
          if ((slots[i].doseQuantity ?? '').isEmpty) {
            updateSlot(i, slots[i].copyWith(doseQuantity: normQty(bare.group(1)!)),
                'dose_quantity', bare.group(1)!);
            break;
          }
        }
      }
    }
    // Preferred-time words fill alert time when still missing.
    String? prefTime;
    if (RegExp(r'\bsubah\b|\bsakalu\b|\bmorning\b').hasMatch(lower)) {
      prefTime = '08:00';
    } else if (RegExp(r'\braat\b|\braati\b|\bnight\b').hasMatch(lower)) {
      prefTime = '20:00';
    }
    if (prefTime != null) {
      for (var i = 0; i < slots.length; i++) {
        if (slots[i].alertLocalTime == null) {
          updateSlot(i, slots[i].copyWith(alertLocalTime: prefTime),
              'alert_local_time', prefTime);
          break;
        }
      }
    }
    fields = fields.copyWith(administrations: slots);
    // Weekdays / recurrence / dates from explicit words only.
    const dayMap = {
      'monday': 'MO', 'tuesday': 'TU', 'wednesday': 'WE', 'thursday': 'TH',
      'friday': 'FR', 'saturday': 'SA', 'sunday': 'SU',
    };
    final foundDays = dayMap.entries
        .where((e) => RegExp(r'\b' + e.key + r'\b').hasMatch(lower))
        .map((e) => e.value)
        .toList();
    if (foundDays.isNotEmpty) {
      fields = fields.copyWith(
          weekdays: foundDays, recurrence: RecurrenceKind.weekdays);
      setProv('weekdays', foundDays.join(','));
      setProv('recurrence_kind', 'weekdays');
    } else if (RegExp(
            r'every\s+day|daily|रोज़|रोज|din\s+mein\s+(ek|do)|dina\s+ku\s+(thare|dui|eka)|roz|pratyeka\s+dina|once\s+a\s+day|twice')
        .hasMatch(lower) &&
        fields.recurrence == RecurrenceKind.unknown) {
      fields = fields.copyWith(recurrence: RecurrenceKind.daily);
      setProv('recurrence_kind', 'daily');
    }
    final everyN = RegExp(r'every\s+(\d+)\s+days?').firstMatch(lower);
    if (everyN != null) {
      fields = fields.copyWith(
          intervalDays: int.parse(everyN.group(1)!),
          recurrence: RecurrenceKind.everyNdays);
      setProv('interval_days', everyN.group(0)!);
    }
    final dates = RegExp(r'\b(\d{4}-\d{2}-\d{2})\b').allMatches(answerText).toList();
    if (dates.isNotEmpty && fields.startDate == null) {
      fields = fields.copyWith(startDate: dates.first.group(1));
      setProv('start_date', dates.first.group(1)!);
    }
    if (dates.length > 1 && fields.endDate == null) {
      fields = fields.copyWith(endDate: dates[1].group(1));
      setProv('end_date', dates[1].group(1)!);
    }
    if (RegExp(r'\bongoing\b|जारी').hasMatch(lower)) {
      fields = fields.copyWith(ongoingExplicit: true, endDate: null);
      setProv('ongoing_explicit', 'ongoing');
    }
    return ProposalDraft(
      fields: fields,
      provenance: prov,
      identityStatus: draft.identityStatus,
      missingFields: draft.missingFields,
      conflicts: draft.conflicts,
    );
  }

  /// A clarification answer arrives as a new text message that amends the
  /// pending draft: re-run mock extraction on the combined evidence, but
  /// keep prior confirmed fields unless the new text replaces them.
  Future<void> answerClarification(String answer) async {
    if (pendingDraft == null) {
      await sendText(answer);
      return;
    }
    await sendText(answer);
    // sendText replaced pendingDraft from the last message only; if still
    // blocked, the review screen remains the editing surface (manual path).
  }

  // ---- review editing (manual path uses identical safety policy) ------------

  void updatePendingDraft(ProposalDraft draft) {
    pendingDraft = draft;
    final known = evidence.map((e) => e['id'].toString()).toSet();
    if (pendingEvidenceId != null) known.add(pendingEvidenceId!);
    final r = evaluateDraft(draft, knownEvidenceIds: known);
    pendingBlockers = r.blockers;
    canConfirm = r.canConfirm;
    unawaited(persistPendingDraft());
    notifyListeners();
  }

  FieldProvenance correctionProv(String field, String excerpt) =>
      FieldProvenance(
        field: field,
        evidenceId: pendingEvidenceId ?? 'correction',
        sourceKind: 'patient_correction',
        excerpt: excerpt,
        certainty: 'clear',
      );

  // ---- confirmation + scheduling -------------------------------------------

  Future<bool> confirmAndSave() async {
    if (pendingDraft == null || !canConfirm || activeProfileId == null) {
      return false;
    }
    final draft = pendingDraft!;
    final f = draft.fields;
    final known = evidence.map((e) => e['id'].toString()).toSet();
    // Re-validate at confirmation time against current evidence (snapshot).
    final recheck = evaluateDraft(draft, knownEvidenceIds: known);
    if (!recheck.canConfirm) {
      pendingBlockers = recheck.blockers;
      canConfirm = false;
      notifyListeners();
      return false;
    }
    final snapshotHash = sha256Hex(utf8.encode(canonicalJson({
      'fields': f.toJson(),
      'provenance': draft.provenance.map((p) => p.toJson()).toList(),
    })));
    final nowIso = DateTime.now().toUtc().toIso8601String();
    String medicationId = '';
    String versionId = _uuid.v4();
    String? supersedes;
    final horizonEnd = f.endDate == null
        ? DateTime.now().add(const Duration(days: 90))
        : null;
    final spec = ScheduleSpec.fromDraft(f, tz: timeZoneId);
    final occRefs = generateOccurrences(spec, f.administrations,
        horizonEnd: horizonEnd);

    await repo.transact((d) async {
      final meds = repo.collection(d, 'medications');
      Map<String, dynamic>? med;
      for (final m in meds) {
        if (m['profile_id'] == activeProfileId &&
            (m['name'] ?? '').toString().toLowerCase() ==
                (f.medicineLabel ?? '').toLowerCase()) {
          med = m;
        }
      }
      if (med == null) {
        med = {
          'id': _uuid.v4(),
          'profile_id': activeProfileId,
          'name': f.medicineLabel,
          'created_at': nowIso,
        };
        (d['medications'] as List).add(med);
      }
      medicationId = med['id'].toString();
      // Supersede previous confirmed version for this medication.
      final vers = repo.collection(d, 'versions');
      var revision = 1;
      for (final v in vers) {
        if (v['medication_id'] == medicationId && v['status'] == 'confirmed') {
          v['status'] = 'superseded';
          supersedes = v['id'].toString();
          revision = ((v['revision'] as num?)?.toInt() ?? 1) + 1;
        }
      }
      (d['versions'] as List).add({
        'id': versionId,
        'profile_id': activeProfileId,
        'medication_id': medicationId,
        'status': 'confirmed',
        'revision': revision,
        'fields': f.toJson(),
        'provenance': draft.provenance.map((p) => p.toJson()).toList(),
        'identity_status': draft.identityStatus,
        'snapshot_hash': snapshotHash,
        'supersedes_id': supersedes,
        'model_id': 'mock-local-1',
        'created_at': nowIso,
      });
      final scheduleId = _uuid.v4();
      (d['schedules'] as List).add({
        'id': scheduleId,
        'profile_id': activeProfileId,
        'medication_id': medicationId,
        'version_id': versionId,
        'schedule_revision': revision,
        'spec': spec.toJson(),
        'created_at': nowIso,
      });
      // Cancel future occurrences of superseded versions (outbox first).
      final occs = (d['occurrences'] as List);
      for (final o in occs) {
        if (o is Map &&
            o['profile_id'] == activeProfileId &&
            o['medication_id'] == medicationId &&
            o['version_id'] != versionId &&
            o['intake'] == null) {
          o['alarm_status'] = 'cancelled';
          (d['alarm_outbox'] as List).add({
            'op_id': _uuid.v4(),
            'profile_id': activeProfileId,
            'occurrence_key': o['occurrence_key'],
            'request_code': o['request_code'],
            'epoch_millis': o['epoch_millis'],
            'action': 'cancel',
            'state': 'pending',
            'attempts': 0,
            'created_at': nowIso,
          });
        }
      }
      final mapping = repo.collection(d, 'alarm_mapping');
      // Codes must never be reused across versions: reusing the max code
      // made a superseded alarm and its replacement share one
      // PendingIntent (cancelling one could kill the other).
      var nextCode = mapping.fold<int>(
              1000,
              (m, e) => (e['request_code'] as int? ?? 1000) > m
                  ? (e['request_code'] as int)
                  : m) +
          1;
      for (final ref in occRefs) {
        final key =
            '$activeProfileId|$medicationId|$versionId|$revision|${ref.slotRef}|${ref.localDate}T${ref.alertLocalTime}';
        final conv = localToInstant(ref.localDate, ref.alertLocalTime);
        final slot =
            f.administrations.firstWhere((a) => a.slotRef == ref.slotRef);
        final code = nextCode++;
        (d['alarm_mapping'] as List).add({
          'profile_id': activeProfileId,
          'occurrence_key': key,
          'request_code': code,
        });
        (d['occurrences'] as List).add({
          'occurrence_key': key,
          'profile_id': activeProfileId,
          'medication_id': medicationId,
          'version_id': versionId,
          'schedule_revision': revision,
          'slot_ref': ref.slotRef,
          'local_date': ref.localDate,
          'alert_time': ref.alertLocalTime,
          'dose_quantity': slot.doseQuantity,
          'dose_unit': slot.doseUnit,
          'route': slot.route,
          'meal_relation': mealToJson(slot.mealRelation),
          'epoch_millis': conv.instant?.millisecondsSinceEpoch,
          'request_code': code,
          'alarm_status': conv.dstGap ? 'dst_gap_needs_review' : 'pending_os',
          'intake': null,
        });
        if (!conv.dstGap && conv.instant != null) {
          (d['alarm_outbox'] as List).add({
            'op_id': _uuid.v4(),
            'profile_id': activeProfileId,
            'occurrence_key': key,
            'request_code': code,
            'epoch_millis': conv.instant!.millisecondsSinceEpoch,
            'action': 'schedule',
            'state': 'pending',
            'attempts': 0,
            'created_at': nowIso,
          });
        }
      }
      (d['messages'] as List).add({
        'id': _uuid.v4(),
        'profile_id': activeProfileId,
        'role': 'assistant',
        'kind': 'confirmed',
        'text': 'Saved to your private medication memory. Reminders are set '
            'on this device and work offline.',
        'created_at': nowIso,
      });
      (d['audit_events'] as List).add({
        'at': nowIso,
        'event': 'version_confirmed',
        'medication_id': medicationId,
      });
    });

    // Precompute preferred-language spoken tones BEFORE scheduling so
    // alarms never synthesize under time pressure; failures keep bell.
    final toneBySlot = <String, String?>{};
    if (tts.supports(locale)) {
      for (final slot in f.administrations) {
        toneBySlot[slot.slotRef] = await precomputeAlarmTone(
            f.medicineLabel ?? 'Medicine', slot, versionId);
      }
    }
    pendingDraft = null;
    pendingBlockers = [];
    canConfirm = false;
    _clearLastFailed();
    await persistPendingDraft();
    // Ask BEFORE draining the outbox: an alert set for the current minute
    // fires as soon as it is scheduled, and must be allowed to post.
    final notifGranted = await _requestNotificationPermission();
    await processOutbox(toneBySlot: toneBySlot);
    await _refreshViews();
    // Report honestly if notification permission (or exact-alarm access)
    // is still off: scheduled-but-invisible is not "set".
    notice = !notifGranted
        ? 'Saved, but notifications are off — enable Notifications in Settings or reminder alerts won\'t show.'
        : !exactAlarmAllowed
            ? 'Saved. Exact alarms are off, so reminders may be delayed — enable Exact alarms in Settings.'
            : 'Saved. Reminders set on this device.';
    notifyListeners();
    return true;
  }

  /// Idempotent outbox processing; safe to re-run after crash/reboot.
  /// [toneBySlot] carries confirm-time precomputed spoken phrases
  /// (slotRef -> file path); absent slots use the default bell.
  Future<void> processOutbox({Map<String, String?> toneBySlot = const {}}) async {
    final data = await repo.load();
    final outbox = repo
        .collection(data, 'alarm_outbox')
        .where((o) => o['state'] == 'pending' && o['profile_id'] == activeProfileId)
        .toList();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    // Drain EVERY pending op in one batch: capping at 60 starved new
    // schedules behind ~90 supersede-cancels on correction saves, so
    // today's alarm was never registered within its grace window.
    // Crash safety is unchanged: states commit in one transact at the
    // end, so a crash mid-drain replays idempotent schedule/cancel ops.
    final results = <String, String>{};
    final scheduledKeys = <String>{};
    final skippedKeys = <String>{};
    for (final op in outbox) {
      final action = op['action'].toString();
      final code = (op['request_code'] as num?)?.toInt() ?? 0;
      final epoch = (op['epoch_millis'] as num?)?.toInt() ?? 0;
      String newState = 'done';
      var scheduled = false;
      if (action == 'cancel') {
        await alarms.cancel(code);
      } else if (epoch > nowMs - 15 * 60 * 1000) {
        // Grace window matches the intake-logging window (loggable from
        // 15 min before due): a just-passed alert still fires now on
        // save; older ones are skipped honestly below, never silently
        // marked accepted.
        final fresh = await repo.load();
        final occs = repo.collection(fresh, 'occurrences');
        final meds = repo.collection(fresh, 'medications');
        final occ = occs.firstWhere(
            (o) => o['occurrence_key'] == op['occurrence_key'],
            orElse: () => {});
        final medName = meds
            .firstWhere((m) => m['id'] == occ['medication_id'],
                orElse: () => {'name': 'Medicine'})['name']
            .toString();
        final slotRef = occ['slot_ref']?.toString() ?? '';
        final ok = await alarms.schedule(AlarmSpec(
          requestCode: code,
          occurrenceKey: op['occurrence_key'].toString(),
          epochMillis: epoch,
          // Lock-screen privacy: generic title/body (name stays in-app
          // and in the spoken tone only).
          title: alarmNotificationTitle(medName),
          body: alarmNotificationBody(medName, locale),
          soundPath: toneBySlot[slotRef],
        ));
        scheduled = ok;
        newState = ok ? 'done' : 'failed';
        if (scheduled) scheduledKeys.add(op['occurrence_key'].toString());
      } else {
        newState = 'done'; // long past: no catch-up alarm, no dose advice
        if (action == 'schedule') {
          skippedKeys.add(op['occurrence_key'].toString());
        }
      }
      results[op['op_id'].toString()] = newState;
    }
    if (results.isEmpty) return;
    await repo.transact((d) async {
      for (final o in (d['alarm_outbox'] as List)) {
        if (o is Map && results.containsKey(o['op_id'])) {
          o['state'] = results[o['op_id']];
          o['attempts'] = ((o['attempts'] as num?)?.toInt() ?? 0) + 1;
          if (results[o['op_id']] == 'failed') o['last_error'] = 'os_rejected';
        }
      }
      for (final o in (d['occurrences'] as List)) {
        if (o is Map && scheduledKeys.contains(o['occurrence_key'])) {
          o['alarm_status'] = 'accepted_by_os';
        } else if (o is Map && skippedKeys.contains(o['occurrence_key'])) {
          o['alarm_status'] = 'skipped_past';
        }
      }
    });
  }

  // ---- intake ---------------------------------------------------------------

  int _analyzeGen = 0;
  ({String text, List<String> mediaIds, String evidenceId})? _lastFailed;

  /// Cancel any in-flight analysis; stale results are discarded (§2).
  void cancelPending() {
    _analyzeGen++;
    notice = 'Cancelled — nothing was saved from that try.';
    notifyListeners();
  }

  /// Separate clarification reminder (V1.4): reminds the user to ask
  /// the pharmacist — NEVER a medication-taking alarm. Uses a fixed
  /// daily 09:00 device-local alarm with its own request code range,
  /// cancelled when a real medication draft confirms.
  Future<void> scheduleClarificationReminder() async {
    final now = DateTime.now();
    var when = DateTime(now.year, now.month, now.day, 9);
    if (!when.isAfter(now)) when = when.add(const Duration(days: 1));
    final epoch = when.millisecondsSinceEpoch;
    final ok = await alarms.schedule(AlarmSpec(
      requestCode: 99001,
      occurrenceKey: 'clarification-reminder',
      epochMillis: epoch,
      title: alarmNotificationTitle(''),
      body: alarmNotificationBody('', locale),
    ));
    final style = _lastReplyStyle ?? locale;
    await _appendAssistant(
      ok
          ? styleText(
              style,
              'Done — I’ll remind you tomorrow at 9:00 AM to confirm the instructions with your pharmacist.',
              'ठीक है — मैं कल सुबह 9 बजे आपको फार्मासिस्ट से निर्देश पुष्टि करने के लिए याद दिलाऊंगा।',
              'Thik hai — main kal subah 9 baje aapko pharmacist se instructions confirm karne ke liye yaad dilaunga.',
              'Thik achi — mu kal sakalu 9 ta re apananku pharmacist nka tharu instructions confirm kariba pain mone paidebi.',
            )
          : styleText(
              style,
              'Sorry, I couldn’t set that reminder right now. Your draft is saved in Review.',
              'माफ़ कीजिए, मैं अभी वह रिमाइंडर सेट नहीं कर पाया। आपका ड्राफ्ट Review में सहेजा है।',
              'Sorry, main abhi woh reminder set nahi kar paya. Aapka draft Review mein save hai.',
              'Dukkhita, mu ebe sehi reminder set kariparini. Apananka draft Review re save achi.',
            ),
      'clarify_done',
    );
    await _refreshViews();
    notifyListeners();
  }

  /// "I don't know" clarification answer: draft stays a clarifying
  /// reminder only — never a medication reminder (§2 contextual action).
  /// Reply mirrors the user's last chat style.
  Future<void> noteClarificationUnknown() async {
    final style = _lastReplyStyle ?? locale;
    await _appendAssistant(clarifyDoneText(style), 'clarify_done');
    await _refreshViews();
    notifyListeners();
  }

  void _setLastFailed(String text, List<String> mediaIds, String evidenceId) {
    _lastFailed = (text: text, mediaIds: mediaIds, evidenceId: evidenceId);
    unawaited(_persistLastFailed());
  }

  void _clearLastFailed() {
    if (_lastFailed == null) return;
    _lastFailed = null;
    unawaited(_persistLastFailed());
  }

  Future<void> _persistLastFailed() async {
    await repo.transact((d) async {
      final s = Map<String, dynamic>.from((d['settings'] as Map?) ?? {});
      final f = _lastFailed;
      if (f == null || activeProfileId == null) {
        s.remove('last_failed_json');
      } else {
        s['last_failed_json'] = jsonEncode({
          'profile_id': activeProfileId,
          'text': f.text,
          'media_ids': f.mediaIds,
          'evidence_id': f.evidenceId,
        });
      }
      d['settings'] = s;
    });
  }

  void _restoreLastFailed(Map settings) {
    _lastFailed = null;
    final saved = settings['last_failed_json'] as String?;
    if (saved == null || saved.isEmpty || activeProfileId == null) return;
    try {
      final decoded = jsonDecode(saved) as Map<String, dynamic>;
      if (decoded['profile_id']?.toString() != activeProfileId) return;
      final text = decoded['text']?.toString() ?? '';
      final evId = decoded['evidence_id']?.toString() ?? '';
      if (text.isEmpty || evId.isEmpty) return;
      final media =
          ((decoded['media_ids'] as List?) ?? []).map((e) => e.toString()).toList();
      _lastFailed = (text: text, mediaIds: media, evidenceId: evId);
    } catch (_) {
      _lastFailed = null;
    }
  }

  Future<void> retryLastFailed() async {
    final f = _lastFailed;
    if (f == null) return;
    _clearLastFailed();
    await _analyze(text: f.text, mediaIds: f.mediaIds, evidenceId: f.evidenceId);
    await _refreshViews();
    notifyListeners();
  }

  /// Scheduled instant for an occurrence row (device-local wall clock).
  DateTime? occurrenceInstant(Map<String, dynamic> occ) {
    final epoch = (occ['epoch_millis'] as num?)?.toInt();
    if (epoch != null) return DateTime.fromMillisecondsSinceEpoch(epoch);
    final d = occ['local_date']?.toString() ?? '';
    final t = (occ['alert_time'] ?? '00:00').toString();
    return localToInstant(d, t).instant;
  }

  /// A dose can only be logged from 15 minutes before its time until the
  /// end of its day — future doses can never be logged early (§8).
  bool isLoggableNow(Map<String, dynamic> occ, {DateTime? now}) {
    final at = occurrenceInstant(occ);
    if (at == null) return false;
    final n = now ?? DateTime.now();
    return !at.isAfter(n.add(const Duration(minutes: 15)));
  }

  /// Past occurrences only — intake history must never present the future
  /// as history (§8).
  List<Map<String, dynamic>> pastOccurrencesFor(
      String medicationId, {DateTime? now}) {
    final n = now ?? DateTime.now();
    return occurrences.where((o) {
      if (o['medication_id'] != medicationId) return false;
      final at = occurrenceInstant(o);
      return at != null && !at.isAfter(n);
    }).toList()
      ..sort((a, b) =>
          (b['local_date'] ?? '').toString().compareTo((a['local_date'] ?? '').toString()));
  }

  /// Start a correction draft from the confirmed version (§5 edit workflow).
  /// The confirmed version stays active until the correction is confirmed.
  bool startCorrection(String medicationId) {
    final v = versionFor(medicationId);
    if (v == null) return false;
    final draft = ProposalDraft.fromJson({
      'fields': v['fields'],
      'provenance': v['provenance'],
      'identity_status': v['identity_status'],
      'missing_fields': <String>[],
      'conflicts': <String>[],
    });
    pendingDraft = draft;
    final prov = draft.provenance;
    pendingEvidenceId = prov.isNotEmpty ? prov.first.evidenceId : pendingEvidenceId;
    final known = evidence.map((e) => e['id'].toString()).toSet();
    final r = evaluateDraft(draft, knownEvidenceIds: known);
    pendingBlockers = r.blockers;
    canConfirm = r.canConfirm;
    unawaited(persistPendingDraft());
    notifyListeners();
    return true;
  }

  Future<bool> logIntake(String occurrenceKey, String action,
      {int snoozeMinutes = 15}) async {
    final occ = occurrences.firstWhere(
        (o) => o['occurrence_key'] == occurrenceKey,
        orElse: () => {});
    if (occ.isEmpty) return false;
    // Duplicate guard: an already-logged dose cannot be logged again (§8).
    if ((action == 'taken' || action == 'not_taken' || action == 'snooze') &&
        occ['intake'] != null) {
      notice = 'Already logged — tap Undo first to change it.';
      notifyListeners();
      return false;
    }
    if (action == 'undo' && occ['intake'] == null) return false;
    // Future-dose guard (§8): never log before the dose window opens.
    if ((action == 'taken' || action == 'not_taken' || action == 'snooze') &&
        !isLoggableNow(occ)) {
      notice = 'This dose is not due yet.';
      notifyListeners();
      return false;
    }
    final clientActionId = _uuid.v4();
    await repo.transact((d) async {
      final events = (d['intake_events'] as List);
      if (events.any((e) => e is Map && e['client_action_id'] == clientActionId)) {
        return;
      }
      events.add({
        'client_action_id': clientActionId,
        'profile_id': activeProfileId,
        'occurrence_key': occurrenceKey,
        'action': action,
        'at': DateTime.now().toUtc().toIso8601String(),
      });
      for (final o in (d['occurrences'] as List)) {
        if (o is Map && o['occurrence_key'] == occurrenceKey) {
          if (action == 'taken' || action == 'not_taken') {
            o['intake'] = action;
          } else if (action == 'undo') {
            o['intake'] = null;
          } else if (action == 'snooze') {
            o['snoozed_minutes'] = snoozeMinutes;
          }
        }
      }
    });
    if (action == 'snooze') {
      final occ = occurrences.firstWhere(
          (o) => o['occurrence_key'] == occurrenceKey,
          orElse: () => {});
      final epoch = (occ['epoch_millis'] as num?)?.toInt();
      final code = (occ['request_code'] as num?)?.toInt();
      // Snooze changes the alert only, never the clinical schedule.
      final base = epoch ?? DateTime.now().millisecondsSinceEpoch;
      await alarms.schedule(AlarmSpec(
        requestCode: (code ?? 9000) + 500000,
        occurrenceKey: '$occurrenceKey#snooze',
        epochMillis: base + snoozeMinutes * 60000,
        title: 'Snoozed reminder',
        body: 'You snoozed this alert. Open Aushadhi AI to log.',
      ));
    }
    await _refreshViews();
    notifyListeners();
    return true;
  }

  /// Called on every app resume: refreshes permission state from the OS
  /// and, when exact alarms are allowed, re-registers future alarms so a
  /// permission granted in Android Settings takes effect immediately.
  Future<void> onResume() async {
    await reconcile();
    if (exactAlarmAllowed) {
      await reregisterFutureAlarms();
    }
  }

  Future<void> reregisterFutureAlarms() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    var changed = false;
    final currentVersionIds = versions
        .where((v) => v['status'] == 'confirmed')
        .map((v) => v['id'].toString())
        .toSet();
    for (final occ in occurrences) {
      if (occ['intake'] != null) continue;
      // Never resurrect superseded/cancelled/quarantined occurrences
      // (duplicate-alarm root cause + V1.3 finished-med audit).
      if (occ['alarm_status'] == 'cancelled' ||
          occ['alarm_status'] == 'skipped_past' ||
          occ['alarm_status'] == 'quarantined') {
        continue;
      }
      if (!currentVersionIds.contains(occ['version_id']?.toString())) {
        continue;
      }
      final epoch = (occ['epoch_millis'] as num?)?.toInt();
      final code = (occ['request_code'] as num?)?.toInt();
      if (epoch == null || code == null || epoch <= nowMs) continue;
      final medName = medications
          .firstWhere((m) => m['id'] == occ['medication_id'],
              orElse: () => {'name': 'Medicine'})['name']
          .toString();
      final ok = await alarms.schedule(AlarmSpec(
        requestCode: code,
        occurrenceKey: occ['occurrence_key'].toString(),
        epochMillis: epoch,
        title: alarmNotificationTitle(medName),
        body: alarmNotificationBody(medName, locale),
      ));
      if (ok) changed = true;
    }
    if (changed) {
      await _refreshViews();
      notifyListeners();
    }
  }

  /// Drain notification actions queued by the native side.
  Future<void> reconcile() async {
    try {
      final actions = await alarms.drainNotificationActions();
      for (final a in actions) {
        final key = (a['occurrence_key'] ?? '').toString();
        final act = (a['action'] ?? '').toString();
        if (key.isEmpty) continue;
        if (act == 'taken') {
          await logIntake(key, 'taken');
        } else if (act == 'snooze') {
          await logIntake(key, 'snooze');
        }
      }
    } catch (_) {
      // Native side unavailable (tests/web): local state remains source of truth.
    }
    await processOutbox();
    await _refreshViews();
    await _sweepStaleAlarms();
    notice = _reminderHealthSummary();
    notifyListeners();
  }

  /// Cancel OS alarms for occurrence codes that are no longer live
  /// (superseded versions, cancelled/skipped rows), so registrations
  /// leaked by split drains or reinstalls cannot ring twice.
  Future<void> _sweepStaleAlarms() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final currentVersionIds = versions
        .where((v) => v['status'] == 'confirmed')
        .map((v) => v['id'].toString())
        .toSet();
    final keep = <int>{};
    final all = <int>{};
    for (final occ in occurrences) {
      final code = (occ['request_code'] as num?)?.toInt();
      if (code == null) continue;
      all.add(code);
      if (occ['intake'] != null) continue;
      if (occ['alarm_status'] == 'cancelled' ||
          occ['alarm_status'] == 'skipped_past' ||
          occ['alarm_status'] == 'quarantined') {
        continue;
      }
      if (!currentVersionIds.contains(occ['version_id']?.toString())) {
        continue;
      }
      final epoch = (occ['epoch_millis'] as num?)?.toInt();
      if (epoch != null && epoch > nowMs - 15 * 60 * 1000) keep.add(code);
    }
    for (final code in all.difference(keep)) {
      await alarms.cancel(code);
    }
  }

  String _reminderHealthSummary() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final upcoming = occurrences.where((o) {
      final epoch = (o['epoch_millis'] as num?)?.toInt();
      return o['intake'] == null &&
          o['alarm_status'] != 'cancelled' &&
          o['alarm_status'] != 'skipped_past' &&
          o['alarm_status'] != 'quarantined' &&
          epoch != null &&
          epoch > nowMs;
    }).length;
    final base =
        'Reminder check done — $upcoming upcoming reminder(s) on this device.';
    return exactAlarmAllowed
        ? base
        : '$base Exact alarms are off, so reminders may be delayed.';
  }

  Future<List<int>?> loadEvidenceBytes(String evidenceId) async {
    final ev = evidence.firstWhere((e) => e['id'] == evidenceId,
        orElse: () => {});
    final fileName = ev['file_name']?.toString();
    if (fileName == null) return null;
    final stored = await readEvidence(fileName);
    if (stored == null) return null;
    try {
      return await vault.decryptMedia(stored);
    } catch (_) {
      return null;
    }
  }

  /// Archive a medication: confirmed versions become archived, future
  /// alarms are cancelled via the outbox (never silently dropped).
  Future<void> archiveMedication(String medicationId) async {
    await repo.transact((d) async {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      for (final v in (d['versions'] as List)) {
        if (v is Map && v['medication_id'] == medicationId) {
          v['status'] = 'archived';
        }
      }
      for (final o in (d['occurrences'] as List)) {
        if (o is Map &&
            o['medication_id'] == medicationId &&
            o['intake'] == null) {
          o['alarm_status'] = 'cancelled';
          (d['alarm_outbox'] as List).add({
            'op_id': _uuid.v4(),
            'profile_id': activeProfileId,
            'occurrence_key': o['occurrence_key'],
            'request_code': o['request_code'],
            'epoch_millis': o['epoch_millis'],
            'action': 'cancel',
            'state': 'pending',
            'attempts': 0,
            'created_at': nowIso,
          });
        }
      }
    });
    await processOutbox();
    await _refreshViews();
    notifyListeners();
  }

  Future<void> deleteActiveProfile() async {
    if (activeProfileId == null) return;
    final pid = activeProfileId!;
    // Cancel alarms first (best effort), then purge encrypted collections.
    for (final o in occurrences) {
      final code = (o['request_code'] as num?)?.toInt();
      if (code != null) await alarms.cancel(code);
    }
    await repo.deleteProfile(pid);
    profiles = repo.collection(await repo.load(), 'profiles');
    activeProfileId = profiles.isEmpty ? null : profiles.first['id'].toString();
    onboardingDone = profiles.isNotEmpty;
    pendingDraft = null;
    await _refreshViews();
    notifyListeners();
  }

  String exportActiveProfileJson() => jsonEncode(_dataOrEmpty);

  List<Map<String, dynamic>> get todaysOccurrences {
    final today = fmtDate(DateTime.now());
    // Routine shows LIVE doses only: quarantined (unsafe legacy) and
    // cancelled/skipped rows are history, never actionable today.
    // (Audit: duplicate Novax cards came from superseded versions
    // whose occurrences stayed listed with active buttons.)
    final seenKeys = <String>{};
    final live = occurrences.where((o) {
      if (o['local_date'] != today) return false;
      final status = o['alarm_status']?.toString() ?? '';
      if (status == 'quarantined' || status == 'cancelled') return false;
      final vid = o['version_id']?.toString() ?? '';
      final vStatus = versions
          .where((v) => v['id'].toString() == vid)
          .map((v) => v['status']?.toString() ?? '')
          .firstOrNull;
      if (vStatus != null && vStatus != 'confirmed') return false;
      // Dedupe identical (medication, time) from split drains.
      final dedupeKey =
          '${o['medication_id']}|${o['alert_local_time'] ?? o['alert_time'] ?? ''}';
      if (!seenKeys.add(dedupeKey)) return false;
      return true;
    }).toList();
    live.sort((a, b) =>
        (a['alert_local_time'] ?? a['alert_time'] ?? '')
            .toString()
            .compareTo((b['alert_local_time'] ?? b['alert_time'] ?? '').toString()));
    return live;
  }

  Map<String, dynamic>? versionFor(String medicationId) {
    Map<String, dynamic>? best;
    for (final v in versions) {
      if (v['medication_id'] == medicationId && v['status'] == 'confirmed') {
        best = v;
      }
    }
    return best;
  }

  /// Live (confirmed) version only — quarantined/archived/superseded
  /// versions never count. V1.3 audit: Finished meds showed next
  /// reminders because display code scanned all occurrences.
  Map<String, dynamic>? confirmedVersionFor(String medicationId) =>
      versionFor(medicationId);

  /// Future live occurrences for one medicine (confirmed version,
  /// unlogged, not cancelled/quarantined). Empty for Finished meds.
  List<Map<String, dynamic>> upcomingForMedicine(String medicationId) {
    final live = confirmedVersionFor(medicationId);
    if (live == null) return const [];
    final liveId = live['id'].toString();
    final now = DateTime.now();
    final list = occurrences.where((o) {
      if (o['medication_id']?.toString() != medicationId) return false;
      if (o['version_id']?.toString() != liveId) return false;
      if (o['intake'] != null) return false;
      final s = o['alarm_status']?.toString() ?? '';
      if (s == 'cancelled' || s == 'skipped_past' || s == 'quarantined') {
        return false;
      }
      final at = occurrenceInstant(o);
      return at != null && at.isAfter(now);
    }).toList()
      ..sort((a, b) => (occurrenceInstant(a) ?? now)
          .compareTo(occurrenceInstant(b) ?? now));
    return list;
  }

  /// Near-duplicate medicine names for duplicate warnings. Advisory
  /// only — the app must NEVER auto-merge or silently rename
  /// (reviewer P0). Short names (dllo/dolo) need distance ≤2 to
  /// catch double-letter typos; longer names stay at ≤1...2 by length.
  List<String> possibleDuplicateMedicines(String name) {
    final norm = name.trim().toLowerCase();
    if (norm.length < 3) return const [];
    final threshold = norm.length <= 5 ? 2 : 2;
    final out = <String>[];
    for (final m in medications) {
      final other = (m['name'] ?? '').toString().trim();
      if (other.isEmpty) continue;
      final o = other.toLowerCase();
      if (o == norm) continue; // exact same name handled by confirm flow
      if (_editDistance(norm, o) <= threshold) out.add(other);
    }
    return out;
  }

  static int _editDistance(String a, String b) {
    if (a == b) return 0;
    final la = a.length, lb = b.length;
    if ((la - lb).abs() > 2) return 99;
    // Classic DP Levenshtein (correct for substitution+indel combos
    // like dllo->dolo = 2, which greedy two-pointer miscounts).
    var prev = List<int>.generate(lb + 1, (j) => j);
    for (var i = 1; i <= la; i++) {
      final cur = List<int>.filled(lb + 1, 0)..[0] = i;
      for (var j = 1; j <= lb; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var v = prev[j] + 1; // deletion
        final ins = cur[j - 1] + 1;
        if (ins < v) v = ins;
        final sub = prev[j - 1] + cost;
        if (sub < v) v = sub;
        cur[j] = v;
      }
      prev = cur;
    }
    var edits = prev[lb];
    return edits;
  }
}
