/// Immutable local-mock milestone: [MOCK_LOCAL] provider. Connected mode reuses
/// the same [AiProvider] contract behind the owner-gated gateway (see
/// specs/AI_INTELLIGENCE.md). This file is the Dart mirror of
/// contracts/proposal.schema.json v1.1 — keep them in sync via tests.
library;

enum RecurrenceKind { daily, weekdays, everyNdays, once, unsupported, unknown }

RecurrenceKind recurrenceFromJson(String? v) => switch (v) {
      'daily' => RecurrenceKind.daily,
      'weekdays' => RecurrenceKind.weekdays,
      'every_n_days' => RecurrenceKind.everyNdays,
      'once' => RecurrenceKind.once,
      'unsupported' => RecurrenceKind.unsupported,
      _ => RecurrenceKind.unknown,
    };

String recurrenceToJson(RecurrenceKind k) => switch (k) {
      RecurrenceKind.daily => 'daily',
      RecurrenceKind.weekdays => 'weekdays',
      RecurrenceKind.everyNdays => 'every_n_days',
      RecurrenceKind.once => 'once',
      RecurrenceKind.unsupported => 'unsupported',
      RecurrenceKind.unknown => 'unknown',
    };

enum MealRelation { before, after, withFood, explicitNone, unknown }

MealRelation mealFromJson(String? v) => switch (v) {
      'before' => MealRelation.before,
      'after' => MealRelation.after,
      'with' => MealRelation.withFood,
      'explicit_none' => MealRelation.explicitNone,
      _ => MealRelation.unknown,
    };

String mealToJson(MealRelation m) => switch (m) {
      MealRelation.before => 'before',
      MealRelation.after => 'after',
      MealRelation.withFood => 'with',
      MealRelation.explicitNone => 'explicit_none',
      MealRelation.unknown => 'unknown',
    };

class AdministrationSlot {
  const AdministrationSlot({
    required this.slotRef,
    this.doseQuantity,
    this.doseUnit,
    this.route,
    this.reportedTiming,
    this.mealRelation = MealRelation.unknown,
    this.meal,
    this.alertLocalTime,
    this.evidenceIds = const [],
  });

  final String slotRef;
  final String? doseQuantity; // exact reported string, never a float
  final String? doseUnit;
  final String? route;
  final String? reportedTiming;
  final MealRelation mealRelation;
  final String? meal;
  final String? alertLocalTime; // HH:mm, user alert preference
  final List<String> evidenceIds;

  AdministrationSlot copyWith({
    String? doseQuantity,
    String? doseUnit,
    String? route,
    String? reportedTiming,
    MealRelation? mealRelation,
    String? meal,
    String? alertLocalTime,
    List<String>? evidenceIds,
  }) =>
      AdministrationSlot(
        slotRef: slotRef,
        doseQuantity: doseQuantity ?? this.doseQuantity,
        doseUnit: doseUnit ?? this.doseUnit,
        route: route ?? this.route,
        reportedTiming: reportedTiming ?? this.reportedTiming,
        mealRelation: mealRelation ?? this.mealRelation,
        meal: meal ?? this.meal,
        alertLocalTime: alertLocalTime ?? this.alertLocalTime,
        evidenceIds: evidenceIds ?? this.evidenceIds,
      );

  Map<String, dynamic> toJson() => {
        'slot_ref': slotRef,
        'dose_quantity': doseQuantity,
        'dose_unit': doseUnit,
        'route': route,
        'reported_timing': reportedTiming,
        'meal_relation': mealRelation == MealRelation.unknown
            ? null
            : mealToJson(mealRelation),
        'meal': meal,
        'alert_local_time': alertLocalTime,
        'evidence_ids': evidenceIds,
      };

  factory AdministrationSlot.fromJson(Map<String, dynamic> j) =>
      AdministrationSlot(
        slotRef: j['slot_ref'] as String? ?? '',
        doseQuantity: j['dose_quantity'] as String?,
        doseUnit: j['dose_unit'] as String?,
        route: j['route'] as String?,
        reportedTiming: j['reported_timing'] as String?,
        mealRelation: mealFromJson(j['meal_relation'] as String?),
        meal: j['meal'] as String?,
        alertLocalTime: j['alert_local_time'] as String?,
        evidenceIds: ((j['evidence_ids'] as List?) ?? [])
            .map((e) => e.toString())
            .toList(),
      );
}

/// Field-level provenance. Source kind is assigned by the app/user, never
/// upgraded by a provider (specs/AI_OUTPUT_AND_TRUST.md).
class FieldProvenance {
  const FieldProvenance({
    required this.field,
    required this.evidenceId,
    required this.sourceKind,
    required this.excerpt,
    required this.certainty,
  });
  final String field; // e.g. medicine_label, administrations.slot1.dose_quantity
  final String evidenceId;
  final String sourceKind; // patient_report|printed_label|patient_correction|...
  final String excerpt;
  final String certainty; // clear|uncertain|conflicting

  Map<String, dynamic> toJson() => {
        'field': field,
        'evidence_id': evidenceId,
        'source_kind': sourceKind,
        'excerpt': excerpt,
        'certainty': certainty,
      };
  factory FieldProvenance.fromJson(Map<String, dynamic> j) => FieldProvenance(
        field: (j['field'] ?? '').toString(),
        evidenceId: (j['evidence_id'] ?? '').toString(),
        sourceKind: (j['source_kind'] ?? 'patient_report').toString(),
        excerpt: (j['excerpt'] ?? '').toString(),
        certainty: (j['certainty'] ?? 'uncertain').toString(),
      );
}

class DraftFields {
  const DraftFields({
    this.medicineLabel,
    this.printedStrength,
    this.doseQuantity,
    this.doseUnit,
    this.route,
    this.frequency,
    this.weekdays,
    this.intervalDays,
    this.mealRelation = MealRelation.unknown,
    this.meal,
    this.durationReported,
    this.startDate,
    this.endDate,
    this.ongoingExplicit,
    this.alertPreference,
    this.recurrence = RecurrenceKind.unknown,
    this.administrations = const [],
  });

  final String? medicineLabel;
  final String? printedStrength;
  final String? doseQuantity;
  final String? doseUnit;
  final String? route;
  final String? frequency; // free-text evidence only; never parsed by scheduler
  final List<String>? weekdays; // MO..SU
  final int? intervalDays;
  final MealRelation mealRelation;
  final String? meal;
  final String? durationReported;
  final String? startDate; // yyyy-MM-dd, explicitly reported
  final String? endDate; // inclusive; null iff ongoingExplicit == true
  final bool? ongoingExplicit;
  final String? alertPreference;
  final RecurrenceKind recurrence;
  final List<AdministrationSlot> administrations;

  static const _unset = Object();

  /// endDate/ongoingExplicit use a sentinel so callers can explicitly
  /// clear them to null (Review ongoing toggle, answer-hint "ongoing");
  /// the `??` pattern used for the other fields cannot represent "clear".
  DraftFields copyWith({
    String? medicineLabel,
    String? printedStrength,
    String? doseQuantity,
    String? doseUnit,
    String? route,
    String? frequency,
    List<String>? weekdays,
    int? intervalDays,
    MealRelation? mealRelation,
    String? meal,
    String? durationReported,
    String? startDate,
    Object? endDate = _unset,
    Object? ongoingExplicit = _unset,
    String? alertPreference,
    RecurrenceKind? recurrence,
    List<AdministrationSlot>? administrations,
  }) =>
      DraftFields(
        medicineLabel: medicineLabel ?? this.medicineLabel,
        printedStrength: printedStrength ?? this.printedStrength,
        doseQuantity: doseQuantity ?? this.doseQuantity,
        doseUnit: doseUnit ?? this.doseUnit,
        route: route ?? this.route,
        frequency: frequency ?? this.frequency,
        weekdays: weekdays ?? this.weekdays,
        intervalDays: intervalDays ?? this.intervalDays,
        mealRelation: mealRelation ?? this.mealRelation,
        meal: meal ?? this.meal,
        durationReported: durationReported ?? this.durationReported,
        startDate: startDate ?? this.startDate,
        endDate:
            identical(endDate, _unset) ? this.endDate : endDate as String?,
        ongoingExplicit: identical(ongoingExplicit, _unset)
            ? this.ongoingExplicit
            : ongoingExplicit as bool?,
        alertPreference: alertPreference ?? this.alertPreference,
        recurrence: recurrence ?? this.recurrence,
        administrations: administrations ?? this.administrations,
      );

  Map<String, dynamic> toJson() => {
        'medicine_label': medicineLabel,
        'printed_strength': printedStrength,
        'dose_quantity': doseQuantity,
        'dose_unit': doseUnit,
        'route': route,
        'frequency': frequency,
        'weekdays': weekdays,
        'interval_days': intervalDays,
        'meal_relation':
            mealRelation == MealRelation.unknown ? null : mealToJson(mealRelation),
        'meal': meal,
        'duration_reported': durationReported,
        'start_date': startDate,
        'end_date': endDate,
        'ongoing_explicit': ongoingExplicit,
        'alert_preference': alertPreference,
        'recurrence_kind': recurrenceToJson(recurrence),
        'administrations': administrations.map((a) => a.toJson()).toList(),
      };

  factory DraftFields.fromJson(Map<String, dynamic> j) => DraftFields(
        medicineLabel: j['medicine_label'] as String?,
        printedStrength: j['printed_strength'] as String?,
        doseQuantity: j['dose_quantity'] as String?,
        doseUnit: j['dose_unit'] as String?,
        route: j['route'] as String?,
        frequency: j['frequency'] as String?,
        weekdays: (j['weekdays'] as List?)?.map((e) => e.toString()).toList(),
        intervalDays: (j['interval_days'] as num?)?.toInt(),
        mealRelation: mealFromJson(j['meal_relation'] as String?),
        meal: j['meal'] as String?,
        durationReported: j['duration_reported'] as String?,
        startDate: j['start_date'] as String?,
        endDate: j['end_date'] as String?,
        ongoingExplicit: j['ongoing_explicit'] as bool?,
        alertPreference: j['alert_preference'] as String?,
        recurrence: recurrenceFromJson(j['recurrence_kind'] as String?),
        administrations: ((j['administrations'] as List?) ?? [])
            .map((e) => AdministrationSlot.fromJson(
                Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class ProposalDraft {
  const ProposalDraft({
    required this.fields,
    required this.provenance,
    required this.identityStatus,
    required this.missingFields,
    required this.conflicts,
  });
  final DraftFields fields;
  final List<FieldProvenance> provenance;
  final String identityStatus; // readable_label|patient_reported|unknown|conflicting
  final List<String> missingFields;
  final List<String> conflicts;

  Map<String, dynamic> toJson() => {
        'fields': fields.toJson(),
        'provenance': provenance.map((p) => p.toJson()).toList(),
        'identity_status': identityStatus,
        'missing_fields': missingFields,
        'conflicts': conflicts,
      };
  factory ProposalDraft.fromJson(Map<String, dynamic> j) => ProposalDraft(
        fields: DraftFields.fromJson(
            Map<String, dynamic>.from(j['fields'] as Map)),
        provenance: ((j['provenance'] as List?) ?? [])
            .map((e) =>
                FieldProvenance.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        identityStatus: (j['identity_status'] ?? 'unknown').toString(),
        missingFields:
            ((j['missing_fields'] as List?) ?? []).map((e) => e.toString()).toList(),
        conflicts:
            ((j['conflicts'] as List?) ?? []).map((e) => e.toString()).toList(),
      );
}

/// Untrusted provider proposal envelope (schema 1.1). Raw [reply] must never
/// be rendered as a clinical instruction.
class Proposal {
  const Proposal({
    required this.intent,
    required this.detectedLocale,
    required this.reply,
    required this.drafts,
    required this.clarifications,
    required this.flags,
    required this.draftRevision,
    required this.evidenceSnapshotId,
  });
  static const schemaVersion = '1.1';
  final String intent; // capture|clarify|recall|intake_report|other|urgent_escalation
  final String? detectedLocale;
  final String reply;
  final List<ProposalDraft> drafts;
  final List<String> clarifications;
  final List<String> flags;
  final int draftRevision;
  final String evidenceSnapshotId;

  Map<String, dynamic> toJson() => {
        'schema_version': schemaVersion,
        'intent': intent,
        'detected_locale': detectedLocale,
        'reply': reply,
        'drafts': drafts.map((d) => d.toJson()).toList(),
        'clarifications': clarifications,
        'flags': flags,
        'draft_revision': draftRevision,
        'evidence_snapshot_id': evidenceSnapshotId,
      };

  factory Proposal.fromJson(Map<String, dynamic> j) => Proposal(
        intent: (j['intent'] ?? 'other').toString(),
        detectedLocale: j['detected_locale'] as String?,
        reply: (j['reply'] ?? '').toString(),
        drafts: ((j['drafts'] as List?) ?? [])
            .map((e) =>
                ProposalDraft.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        clarifications:
            ((j['clarifications'] as List?) ?? []).map((e) => e.toString()).toList(),
        flags: ((j['flags'] as List?) ?? []).map((e) => e.toString()).toList(),
        draftRevision: (j['draft_revision'] as num?)?.toInt() ?? 0,
        evidenceSnapshotId: (j['evidence_snapshot_id'] ?? '').toString(),
      );
}

class AnalyzeRequest {
  const AnalyzeRequest({
    required this.requestId,
    required this.draftRevision,
    required this.evidenceSnapshotId,
    required this.localeHint,
    this.text,
    this.mediaEvidenceIds = const [],
    this.contextRefs = const [],
  });
  final String requestId;
  final int draftRevision;
  final String evidenceSnapshotId;
  final String localeHint;
  final String? text;
  final List<String> mediaEvidenceIds;
  final List<String> contextRefs; // local record refs only; finite context
}

abstract interface class AiProvider {
  Future<Proposal> analyze(AnalyzeRequest request);
}

/// Stable client-facing failure for connected AI calls. Carries only the
/// gateway error code (never raw model/server text); the UI maps it to an
/// approved template.
class AiProviderException implements Exception {
  const AiProviderException(this.code, {this.message, this.retryAfterSeconds});
  final String code;
  final String? message;
  final int? retryAfterSeconds;

  bool get needsReenroll => code == 'unauthorized';

  bool get retryable => const {
        'rate_limited',
        'busy',
        'quota_exceeded',
        'ai_unavailable',
        'ai_timeout',
        'network',
        'malformed_output',
      }.contains(code);

  @override
  String toString() => 'AiProviderException($code)';
}
