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

/// Parses a reported dose quantity exactly as written (fractions like
/// "1/2" and "½" stay exact strings in the draft; this is only for the
/// plausibility check). Returns null when unparseable. A trailing
/// liquid unit ("5ml") parses when the draft unit is ml/drops.
double? _parseQtyFor(String? s, String unit) {
  if (s == null) return null;
  var t = s.trim().replaceAll('½', '0.5');
  final u = unit.trim().toLowerCase();
  if ((u == 'ml' || u.contains('drop')) &&
      RegExp(r'^\d+(?:\.\d+)?\s*(ml|drops?)$', caseSensitive: false)
          .hasMatch(t)) {
    t = RegExp(r'^\s*(\d+(?:\.\d+)?)', caseSensitive: false)
            .firstMatch(t)!
            .group(1)!;
  }
  if (RegExp(r'^\d{1,3}(,\d{3})+(\.\d+)?$').hasMatch(t)) {
    t = t.replaceAll(',', '');
  } else {
    t = t.replaceAll(',', '.');
  }
  final frac = RegExp(r'^(\d+(?:\.\d+)?)\s*/\s*(\d+(?:\.\d+)?)$').firstMatch(t);
  if (frac != null) {
    final den = double.tryParse(frac.group(2)!);
    final num = double.tryParse(frac.group(1)!);
    if (den == null || den == 0 || num == null) return null;
    return num / den;
  }
  return double.tryParse(t);
}

/// True when the quantity text looks like a printed STRENGTH mistakenly
/// typed as a tablet/capsule count ("150mg", "500 mg" with unit
/// tablet). Strength is never a dose count.
bool looksLikeStrengthInQty(String? qty, String? unit) {
  final q = (qty ?? '').trim().toLowerCase();
  final u = (unit ?? '').trim().toLowerCase();
  if (q.isEmpty) return false;
  final solid = u.contains('tablet') || u.contains('capsule');
  if (!solid) return false;
  return RegExp(r'^\d+(?:\.\d+)?\s*(mg|mcg|g|µg|ug|iu|%)$').hasMatch(q);
}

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
    // Missing entries for a slot the reviewer removed must not linger.
    final slotRefMatch =
        RegExp(r'^administrations\.([A-Za-z0-9_-]+)\.').firstMatch(mf);
    if (slotRefMatch != null &&
        !f.administrations.any((a) => a.slotRef == slotRefMatch.group(1))) {
      continue;
    }
    // A model-listed missing end/start/ongoing must not linger once the
    // reviewer has filled a satisfying duration in Review (end date set,
    // or ongoing explicitly reported): validateSchedule below remains the
    // authoritative duration check.
    // Models sometimes scope top-level fields as
    // administrations.<slot>.<field>; judge those by the top-level value,
    // not as slot deficiencies (they can never be cleared by slot edits).
    final base =
        mf.replaceAll(RegExp(r'^administrations\.[A-Za-z0-9_-]+\.'), '');
    final criticalMissing = switch (base) {
      'medicine_label' => (f.medicineLabel ?? '').trim().isEmpty,
      'recurrence_kind' => f.recurrence == RecurrenceKind.unknown,
      _ => false,
    };
    final slotMissing = mf.startsWith('administrations.') &&
        !const {
          'medicine_label',
          'recurrence_kind',
          'start_date',
          'end_date',
          'ongoing_explicit',
        }.contains(base);
    if (criticalMissing ||
        slotMissing ||
        (base == 'start_date' && f.startDate == null) ||
        (base == 'end_date' && f.endDate == null) ||
        (base == 'ongoing_explicit' &&
            f.endDate == null &&
            f.ongoingExplicit == null)) {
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
  // Only the affirmative ongoing claim needs its own provenance; an
  // explicit false is the absence of that claim and is bound by the
  // end_date provenance instead (picker sets false alongside end date).
  checkProv('ongoing_explicit', f.ongoingExplicit == true);
  checkProv('weekdays', (f.weekdays ?? []).isNotEmpty);
  checkProv('interval_days', f.intervalDays != null);

  // Strength plausibility (structural only): a printed strength carries a
  // number ("500 mg", "10 ml", "5%"). Digit-less text is almost certainly
  // a mis-extraction (e.g. the medicine name repeated) — never a strength.
  final strengthText = (f.printedStrength ?? '').trim();
  if (strengthText.isNotEmpty && !RegExp(r'\d').hasMatch(strengthText)) {
    b.add('implausible:printed_strength');
  }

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
    // Quantity plausibility (structural typo-catchers only, no drug-specific
    // thresholds): unparseable/zero quantities and absurd magnitudes
    // (e.g. "100 tablet" from a misread "1000 mg") must be re-checked.
    // A strength typed as a count ("150mg" + tablet) gets its own
    // specific code so the UI can explain, not just re-ask generically.
    if ((a.doseQuantity ?? '').trim().isNotEmpty) {
      if (looksLikeStrengthInQty(a.doseQuantity, a.doseUnit)) {
        b.add('implausible:$base.dose_quantity.strength');
      } else {
        final qty = _parseQtyFor(a.doseQuantity, a.doseUnit ?? '');
        final unitLower = (a.doseUnit ?? '').trim().toLowerCase();
        final absurd = qty == null ||
            qty <= 0 ||
            ((unitLower.contains('tablet') || unitLower.contains('capsule')) &&
                qty > 50) ||
            ((unitLower == 'ml' || unitLower.contains('drop')) && qty > 5000);
        if (absurd) b.add('implausible:$base.dose_quantity');
      }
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
