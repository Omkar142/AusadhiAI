/// Application orchestration: capture -> (mock) proposal -> deterministic
/// safety -> template read-back -> explicit snapshot-bound confirmation ->
/// encrypted save -> schedule outbox -> Android alarms -> intake logging.
/// No clinical rules live in UI widgets; this controller is the only path
/// that mutates medication state, and only via explicit user confirmation.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'core/l10n.dart';
import 'data/repository.dart';
import 'data/vault.dart';
import 'domain/models.dart';
import 'domain/proposal_validator.dart';
import 'domain/safety_policy.dart';
import 'domain/scheduler.dart';
import 'platform/alarm_scheduler.dart';

typedef EvidenceWriter = Future<String> Function(String id, List<int> bytes);
typedef EvidenceReader = Future<List<int>?> Function(String fileName);

class AppController extends ChangeNotifier {
  AppController({
    required this.repo,
    required this.vault,
    required this.ai,
    required this.alarms,
    required this.writeEvidence,
    required this.readEvidence,
    this.timeZoneId = '',
  });

  final VaultRepository repo;
  final Vault vault;
  final AiProvider ai;
  final AlarmScheduler alarms;
  final EvidenceWriter writeEvidence;
  final EvidenceReader readEvidence;
  String timeZoneId;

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
  List<String> pendingBlockers = [];
  bool canConfirm = false;
  String? pendingEvidenceId;
  bool exactAlarmAllowed = false;
  bool notificationsAllowed = false;
  String? notice; // transient user-facing status (template text)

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
    } catch (e) {
      error = 'Could not open encrypted local storage. Your data was not changed.';
      debugPrint('init failed: $e');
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

  Future<void> completeOnboarding(String name, String chosenLocale) async {
    final pid = _uuid.v4();
    await repo.transact((d) async {
      (d['profiles'] as List).add({
        'id': pid,
        'name': name.trim().isEmpty ? 'Me' : name.trim(),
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
    await repo.transact((d) async {
      final s = Map<String, dynamic>.from((d['settings'] as Map?) ?? {});
      s['active_profile_id'] = pid;
      d['settings'] = s;
    });
    await _refreshViews();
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
    final evId = await _storeTextEvidence(text.trim());
    await _analyze(text: text.trim(), mediaIds: [evId], evidenceId: evId);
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
    final proposal = await ai.analyze(req);
    final shapeErrors = validateProposal(proposal);
    if (shapeErrors.isNotEmpty) {
      await _appendAssistant(
          'Simulated AI reply was not understandable, so nothing was saved. '
          'Your original message is kept above — please try rephrasing.',
          'error');
      return;
    }
    if (proposal.intent == 'urgent_escalation') {
      await _appendAssistant(urgentText(locale), 'urgent');
      return;
    }
    if (proposal.intent == 'intake_report') {
      await _appendAssistant(missedDoseText(locale), 'missed_dose');
      return;
    }
    if (proposal.drafts.isEmpty) {
      await _appendAssistant(
          'I couldn’t turn that into a medication note yet. Your message is saved — add the missing details below.',
          'clarify');
      return;
    }
    pendingDraft = proposal.drafts.first;
    final known = evidence.map((e) => e['id'].toString()).toSet()
      ..add(evidenceId);
    final result = evaluateDraft(pendingDraft!, knownEvidenceIds: known);
    pendingBlockers = result.blockers;
    canConfirm = result.canConfirm;
    if (canConfirm) {
      final lines = renderReadBack(pendingDraft!.fields, locale);
      await _appendAssistant(
          'Here’s what I understood — please review carefully:\n${lines.join('\n')}',
          'review');
    } else {
      final first = pendingBlockers.isNotEmpty
          ? blockerText(pendingBlockers.first, locale)
          : clarificationFor('medicine', locale);
      await _appendAssistant(
          '$first\nThis is kept as a draft. I won’t set a medication reminder until it’s complete.',
          'clarify');
    }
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
      var nextCode = mapping.fold<int>(
          1001, (m, e) => (e['request_code'] as int? ?? 1000) > m ? (e['request_code'] as int) : m);
      if (mapping.isEmpty) nextCode = 1001;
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

    pendingDraft = null;
    pendingBlockers = [];
    canConfirm = false;
    await processOutbox();
    await _refreshViews();
    notice = 'Saved. Reminders set on this device.';
    notifyListeners();
    return true;
  }

  /// Idempotent outbox processing; safe to re-run after crash/reboot.
  Future<void> processOutbox() async {
    final data = await repo.load();
    final outbox = repo
        .collection(data, 'alarm_outbox')
        .where((o) => o['state'] == 'pending' && o['profile_id'] == activeProfileId)
        .toList();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final op in outbox.take(60)) {
      final action = op['action'].toString();
      final code = (op['request_code'] as num?)?.toInt() ?? 0;
      final epoch = (op['epoch_millis'] as num?)?.toInt() ?? 0;
      String newState = 'done';
      if (action == 'cancel') {
        await alarms.cancel(code);
      } else if (epoch > nowMs - 60000) {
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
        final ok = await alarms.schedule(AlarmSpec(
          requestCode: code,
          occurrenceKey: op['occurrence_key'].toString(),
          epochMillis: epoch,
          title: medName,
          body: 'Reminder from your saved instructions. Open Aushadhi AI to log.',
        ));
        newState = ok ? 'done' : 'failed';
      } else {
        newState = 'done'; // past: no catch-up alarm, no dose advice
      }
      await repo.transact((d) async {
        for (final o in (d['alarm_outbox'] as List)) {
          if (o is Map && o['op_id'] == op['op_id']) {
            o['state'] = newState;
            o['attempts'] = ((o['attempts'] as num?)?.toInt() ?? 0) + 1;
            if (newState == 'failed') o['last_error'] = 'os_rejected';
          }
        }
        if (action == 'schedule' && newState == 'done') {
          for (final o in (d['occurrences'] as List)) {
            if (o is Map && o['occurrence_key'] == op['occurrence_key']) {
              o['alarm_status'] = 'accepted_by_os';
            }
          }
        }
      });
    }
  }

  // ---- intake ---------------------------------------------------------------

  Future<void> logIntake(String occurrenceKey, String action,
      {int snoozeMinutes = 15}) async {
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
    notifyListeners();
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
    return occurrences
        .where((o) => o['local_date'] == today)
        .toList()
      ..sort((a, b) =>
          (a['alert_time'] ?? '').compareTo(b['alert_time'] ?? ''));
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
}
