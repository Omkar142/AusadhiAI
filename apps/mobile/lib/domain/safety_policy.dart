/// Deterministic safety policy. Not prompt-overridable, not model-overridable.
/// Anything material unknown/conflicting blocks confirmation; the draft then
/// produces only a clarification reminder, never a medication-taking reminder.
library;

import 'models.dart';
import 'scheduler.dart';

class SafetyResult {
  const SafetyResult(this.blockers);
  final List<String> blockers; // field-path codes, localized by UI templates
  bool get canConfirm => blockers.isEmpty;
}

const _criticalTopFields = [
  'medicine_label',
  'recurrence_kind',
];

String? _provFor(List<FieldProvenance> prov, String field) {
  for (final p in prov) {
    if (p.field == field) return p.certainty;
  }
  return null;
}

SafetyResult evaluateDraft(
  ProposalDraft draft, {
  required Set<String> knownEvidenceIds,
}) {
  final b = <String>[];
  final f = draft.fields;

  if (draft.identityStatus == 'unknown' ||
      draft.identityStatus == 'conflicting') {
    b.add('identity_${draft.identityStatus}');
  }
  if ((f.medicineLabel ?? '').trim().isEmpty) {
    b.add('missing:medicine_label');
  }
  if (draft.conflicts.isNotEmpty) b.add('conflict_present');

  for (final mf in draft.missingFields) {
    if (_criticalTopFields.contains(mf) ||
        mf.startsWith('administrations.') ||
        mf == 'start_date' ||
        mf == 'end_date' ||
        mf == 'ongoing_explicit') {
      b.add('missing:$mf');
    }
  }

  // Provenance: every critical field that is present must be evidence-bound
  // with certainty=clear. Uncertain/conflicting certainty blocks.
  void checkProv(String field, bool present) {
    if (!present) return;
    final c = _provFor(draft.provenance, field);
    if (c == null) {
      b.add('no_provenance:$field');
    } else if (c != 'clear') {
      b.add('uncertain:$field');
    }
  }

  checkProv('medicine_label', (f.medicineLabel ?? '').isNotEmpty);
  checkProv('recurrence_kind', f.recurrence != RecurrenceKind.unknown);
  checkProv('start_date', f.startDate != null);
  checkProv('end_date', f.endDate != null);
  checkProv('ongoing_explicit', f.ongoingExplicit != null);
  checkProv('weekdays', (f.weekdays ?? []).isNotEmpty);
  checkProv('interval_days', f.intervalDays != null);

  // Evidence binding: provenance rows must reference known evidence.
  for (final p in draft.provenance) {
    if (!knownEvidenceIds.contains(p.evidenceId)) {
      b.add('unknown_evidence:${p.field}');
    }
  }

  if (f.administrations.isEmpty) b.add('missing:administrations');
  final alertTimes = <String>{};
  for (final a in f.administrations) {
    final base = 'administrations.${a.slotRef}';
    if ((a.doseQuantity ?? '').trim().isEmpty) b.add('missing:$base.dose_quantity');
    if ((a.doseUnit ?? '').trim().isEmpty) b.add('missing:$base.dose_unit');
    if ((a.route ?? '').trim().isEmpty) b.add('missing:$base.route');
    if (a.alertLocalTime == null) b.add('missing:$base.alert_local_time');
    if (a.mealRelation == MealRelation.unknown) {
      b.add('missing:$base.meal_relation');
    }
    if (a.evidenceIds.isEmpty) {
      b.add('missing:$base.evidence_ids');
    } else {
      for (final eid in a.evidenceIds) {
        if (!knownEvidenceIds.contains(eid)) b.add('unknown_evidence:$base');
      }
    }
    checkProv('$base.dose_quantity', (a.doseQuantity ?? '').isNotEmpty);
    checkProv('$base.dose_unit', (a.doseUnit ?? '').isNotEmpty);
    checkProv('$base.route', (a.route ?? '').isNotEmpty);
    checkProv('$base.alert_local_time', a.alertLocalTime != null);
    checkProv('$base.meal_relation', a.mealRelation != MealRelation.unknown);
    if (a.alertLocalTime != null && !alertTimes.add(a.alertLocalTime!)) {
      b.add('duplicate_alert_time:$base');
    }
  }

  // Typed schedule validity (dates, recurrence completeness).
  final spec = ScheduleSpec.fromDraft(f);
  for (final e in validateSchedule(spec, f.administrations)) {
    b.add('schedule:$e');
  }

  return SafetyResult(b.toSet().toList()..sort());
}
