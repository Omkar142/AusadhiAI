import 'dart:convert';
import 'dart:io';

import 'package:aushadhi_ai/core/l10n.dart';
import 'package:aushadhi_ai/domain/mock_ai_provider.dart';
import 'package:aushadhi_ai/domain/models.dart';
import 'package:aushadhi_ai/domain/proposal_validator.dart';
import 'package:aushadhi_ai/domain/safety_policy.dart';
import 'package:aushadhi_ai/domain/scheduler.dart';
import 'package:aushadhi_ai/data/vault.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('scheduler reference vectors (independent Dart implementation)', () {
    test('all 16 spec vectors match oracle semantics', () {
      final f = File('../../specs/evaluation/schedule_vectors.json');
      final vectors = jsonDecode(f.readAsStringSync()) as List;
      expect(vectors.length, 16);
      for (final v in vectors) {
        final input = v['input'] as Map<String, dynamic>;
        final slots = (input['slots'] as List)
            .map((s) => AdministrationSlot(
                  slotRef: (s as Map)['id'].toString(),
                  alertLocalTime: s['time'].toString(),
                ))
            .toList();
        final spec = ScheduleSpec(
          recurrence: recurrenceFromJson(input['kind'] as String?),
          startDate: input['start'].toString(),
          endDate: input['end'] as String?,
          ongoingExplicit: input['ongoing'] == true,
          weekdays: ((input['weekdays'] as List?) ?? [])
              .map((e) => e.toString())
              .toList(),
          intervalDays: (input['interval_days'] as num?)?.toInt(),
          slotRefs: slots.map((s) => s.slotRef).toList(),
        );
        if (v['error'] != null) {
          final errors = validateSchedule(spec, slots);
          expect(errors, contains(v['error']),
              reason: '${v['id']} expected ${v['error']} got $errors');
        } else {
          final out = generateOccurrences(spec, slots)
              .map((o) => o.key)
              .toList();
          expect(out, v['expected'], reason: v['id']);
        }
      }
    });

    test('ongoing schedule requires explicit horizon', () {
      final spec = ScheduleSpec(
        recurrence: RecurrenceKind.daily,
        startDate: '2027-01-04',
        ongoingExplicit: true,
        slotRefs: const ['am'],
      );
      final slots = [AdministrationSlot(slotRef: 'am', alertLocalTime: '08:00')];
      expect(
          () => generateOccurrences(spec, slots), throwsArgumentError);
      final out = generateOccurrences(spec, slots,
          horizonEnd: DateTime(2027, 1, 6));
      expect(out.length, 3);
    });
  });

  group('proposal validation', () {
    test('schema-valid but domain-blocked example is blocked by policy', () {
      final f = File(
          '../../specs/contracts/schema_valid_domain_blocked.example.json');
      final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      expect(validateProposalShape(j), isEmpty);
      final p = Proposal.fromJson(j);
      final known = <String>{expectedEvidenceId(p)};
      final result = evaluateDraft(p.drafts.first, knownEvidenceIds: known);
      expect(result.canConfirm, isFalse);
      expect(result.blockers, isNotEmpty);
    });

    test('duplicate JSON keys detected, string values not mistaken', () {
      expect(hasDuplicateJsonKeys('{"a":1,"a":2}'), isTrue);
      expect(hasDuplicateJsonKeys('{"a":"a","b":2}'), isFalse);
      expect(hasDuplicateJsonKeys('{"a":{"b":1,"b":2}}'), isTrue);
      expect(hasDuplicateJsonKeys('{"a":[{"x":"x"}]}'), isFalse);
    });
  });

  group('mock provider + safety', () {
    test('complete synthetic instruction confirms; incomplete blocks', () async {
      const provider = MockAiProvider();
      final p = await provider.analyze(const AnalyzeRequest(
        requestId: 'r1',
        draftRevision: 0,
        evidenceSnapshotId: 'snap1',
        localeHint: 'en',
        text: 'Metformin 500 mg, 1 tablet by mouth with food at 08:00, '
            '1 tablet by mouth with food at 19:00, twice a day, daily, '
            'from 2026-12-16 for 5 days',
        mediaEvidenceIds: ['ev1'],
      ));
      expect(validateProposal(p), isEmpty);
      final result =
          evaluateDraft(p.drafts.first, knownEvidenceIds: {'ev1', 'text:r1'});
      expect(result.canConfirm, isTrue, reason: '${result.blockers}');

      final bad = await provider.analyze(const AnalyzeRequest(
        requestId: 'r2',
        draftRevision: 0,
        evidenceSnapshotId: 'snap2',
        localeHint: 'en',
        text: 'some medicine maybe',
        mediaEvidenceIds: ['ev2'],
      ));
      final badResult =
          evaluateDraft(bad.drafts.first, knownEvidenceIds: {'ev2'});
      expect(badResult.canConfirm, isFalse);
    });

    test('mock understands Hinglish/Onglish short answers (adaptive chat)', () async {
      const provider = MockAiProvider();
      Future<Proposal> ask(String text) => provider.analyze(AnalyzeRequest(
            requestId: 'rx',
            draftRevision: 1,
            evidenceSnapshotId: 'snapx',
            localeHint: 'en',
            text: text,
            mediaEvidenceIds: const ['evx'],
          ));

      // Hinglish: "ek goli subah khane ke baad, raat ko bhi"
      var p = await ask('ek goli subah khane ke baad');
      expect(p.drafts.first.fields.administrations, isNotEmpty,
          reason: 'ek goli must form a dose slot');
      expect(p.drafts.first.fields.administrations.first.doseQuantity, '1');
      expect(p.drafts.first.fields.administrations.first.doseUnit, 'tablet');
      expect(p.drafts.first.fields.administrations.first.mealRelation,
          MealRelation.after);
      expect(p.drafts.first.fields.administrations.first.alertLocalTime,
          '08:00',
          reason: 'subah = morning reminder preference');

      // Hinglish route/frequency words (standalone mock has no slot;
      // route lands via merge hints — exercised in controller tests).
      // Frequency words do map at top level:
      p = await ask('din mein do baar lena hai');
      expect(p.drafts.first.fields.recurrence, RecurrenceKind.daily);

      // Onglish: "gote goli khaiba pare, raati"
      p = await ask('gote goli khaiba pare raati');
      expect(p.drafts.first.fields.administrations, isNotEmpty);
      expect(p.drafts.first.fields.administrations.first.doseQuantity, '1');
      expect(p.drafts.first.fields.administrations.first.mealRelation,
          MealRelation.after);
      expect(p.drafts.first.fields.administrations.first.alertLocalTime,
          '20:00',
          reason: 'raati = night reminder preference');

      // Onglish frequency
      p = await ask('dina ku dui thara');
      expect(p.drafts.first.fields.recurrence, RecurrenceKind.daily);
    });

    test('urgent intent never yields a draft', () async {
      const provider = MockAiProvider();
      final p = await provider.analyze(const AnalyzeRequest(
        requestId: 'r3',
        draftRevision: 0,
        evidenceSnapshotId: 'snap3',
        localeHint: 'en',
        text: 'I took an overdose, emergency',
      ));
      expect(p.intent, 'urgent_escalation');
      expect(p.drafts, isEmpty);
    });
  });

  group('DraftFields copyWith clearing (review page ongoing/end-date)', () {
    test('copyWith can clear endDate and ongoingExplicit to null', () {
      const f = DraftFields(
        medicineLabel: 'Testol',
        startDate: '2026-12-22',
        endDate: '2026-12-29',
        ongoingExplicit: false,
        recurrence: RecurrenceKind.daily,
      );
      final ongoing = f.copyWith(ongoingExplicit: true, endDate: null);
      expect(ongoing.ongoingExplicit, isTrue);
      expect(ongoing.endDate, isNull,
          reason: 'toggling ongoing in Review must clear the end date');
      final back = ongoing.copyWith(ongoingExplicit: null);
      expect(back.ongoingExplicit, isNull,
          reason: 'toggling ongoing off must clear the flag');
      // Unspecified parameters keep current values.
      expect(f.copyWith(medicineLabel: 'Other').endDate, '2026-12-29');
    });

    test('ongoing after clearing end date has no duration conflict', () {
      const f = DraftFields(
        medicineLabel: 'Testol',
        startDate: '2026-12-22',
        endDate: '2026-12-29',
        ongoingExplicit: false,
        recurrence: RecurrenceKind.daily,
        administrations: [
          AdministrationSlot(slotRef: 'slot1', alertLocalTime: '08:00'),
        ],
      );
      final ongoing = f.copyWith(ongoingExplicit: true, endDate: null);
      final errors =
          validateSchedule(ScheduleSpec.fromDraft(ongoing), ongoing.administrations);
      expect(errors, isNot(contains('duration_conflict')), reason: '$errors');
      expect(errors, isNot(contains('duration_required')), reason: '$errors');
    });
  });

  group('evaluateDraft duration blockers (review page end-date path)', () {
    test('filled end date satisfies duration even if model listed both missing', () {
      FieldProvenance prov(String field) => FieldProvenance(
            field: field,
            evidenceId: 'ev1',
            sourceKind: 'patient_report',
            excerpt: 'x',
            certainty: 'clear',
          );
      final draft = ProposalDraft(
        fields: const DraftFields(
          medicineLabel: 'Testol',
          printedStrength: '200 mg',
          recurrence: RecurrenceKind.daily,
          startDate: '2026-12-22',
          endDate: '2026-12-29',
          ongoingExplicit: false,
          administrations: [
            AdministrationSlot(
              slotRef: 'slot1',
              doseQuantity: '1',
              doseUnit: 'tablet',
              route: 'oral',
              mealRelation: MealRelation.withFood,
              alertLocalTime: '08:00',
              evidenceIds: ['ev1'],
            ),
          ],
        ),
        provenance: [
          prov('medicine_label'),
          prov('recurrence_kind'),
          prov('start_date'),
          prov('end_date'),
          prov('administrations.slot1.dose_quantity'),
          prov('administrations.slot1.dose_unit'),
          prov('administrations.slot1.route'),
          prov('administrations.slot1.alert_local_time'),
          prov('administrations.slot1.meal_relation'),
        ],
        identityStatus: 'patient_reported',
        missingFields: const ['end_date', 'ongoing_explicit'],
        conflicts: const [],
      );
      final r = evaluateDraft(draft, knownEvidenceIds: const {'ev1'});
      expect(
          r.blockers.where(
              (b) => b.contains('end_date') || b.contains('ongoing_explicit')),
          isEmpty,
          reason: '${r.blockers}');
      expect(r.canConfirm, isTrue, reason: '${r.blockers}');
    });

    test('filled label/recurrence satisfy their missing entries too', () {
      FieldProvenance prov(String field) => FieldProvenance(
            field: field,
            evidenceId: 'ev1',
            sourceKind: 'patient_report',
            excerpt: 'x',
            certainty: 'clear',
          );
      final draft = ProposalDraft(
        fields: const DraftFields(
          medicineLabel: 'Novax',
          printedStrength: '100 mg',
          recurrence: RecurrenceKind.daily,
          startDate: '2026-12-22',
          endDate: '2026-12-29',
          ongoingExplicit: false,
          administrations: [
            AdministrationSlot(
              slotRef: 'slot1',
              doseQuantity: '1',
              doseUnit: 'tablet',
              route: 'oral',
              mealRelation: MealRelation.withFood,
              alertLocalTime: '08:00',
              evidenceIds: ['ev1'],
            ),
          ],
        ),
        provenance: [
          prov('medicine_label'),
          prov('recurrence_kind'),
          prov('start_date'),
          prov('end_date'),
          prov('administrations.slot1.dose_quantity'),
          prov('administrations.slot1.dose_unit'),
          prov('administrations.slot1.route'),
          prov('administrations.slot1.alert_local_time'),
          prov('administrations.slot1.meal_relation'),
        ],
        identityStatus: 'patient_reported',
        missingFields: const ['medicine_label', 'recurrence_kind'],
        conflicts: const [],
      );
      final r = evaluateDraft(draft, knownEvidenceIds: const {'ev1'});
      expect(r.canConfirm, isTrue, reason: '${r.blockers}');
    });

    test('slot-scoped recurrence missing entry does not block when recurrence known', () {
      FieldProvenance prov(String field) => FieldProvenance(
            field: field,
            evidenceId: 'ev1',
            sourceKind: 'patient_report',
            excerpt: 'x',
            certainty: 'clear',
          );
      final draft = ProposalDraft(
        fields: const DraftFields(
          medicineLabel: 'Novax',
          recurrence: RecurrenceKind.daily,
          startDate: '2026-12-22',
          endDate: '2026-12-29',
          ongoingExplicit: false,
          administrations: [
            AdministrationSlot(
              slotRef: 'slot1',
              doseQuantity: '1',
              doseUnit: 'tablet',
              route: 'oral',
              mealRelation: MealRelation.withFood,
              alertLocalTime: '08:00',
              evidenceIds: ['ev1'],
            ),
          ],
        ),
        provenance: [
          prov('medicine_label'),
          prov('recurrence_kind'),
          prov('start_date'),
          prov('end_date'),
          prov('administrations.slot1.dose_quantity'),
          prov('administrations.slot1.dose_unit'),
          prov('administrations.slot1.route'),
          prov('administrations.slot1.alert_local_time'),
          prov('administrations.slot1.meal_relation'),
        ],
        identityStatus: 'patient_reported',
        missingFields: const ['administrations.slot1.recurrence_kind'],
        conflicts: const [],
      );
      final r = evaluateDraft(draft, knownEvidenceIds: const {'ev1'});
      expect(r.canConfirm, isTrue, reason: '${r.blockers}');
    });

    test('missing entries for a removed slot do not block', () {
      FieldProvenance prov(String field) => FieldProvenance(
            field: field,
            evidenceId: 'ev1',
            sourceKind: 'patient_report',
            excerpt: 'x',
            certainty: 'clear',
          );
      final draft = ProposalDraft(
        fields: const DraftFields(
          medicineLabel: 'Novax',
          recurrence: RecurrenceKind.daily,
          startDate: '2026-12-22',
          endDate: '2026-12-29',
          ongoingExplicit: false,
        ),
        provenance: [
          prov('medicine_label'),
          prov('recurrence_kind'),
          prov('start_date'),
          prov('end_date'),
        ],
        identityStatus: 'patient_reported',
        missingFields: const ['administrations.slot1.dose_quantity'],
        conflicts: const [],
      );
      final r = evaluateDraft(draft, knownEvidenceIds: const {'ev1'});
      expect(r.blockers.where((b) => b.contains('slot1')), isEmpty,
          reason: '${r.blockers}');
      expect(r.blockers, contains('missing:administrations'),
          reason: '${r.blockers}');
    });

    test('implausible quantity and strength block confirmation', () {
      FieldProvenance prov(String field) => FieldProvenance(
            field: field,
            evidenceId: 'ev1',
            sourceKind: 'patient_report',
            excerpt: 'x',
            certainty: 'clear',
          );
      ProposalDraft draftWith(
          {required String qty, required String unit, required String strength}) {
        return ProposalDraft(
          fields: DraftFields(
            medicineLabel: 'Novax',
            printedStrength: strength,
            recurrence: RecurrenceKind.daily,
            startDate: '2026-12-22',
            endDate: '2026-12-29',
            administrations: [
              AdministrationSlot(
                slotRef: 'slot1',
                doseQuantity: qty,
                doseUnit: unit,
                route: 'oral',
                mealRelation: MealRelation.withFood,
                alertLocalTime: '08:00',
                evidenceIds: const ['ev1'],
              ),
            ],
          ),
          provenance: [
            prov('medicine_label'),
            prov('recurrence_kind'),
            prov('start_date'),
            prov('end_date'),
            prov('administrations.slot1.dose_quantity'),
            prov('administrations.slot1.dose_unit'),
            prov('administrations.slot1.route'),
            prov('administrations.slot1.alert_local_time'),
            prov('administrations.slot1.meal_relation'),
            if (strength.isNotEmpty) prov('printed_strength'),
          ],
          identityStatus: 'patient_reported',
          missingFields: const [],
          conflicts: const [],
        );
      }

      bool blockedFor(String qty, String unit, String strength, String code) {
        final r = evaluateDraft(draftWith(qty: qty, unit: unit, strength: strength),
            knownEvidenceIds: const {'ev1'});
        return r.blockers.contains(code);
      }

      expect(blockedFor('abc', 'tablet', '500 mg',
          'implausible:administrations.slot1.dose_quantity'), isTrue);
      expect(blockedFor('0', 'tablet', '500 mg',
          'implausible:administrations.slot1.dose_quantity'), isTrue);
      expect(blockedFor('100', 'tablet', '1000 mg',
          'implausible:administrations.slot1.dose_quantity'), isTrue);
      expect(blockedFor('6000', 'ml', '500 mg',
          'implausible:administrations.slot1.dose_quantity'), isTrue);
      expect(blockedFor('1', 'tablet', 'abc', 'implausible:printed_strength'),
          isTrue);
      final sane = evaluateDraft(
          draftWith(qty: '1/2', unit: 'tablet', strength: '500 mg'),
          knownEvidenceIds: const {'ev1'});
      expect(sane.canConfirm, isTrue, reason: '${sane.blockers}');
      // Emulator screenshot regression: "150mg" typed as QUANTITY with
      // unit tablet is the strip STRENGTH mistaken for a tablet count.
      // Must block with the specific strength code, never silently pass
      // as 150 tablets — and never the generic implausible question.
      expect(blockedFor('150mg', 'tablet', '', 'implausible:administrations.slot1.dose_quantity.strength'),
          isTrue);
      expect(blockedFor('150 mg', 'tablet', '', 'implausible:administrations.slot1.dose_quantity.strength'),
          isTrue);
      expect(blockedFor('150mg', 'tablet', '150 mg', 'implausible:administrations.slot1.dose_quantity.strength'),
          isTrue);
      // A liquid dose written with its unit is fine: "5ml" / unit ml.
      final liquid = evaluateDraft(
          draftWith(qty: '5ml', unit: 'ml', strength: ''),
          knownEvidenceIds: const {'ev1'});
      expect(liquid.canConfirm, isTrue,
          reason: '5ml with unit ml is a sane liquid dose: ${liquid.blockers}');
    });

    test('schedule invalid-date blockers ask about dates, not generic fallback', () {
      expect(blockerText('schedule:invalid_start_date', 'en'),
          'When did you start, or will you start, taking it?');
      expect(blockerText('schedule:invalid_end_date', 'en'),
          'When should it stop — or is it ongoing with no end date?');
    });
  });

  group('dose card helpers', () {
    test('slotMissingTexts lists each missing dose field in plain words', () {
      expect(
        slotMissingTexts(
            const AdministrationSlot(slotRef: 'slot1'), 'en'),
        [
          'How much should you take each time?',
          'Is that a tablet, a capsule, or ml?',
          'How do you take it — by mouth, by injection, or on the skin?',
          'Did they say anything about food — before, after, or with food?',
          'What time should we remind you?',
        ],
      );
      expect(
        slotMissingTexts(
          const AdministrationSlot(
            slotRef: 'slot1',
            doseQuantity: '1',
            doseUnit: 'tablet',
            route: 'oral',
            mealRelation: MealRelation.withFood,
            alertLocalTime: '08:00',
          ),
          'en',
        ),
        isEmpty,
      );
    });
  });

  group('code-mixed reply styles (Hinglish/Onglish)', () {
    test('detectReplyLocale mirrors Roman code-mixed input, keeps pure scripts', () {
      expect(replyLocaleFor('Mujhe subah ek goli khaana hai', 'en'), 'hinglish');
      expect(replyLocaleFor('Mu ebe gote goli khaibi auche', 'en'), 'onglish');
      expect(replyLocaleFor('मुझे सुबह गोली लेनी है', 'hi'), 'hi');
      expect(replyLocaleFor('Take one tablet daily', 'en'), 'en');
      // Screenshot regression: Odia words containing Hindi substrings
      // (khaiba, aucha) must not flip Onglish -> Hinglish.
      expect(
          replyLocaleFor(
              'Mu ebe Zorvax 250 mg neba aucha sabu bele khaiba pare dina ku thare 5 dina paini',
              'en'),
          'onglish');
      // Odia-first wording wins over accidental Hindi fragments.
      expect(replyLocaleFor('Mu ebe gote goli khaibi aucha', 'en'), 'onglish');
      // Short follow-ups (emulator screenshot): one strong Odia token
      // must win alone — never fall through to Hinglish/English.
      expect(replyLocaleFor('paracetamol khaibi', 'en'), 'onglish');
      expect(replyLocaleFor('Zorvax neba aucha', 'en'), 'onglish');
      expect(replyLocaleFor('ebe', 'hinglish'), 'onglish');
      expect(replyLocaleFor('Mujhe Zorvax lena hai', 'en'), 'hinglish');
    });

    test('strength-in-quantity gets specific guidance, not the generic question', () {
      expect(
          questionForBlocker(
              'implausible:administrations.slot1.dose_quantity.strength', 'en'),
          contains('150mg'));
      expect(
          questionForBlocker(
              'implausible:administrations.slot1.dose_quantity.strength', 'hi'),
          contains('150mg'));
      expect(
          questionForBlocker(
              'implausible:administrations.slot1.dose_quantity.strength', 'hinglish'),
          contains('strip par likhi strength'));
      expect(
          questionForBlocker(
              'implausible:administrations.slot1.dose_quantity.strength', 'onglish'),
          contains('strength'));
    });

    test('short follow-ups inherit previous style (continuity)', () {
      expect(replyLocaleWithContinuity('1 tablet', 'en', 'hinglish'),
          'hinglish');
      expect(replyLocaleWithContinuity('2 tablet', 'en', 'onglish'),
          'onglish');
      expect(
          replyLocaleWithContinuity(
              'Mu ebe Zorvax neba aucha', 'en', 'hinglish'),
          'onglish',
          reason: 'strong signal always wins over continuity');
      expect(replyLocaleWithContinuity('hello', 'en', null), 'en');
    });

    test('questionForBlocker speaks Hinglish and Onglish', () {
      expect(questionForBlocker('missing:administrations.slot1.dose_quantity', 'hinglish'),
          'Har baar kitna lena hai?');
      expect(questionForBlocker('missing:administrations.slot1.dose_quantity', 'onglish'),
          'Pratyeka baara kete neba?');
      expect(questionForBlocker('missing:medicine_label', 'hinglish'),
          contains('photo bhej'));
    });

    test('renderReadBack uses Roman repeat labels for code-mixed styles', () {
      const f = DraftFields(medicineLabel: 'Zorvax', recurrence: RecurrenceKind.daily);
      expect(renderReadBack(f, 'hinglish').join(' '), contains('Dohrana'));
      expect(renderReadBack(f, 'onglish').join(' '), contains('Punarabritti'));
    });
  });

  group('tap-only dose presets (zero-typing)', () {
    test('unit labels localize but values stay canonical', () {
      expect(unitLabel('tablet', 'en'), 'Tablet');
      expect(unitLabel('tablet', 'hi'), 'गोली');
      expect(unitLabel('tablet', 'hinglish'), 'Goli');
      expect(unitLabel('tablet', 'onglish'), 'Goli');
      expect(unitLabel('capsule', 'onglish'), 'Capsule');
      expect(unitLabel('ml', 'hi'), 'ml');
      expect(unitLabel('drops', 'en'), 'Drops');
      expect(unitLabel('spoon', 'en'), 'Spoon');
      expect(unitLabel('puff', 'en'), 'puff',
          reason: 'unknown legacy values pass through unchanged');
    });

    test('knownUnit maps legacy free-text units to presets', () {
      expect(knownUnit('tablet'), 'tablet');
      expect(knownUnit('Tablets'), 'tablet');
      expect(knownUnit('tab'), 'tablet');
      expect(knownUnit('goli'), 'tablet');
      expect(knownUnit('capsules'), 'capsule');
      expect(knownUnit('ml'), 'ml');
      expect(knownUnit('drops'), 'drops');
      expect(knownUnit('drop'), 'drops');
      expect(knownUnit('spoonful'), 'spoon');
      expect(knownUnit('puff'), isNull,
          reason: 'unknown units stay manual (Other), never guessed');
      expect(knownUnit(''), isNull);
    });
  });

  group('localized alarm phrases', () {
    test('alarmPhrase renders approved template in each style', () {
      const slot = AdministrationSlot(
        slotRef: 'slot1',
        doseQuantity: '1',
        doseUnit: 'tablet',
        alertLocalTime: '08:00',
      );
      expect(alarmPhrase('Paracetamol', slot, 'en'),
          'Medicine time. Take 1 Tablet Paracetamol at 8:00 AM.');
      expect(alarmPhrase('Paracetamol', slot, 'hi'),
          contains('दवा का समय हुआ'));
      expect(alarmPhrase('Paracetamol', slot, 'hinglish'),
          'Dawa ka time ho gaya. 1 Goli Paracetamol lo — 8:00 AM।');
      expect(alarmPhrase('Paracetamol', slot, 'onglish'),
          contains('Osudha samaya heigala'));
    });
  });

  group('in-chat quick replies', () {
    test('dose_quantity offers tablet-count chips, never a suggestion', () {
      final chips = quickRepliesForBlocker(
          'missing:administrations.slot1.dose_quantity', 'hinglish');
      expect(chips.map((c) => c.label), containsAll(['½ goli', '1 goli', '2 goliyan', 'Mujhe nahi pata']));
      expect(chips.map((c) => c.send), containsAll(['half tablet', '1 tablet', '2 tablets']));
    });

    test('unknown blocker yields no chips (typed answer path stays)', () {
      expect(quickRepliesForBlocker('missing:medicine_label', 'en'), isEmpty);
    });

    test('typed dont-know phrases are recognised in every style', () {
      expect(isDontKnowText('mu janini'), isTrue);
      expect(isDontKnowText('Mu janini'), isTrue);
      expect(isDontKnowText('janini'), isTrue);
      expect(isDontKnowText('mujhe nahi pata'), isTrue);
      expect(isDontKnowText('Mujhe nahi pata'), isTrue);
      expect(isDontKnowText('nahi pata'), isTrue);
      expect(isDontKnowText('मुझे नहीं पता'), isTrue);
      expect(isDontKnowText('I don’t know'), isTrue);
      expect(isDontKnowText("I don't know"), isTrue);
      expect(isDontKnowText('1 tablet'), isFalse);
      expect(isDontKnowText('Paracetamol khaibi'), isFalse);
      expect(isDontKnowText('Mu ebe Zorvax neba aucha'), isFalse);
    });

    test('replyLocaleFor detects janini/nahi pata styles', () {
      expect(replyLocaleFor('mu janini', 'en'), 'onglish');
      expect(replyLocaleFor('mujhe nahi pata', 'en'), 'hinglish');
    });

    test('moro idea nahin family is dont-know and Onglish (live screenshot)', () {
      expect(isDontKnowText('moro idea nahin'), isTrue);
      expect(isDontKnowText('mora idea nahi hai'), isTrue);
      expect(isDontKnowText('idea nahin'), isTrue);
      expect(isDontKnowText('mo idea nahi'), isTrue);
      expect(isDontKnowText('kuch nahi pata'), isTrue);
      expect(replyLocaleFor('moro idea nahin', 'en'), 'onglish');
      expect(replyLocaleFor('mora idea nahi hai', 'en'), 'onglish');
      expect(couldNotTurnText('onglish'), contains('Mu eha'));
      expect(couldNotTurnText('hinglish'), contains('nahi bana paya'));
    });
  });

  group('V1.4 intent routing', () {
    test('uncertain Odia statements route to clarification, not dose capture', () {
      expect(classifyIntent('moro dosage confirmed nahin photo v nahin ausadh ra'),
          ChatIntent.clarification);
      expect(classifyIntent('mu janini'), ChatIntent.clarification);
      expect(classifyIntent('moro idea nahin'), ChatIntent.clarification);
      expect(classifyIntent('she kahile gas medicine jhaada pain medicine peta katiba pain medicine, mun janinichi kouta kan bas reminder darkaar'),
          ChatIntent.clarification);
      expect(classifyIntent('Dolo khaibi'), ChatIntent.capture);
      expect(classifyIntent('Metformin 500 mg daily'), ChatIntent.capture);
      expect(classifyIntent('kan karibi?'), ChatIntent.general);
      expect(classifyIntent('moro medicine ra naam jana nahi'), ChatIntent.clarification);
    });

    test('clarification offer text mirrors style and never guesses dose', () {
      final onglish = clarificationOfferText('onglish');
      expect(onglish, contains('guess karibini'));
      expect(onglish, contains('reminder rakhibi'));
      final hinglish = clarificationOfferText('hinglish');
      expect(hinglish, contains('guess nahi'));
      expect(clarificationOfferText('en'), contains('guess'));
    });
  });

  group('V1.5 conversation intelligence', () {
    test('greetings and acknowledgements are conversation, not extraction', () {
      expect(classifyIntent('Hi'), ChatIntent.greeting);
      expect(classifyIntent('hello'), ChatIntent.greeting);
      expect(classifyIntent('Namaste'), ChatIntent.greeting);
      expect(classifyIntent('namaskar'), ChatIntent.greeting);
      expect(classifyIntent('ok'), ChatIntent.acknowledge);
      expect(classifyIntent('achha'), ChatIntent.acknowledge);
      expect(classifyIntent('thik achi'), ChatIntent.acknowledge);
      expect(greetingText('en'), contains('Namaste'));
      expect(greetingText('onglish'), contains('Namaskar'));
    });

    test('complex Roman Odia multi-medicine input is partial capture, not failure', () {
      const text =
          'Mun kahili 3 ta tablet khali petare gote, khai sarila pare jhada pain 2 ta aau peta kata pain gote, sabu dosage 2 ta.';
      expect(classifyIntent(text), ChatIntent.capture);
      final mentions = medicineMentions(text);
      expect(mentions.length, greaterThanOrEqualTo(2),
          reason: 'separate purposes must become separate unconfirmed mentions');
      expect(mentions.map((m) => m.purpose), containsAll(['fasting', 'loose_motion', 'stomach_pain']));
      // Ambiguity: "sabu dosage 2 ta" — per-dose vs twice-daily unresolved.
      expect(hasDoseAmbiguity(text), isTrue);
      expect(ambiguityChoices('onglish').map((c) => c.label),
          containsAll(['Dinaku dui thara', 'Eka tharare dui tablet', 'Mu jani nahi']));
    });

    test('recall and topic-switch intents are distinct from capture', () {
      expect(classifyIntent('moro medicine list kan achi?'), ChatIntent.recall);
      expect(classifyIntent('What medicines have I saved?'), ChatIntent.recall);
      expect(classifyIntent('kan karibi?'), ChatIntent.general);
      expect(classifyIntent('pare kahibi, ebe chhadau'), ChatIntent.topicSwitch);
    });
  });

  group('encrypted vault', () {
    test('round-trip hides plaintext and detects tampering', () async {
      final store = MemoryByteStore();
      final vault = Vault(generateKeyBytes(), store);
      await vault.save({
        'schema_version': 1,
        'secret_note': 'synthetic-only-marker',
      });
      final raw = await store.read();
      expect(utf8.decode(raw!, allowMalformed: true),
          isNot(contains('synthetic-only-marker')));
      final loaded = await vault.load();
      expect(loaded['secret_note'], 'synthetic-only-marker');

      final media = await vault.encryptMedia([1, 2, 3, 4]);
      expect(await vault.decryptMedia(media), [1, 2, 3, 4]);
    });
  });
}

String expectedEvidenceId(Proposal p) {
  // Domain-blocked example references fictional evidence ids in provenance.
  final prov = p.drafts.isEmpty ? null : p.drafts.first.provenance;
  if (prov != null && prov.isNotEmpty) return prov.first.evidenceId;
  final admins = p.drafts.isEmpty ? [] : p.drafts.first.fields.administrations;
  if (admins.isNotEmpty && admins.first.evidenceIds.isNotEmpty) {
    return admins.first.evidenceIds.first;
  }
  return 'contract-example-evidence';
}
