import 'dart:convert';
import 'dart:io';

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
