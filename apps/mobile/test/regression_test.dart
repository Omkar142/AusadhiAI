import 'package:aushadhi_ai/app_controller.dart';
import 'package:aushadhi_ai/core/l10n.dart';
import 'package:aushadhi_ai/data/repository.dart';
import 'package:aushadhi_ai/data/vault.dart';
import 'package:aushadhi_ai/domain/mock_ai_provider.dart';
import 'package:aushadhi_ai/domain/scheduler.dart';
import 'package:aushadhi_ai/main.dart';
import 'package:aushadhi_ai/platform/alarm_scheduler.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppController> _controller(FakeAlarmScheduler alarms) async {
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
  return c;
}

/// Instruction text anchored [daysFromToday] with [forDays] duration.
String _instruction(DateTime start, int forDays) {
  final s = fmtDate(start);
  return 'Metformin 500 mg, 1 tablet by mouth with food at 08:00, '
      '1 tablet by mouth with food at 19:00, twice a day, daily, '
      'from $s for $forDays days';
}

void main() {
  group('§8 rendering corrections', () {
    test('doseSummary is complete — never truncated "1 tablet · with"', () {
      final s = doseSummary('1', 'tablet', 'oral', 'with', 'en');
      expect(s, contains('with food'));
      expect(s, isNot(equals('1 tablet · with')));
      expect(s.toLowerCase(), contains('oral'));
      final hi = doseSummary('1', 'tablet', 'oral', 'with', 'hi');
      expect(hi, contains('भोजन के साथ'));
    });

    test('language labels are native names, never raw codes', () {
      expect(languageName('or'), contains('Odia'));
      expect(languageName('or'), isNot(equals('or')));
      expect(languageStatus('or'), contains('not yet available'));
      expect(languageName('mr'), contains('Marathi'));
    });

    test('patient alarm labels hide internal scheduler states', () {
      expect(alarmLabel('accepted_by_os'), 'Reminder set on this device');
      expect(alarmLabel('accepted_by_os'), isNot(contains('os')));
      expect(alarmLabel(null), isNot(contains('pending')));
    });
  });

  group('§8 logging guards', () {
    test('future dose cannot be logged early', () async {
      final c = await _controller(FakeAlarmScheduler());
      await c.completeOnboarding('Test', 'en');
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      await c.sendText(_instruction(tomorrow, 2));
      expect(c.canConfirm, isTrue, reason: '${c.pendingBlockers}');
      expect(await c.confirmAndSave(), isTrue);
      final futureOcc = c.occurrences.firstWhere(
          (o) => c.occurrenceInstant(o)!.isAfter(DateTime.now()));
      final key = futureOcc['occurrence_key'].toString();
      expect(c.isLoggableNow(futureOcc), isFalse);
      expect(await c.logIntake(key, 'taken'), isFalse);
      expect(
          c.occurrences
              .firstWhere((o) => o['occurrence_key'] == key)['intake'],
          isNull);
    });

    test('duplicate intake is rejected until undo', () async {
      final c = await _controller(FakeAlarmScheduler());
      await c.completeOnboarding('Test', 'en');
      final yesterday = DateTime.now().subtract(const Duration(days: 2));
      await c.sendText(_instruction(yesterday, 2));
      expect(await c.confirmAndSave(), isTrue);
      final past = c.pastOccurrencesFor(c.medications.first['id'].toString());
      expect(past, isNotEmpty);
      final key = past.first['occurrence_key'].toString();
      expect(await c.logIntake(key, 'taken'), isTrue);
      expect(await c.logIntake(key, 'taken'), isFalse); // duplicate blocked
      expect(await c.logIntake(key, 'undo'), isTrue);
      expect(await c.logIntake(key, 'not_taken'), isTrue);
    });

    test('history contains past only — future never presented as history', () async {
      final c = await _controller(FakeAlarmScheduler());
      await c.completeOnboarding('Test', 'en');
      final start = DateTime.now().subtract(const Duration(days: 1));
      await c.sendText(_instruction(start, 4)); // spans past + future
      expect(await c.confirmAndSave(), isTrue);
      final medId = c.medications.first['id'].toString();
      final past = c.pastOccurrencesFor(medId);
      expect(past, isNotEmpty);
      final deadline = DateTime.now().add(const Duration(minutes: 1));
      expect(
          past.every((o) => !c.occurrenceInstant(o)!.isAfter(deadline)),
          isTrue);
      expect(past.length, lessThan(c.occurrences.length));
    });

    test('correction draft starts from confirmed version, original stays saved',
        () async {
      final c = await _controller(FakeAlarmScheduler());
      await c.completeOnboarding('Test', 'en');
      await c.sendText(_instruction(DateTime.now(), 3));
      expect(await c.confirmAndSave(), isTrue);
      final medId = c.medications.first['id'].toString();
      expect(c.startCorrection(medId), isTrue);
      expect(c.pendingDraft!.fields.medicineLabel, 'Metformin');
      // Confirmed version still active until correction is confirmed.
      expect(c.versionFor(medId), isNotNull);
    });
  });

  testWidgets('onboarding shows native language names + demo badge',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final c = await _controller(FakeAlarmScheduler());
    await tester.pumpWidget(AushadhiApp(controller: c));
    await tester.pump();
    expect(find.text('Demo build'), findsWidgets);
    expect(find.textContaining('Odia'), findsWidgets);
    // Raw code "or" must not appear as a standalone language label.
    expect(find.text('or'), findsNothing);
    expect(find.byType(FilledButton), findsWidgets);
  });
}
