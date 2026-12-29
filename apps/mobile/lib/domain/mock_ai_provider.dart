/// Deterministic credential-free [AiProvider] for MOCK_LOCAL milestones.
/// Synthetic-fixture pattern matching only — it never invents values: anything
/// not explicitly matched stays null and becomes a clarification. Connected
/// mode swaps this behind the same interface via the owner-gated gateway.
library;

import '../domain/models.dart';

class MockAiProvider implements AiProvider {
  const MockAiProvider();

  @override
  Future<Proposal> analyze(AnalyzeRequest req) async {
    final text = (req.text ?? '').trim();
    final lower = text.toLowerCase();
    final ev = req.mediaEvidenceIds.isNotEmpty
        ? req.mediaEvidenceIds.first
        : 'text:${req.requestId}';

    // Urgent / missed-dose intents: never produce a medication draft.
    if (RegExp(r'overdose|emergency|chest pain|breathing|unconscious|poison|ज़हर|आपात|साँस').hasMatch(lower)) {
      return Proposal(
        intent: 'urgent_escalation',
        detectedLocale: req.localeHint,
        reply: '', // UI renders approved urgent template; raw reply unused clinically
        drafts: const [],
        clarifications: const [],
        flags: const ['urgent'],
        draftRevision: req.draftRevision,
        evidenceSnapshotId: req.evidenceSnapshotId,
      );
    }
    if (RegExp(r'missed|forgot|छूट गया|भूल गया').hasMatch(lower) &&
        !RegExp(r'\bmg\b|\bml\b').hasMatch(lower)) {
      return Proposal(
        intent: 'intake_report',
        detectedLocale: req.localeHint,
        reply: '',
        drafts: const [],
        clarifications: const [],
        flags: const ['medical_advice_request'],
        draftRevision: req.draftRevision,
        evidenceSnapshotId: req.evidenceSnapshotId,
      );
    }

    final prov = <FieldProvenance>[];
    final missing = <String>[];
    void addProv(String field, String excerpt) => prov.add(FieldProvenance(
          field: field,
          evidenceId: ev,
          sourceKind: 'patient_report',
          excerpt: excerpt,
          certainty: 'clear',
        ));

    // Medicine name + printed strength: "Metformin 500 mg"
    String? name;
    String? strength;
    final nameM = RegExp(r'([A-Za-z][A-Za-z\- ]{1,30}?)\s+(\d+(?:\.\d+)?)\s*(mg|ml|g|mcg)\b')
        .firstMatch(text);
    if (nameM != null) {
      name = nameM.group(1)!.trim();
      strength = '${nameM.group(2)} ${nameM.group(3)}';
      addProv('medicine_label', nameM.group(0)!);
      addProv('printed_strength', nameM.group(0)!);
    } else if (text.isNotEmpty && req.mediaEvidenceIds.isEmpty) {
      // Free text with no recognizable medicine: keep honest unknown identity.
      missing.add('medicine_label');
    } else {
      missing.add('medicine_label'); // photo alone: mock performs no OCR
      missing.add('printed_strength');
    }

    // Dose administrations: "<qty> tablet(s)/capsule(s) ... at HH:mm" groups.
    // Adaptive short answers (Hinglish/Onglish/seniors' natural words):
    // ek/gote/ekta = 1, aadhi = 1/2, do/dui = 2; goli = tablet.
    final timeMatches = RegExp(r'\b([01]\d|2[0-3]):([0-5]\d)\b').allMatches(text).toList();
    final doseMatches = RegExp(
            r'(\d+(?:\.\d+)?|half|one|two|1/2|1/4|ek|gote|ekta|do|dui|aadhi)\s*(tablets?|capsules?|ml|drops?|goli|goli[s]?|khurak)\b',
            caseSensitive: false)
        .allMatches(text)
        .toList();
    // Bare count words without unit ("ek goli" already matched above;
    // a lone "ek" answer to "how much?" means 1 tablet — only when the
    // whole follow-up is just the count, never mid-sentence guessing).
    final bareCount = RegExp(r'^\s*(ek|gote|ekta|one|1)\s*$', caseSensitive: false)
        .firstMatch(lower);
    final bareHalf = RegExp(r'^\s*(aadhi|half|1/2|½)\s*$', caseSensitive: false)
        .firstMatch(lower);
    String normalizeQty(String raw) => switch (raw.trim().toLowerCase()) {
          'half' || 'aadhi' || '½' => '1/2',
          'one' || 'ek' || 'gote' || 'ekta' => '1',
          'two' || 'do' || 'dui' => '2',
          _ => raw.trim(),
        };
    String normalizeUnit(String raw) {
      final u = raw.trim().toLowerCase();
      if (u.startsWith('tablet') || u == 'goli' || u == 'golis') return 'tablet';
      if (u.startsWith('capsule')) return 'capsule';
      if (u == 'khurak') return 'tablet';
      return u;
    }

    final admins = <AdministrationSlot>[];
    final n = doseMatches.length;
    for (var i = 0; i < n; i++) {
      final ref = 'slot${i + 1}';
      final dm = doseMatches[i];
      final qty = normalizeQty(dm.group(1)!);
      final unitKind = normalizeUnit(dm.group(2)!);
      String? alert;
      if (i < timeMatches.length) {
        alert = '${timeMatches[i].group(1)}:${timeMatches[i].group(2)}';
      } else {
        alert = _preferredTime(lower);
      }
      final mealRel = _meal(lower);
      admins.add(AdministrationSlot(
        slotRef: ref,
        doseQuantity: qty,
        doseUnit: unitKind,
        route: _route(lower),
        mealRelation: mealRel,
        alertLocalTime: alert,
        evidenceIds: [ev],
      ));
      addProv('administrations.$ref.dose_quantity', dm.group(0)!);
      addProv('administrations.$ref.dose_unit', dm.group(0)!);
      if (alert != null) addProv('administrations.$ref.alert_local_time', alert);
      if (mealRel != MealRelation.unknown) {
        addProv('administrations.$ref.meal_relation', _mealExcerpt(lower));
      }
      if (_route(lower) != null) addProv('administrations.$ref.route', _routeExcerpt(lower));
      if (alert == null) missing.add('administrations.$ref.alert_local_time');
      if (_route(lower) == null) missing.add('administrations.$ref.route');
      if (mealRel == MealRelation.unknown) missing.add('administrations.$ref.meal_relation');
    }
    // Bare short answers ("ek", "aadhi") form one slot without a unit
    // word — quantity only; unit stays missing for the next question.
    if (admins.isEmpty && (bareCount != null || bareHalf != null)) {
      final raw = (bareCount ?? bareHalf)!.group(1)!;
      final ref = 'slot1';
      final alert = _preferredTime(lower);
      admins.add(AdministrationSlot(
        slotRef: ref,
        doseQuantity: normalizeQty(raw),
        doseUnit: null,
        route: _route(lower),
        mealRelation: _meal(lower),
        alertLocalTime: alert,
        evidenceIds: [ev],
      ));
      addProv('administrations.$ref.dose_quantity', raw);
      if (alert != null) addProv('administrations.$ref.alert_local_time', alert);
      if (alert == null) missing.add('administrations.$ref.alert_local_time');
      if (_route(lower) == null) missing.add('administrations.$ref.route');
      if (_meal(lower) == MealRelation.unknown) {
        missing.add('administrations.$ref.meal_relation');
      }
      missing.add('administrations.$ref.dose_unit');
    }
    if (admins.isEmpty) missing.add('administrations');

    // Recurrence from explicit words only. No interval inference.
    var recurrence = RecurrenceKind.unknown;
    List<String>? weekdays;
    int? intervalDays;
    if (RegExp(r'every\s+(\d+)\s+days?').hasMatch(lower)) {
      recurrence = RecurrenceKind.everyNdays;
      intervalDays = int.parse(RegExp(r'every\s+(\d+)\s+days?').firstMatch(lower)!.group(1)!);
      addProv('interval_days', 'every $intervalDays days');
    } else if (RegExp(r'weekdays|monday|tuesday|wednesday|thursday|friday').hasMatch(lower)) {
      recurrence = RecurrenceKind.weekdays;
      weekdays = _weekdays(lower);
      if (weekdays.isEmpty) missing.add('weekdays');
      addProv('recurrence_kind', 'weekdays');
    } else if (RegExp(r'once\s+only|one\s+time\s+only|single\s+dose').hasMatch(lower)) {
      recurrence = RecurrenceKind.once;
      addProv('recurrence_kind', 'once only');
    } else if (RegExp(
            r'\bdaily\b|every\s+day|twice|once\s+a\s+day|din\s+mein\s+(ek|do)|dina\s+ku\s+(thare|dui|eka)|roz|pratyeka\s+dina')
        .hasMatch(lower)) {
      recurrence = RecurrenceKind.daily;
      addProv('recurrence_kind', 'daily');
    } else {
      missing.add('recurrence_kind');
    }

    // Dates / duration — only when explicitly reported.
    final dateM = RegExp(r'\b(\d{4}-\d{2}-\d{2})\b').allMatches(text).toList();
    String? start, end;
    bool? ongoing;
    if (dateM.isNotEmpty) {
      start = dateM.first.group(1);
      addProv('start_date', start!);
      if (dateM.length > 1) {
        end = dateM[1].group(1);
        addProv('end_date', end!);
      }
    }
    final forDays = RegExp(r'for\s+(\d+)\s+days?').firstMatch(lower);
    if (forDays != null && start != null) {
      final days = int.parse(forDays.group(1)!);
      final s = DateTime.parse(start);
      final e = s.add(Duration(days: days - 1));
      String two(int v) => v.toString().padLeft(2, '0');
      end = '${e.year}-${two(e.month)}-${two(e.day)}';
      addProv('end_date', forDays.group(0)!);
    }
    if (RegExp(r'\bongoing\b|continue\s+indefinitely|जारी').hasMatch(lower)) {
      ongoing = true;
      end = null;
      addProv('ongoing_explicit', 'ongoing');
    }
    if (start == null) missing.add('start_date');
    if (end == null && ongoing != true) missing.add('end_date');

    final topFrequency = RegExp(r'(once|twice)\s+(a\s+)?day', caseSensitive: false)
        .firstMatch(text)
        ?.group(0);

    final draft = ProposalDraft(
      fields: DraftFields(
        medicineLabel: name,
        printedStrength: strength,
        doseQuantity: admins.isNotEmpty ? admins.first.doseQuantity : null,
        doseUnit: admins.isNotEmpty ? admins.first.doseUnit : null,
        route: admins.isNotEmpty ? admins.first.route : null,
        frequency: topFrequency,
        weekdays: weekdays,
        intervalDays: intervalDays,
        mealRelation: admins.isNotEmpty ? admins.first.mealRelation : MealRelation.unknown,
        startDate: start,
        endDate: end,
        ongoingExplicit: ongoing,
        recurrence: recurrence,
        administrations: admins,
      ),
      provenance: prov,
      identityStatus: name != null ? 'patient_reported' : 'unknown',
      missingFields: missing.toSet().toList(),
      conflicts: const [],
    );

    final clarifications = missing
        .take(8)
        .toList(); // field codes; UI renders approved templates

    return Proposal(
      intent: admins.isEmpty && name == null ? 'clarify' : 'capture',
      detectedLocale: req.localeHint,
      reply: '', // never rendered clinically; UI uses templates
      drafts: [draft],
      clarifications: clarifications,
      flags: [
        if (missing.isNotEmpty) 'missing_critical',
        if (req.mediaEvidenceIds.isNotEmpty && name == null) 'uncertain_image',
      ],
      draftRevision: req.draftRevision,
      evidenceSnapshotId: req.evidenceSnapshotId,
    );
  }

  MealRelation _meal(String lower) {
    if (RegExp(r'before\s+(food|meal|breakfast|lunch|dinner)|khane\s+se\s+pehle|khaiba\s+agare|khai\s+agare').hasMatch(lower)) return MealRelation.before;
    if (RegExp(r'after\s+(food|meal|breakfast|lunch|dinner)|khane\s+ke\s+baad|khaiba\s+pare|khaiwa\s+pare').hasMatch(lower)) return MealRelation.after;
    if (RegExp(r'with\s+(food|meal)|khane\s+ke\s+saath|khaiba\s+saathare').hasMatch(lower)) return MealRelation.withFood;
    if (RegExp(r'no\s+(food|meal)\s+(instruction|relation)|empty\s+stomach\s+not\s+reported|bina\s+khane|khali\s+pet').hasMatch(lower)) return MealRelation.explicitNone;
    return MealRelation.unknown;
  }

  String _mealExcerpt(String lower) =>
      RegExp(r'(before|after|with)\s+(food|meal|breakfast|lunch|dinner)')
              .firstMatch(lower)
              ?.group(0) ??
          'food';

  /// Preferred reminder time from natural words only (never invented
  /// when absent): subah/sakalu/morning = 08:00, raat/raati/night = 20:00.
  String? _preferredTime(String lower) {
    if (RegExp(r'\bsubah\b|\bsakalu\b|\bmorning\b').hasMatch(lower)) return '08:00';
    if (RegExp(r'\braat\b|\braati\b|\bnight\b').hasMatch(lower)) return '20:00';
    return null;
  }

  String? _route(String lower) {
    if (RegExp(r'by\s+mouth|\boral\b|मुँह\s*से|मुंह\s*से|munh\s+se|munha\s+ru').hasMatch(lower)) return 'oral';
    if (RegExp(r'\binjection\b|\bsubcutaneous\b|\bintramuscular\b|inje.?ction').hasMatch(lower)) return 'injection';
    if (RegExp(r'\btopical\b|\bskin\b|twacha\s+par|twacha\s+upare').hasMatch(lower)) return 'topical';
    return null;
  }

  String _routeExcerpt(String lower) =>
      RegExp(r'by\s+mouth|\boral\b|\binjection\b|\btopical\b').firstMatch(lower)?.group(0) ?? 'oral';

  List<String> _weekdays(String lower) {
    const map = {
      'monday': 'MO', 'tuesday': 'TU', 'wednesday': 'WE', 'thursday': 'TH',
      'friday': 'FR', 'saturday': 'SA', 'sunday': 'SU',
      'mon': 'MO', 'tue': 'TU', 'wed': 'WE', 'thu': 'TH', 'fri': 'FR',
    };
    return map.entries
        .where((e) => RegExp(r'\b' + e.key + r'\b').hasMatch(lower))
        .map((e) => e.value)
        .toSet()
        .toList();
  }
}
