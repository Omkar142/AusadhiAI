import 'package:aushadhi_ai/app_controller.dart';
import 'package:aushadhi_ai/core/l10n.dart';
import 'package:aushadhi_ai/data/repository.dart';
import 'package:aushadhi_ai/data/vault.dart';
import 'package:aushadhi_ai/domain/mock_ai_provider.dart';
import 'package:aushadhi_ai/domain/scheduler.dart';
import 'package:aushadhi_ai/main.dart';
import 'package:aushadhi_ai/platform/alarm_scheduler.dart';
import 'package:aushadhi_ai/platform/sherpa_tts.dart';
import 'dart:typed_data';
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
      expect(s.toLowerCase(), contains('by mouth'));
      final hi = doseSummary('1', 'tablet', 'oral', 'with', 'hi');
      expect(hi, contains('भोजन के साथ'));
    });

    test('language labels are native names, never raw codes', () {
      expect(languageName('or'), contains('Odia'));
      expect(languageName('or'), isNot(equals('or')));
      expect(languageStatus('or'), contains('Coming soon'));
      expect(formatTime12h('08:00'), '8:00 AM');
      expect(formatTime12h('19:00'), '7:00 PM');
      expect(formatTime12h('12:00'), '12:00 PM');
      expect(friendlyDate('2026-12-16'), '16 Dec 2026');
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

    test('unfinished draft survives controller restart (encrypted vault)',
      () async {
    final store = MemoryByteStore();
    final key = generateKeyBytes();
    final files = <String, List<int>>{};
    Future<AppController> make() async {
      final vault = Vault(key, store);
      final c = AppController(
        repo: VaultRepository(vault),
        vault: vault,
        ai: const MockAiProvider(),
        alarms: FakeAlarmScheduler(),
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

    final c1 = await make();
    await c1.completeOnboarding('Test', 'en');
    await c1.sendText('Metformin 500 mg, 1 tablet'); // incomplete draft
    expect(c1.pendingDraft, isNotNull);
    expect(c1.canConfirm, isFalse);
    final c2 = await make(); // simulated app restart
    expect(c2.pendingDraft, isNotNull);
    expect(c2.pendingDraft!.fields.medicineLabel, 'Metformin');
    expect(c2.canConfirm, isFalse);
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

  test('WAV encoder produces valid PCM16 header', () {
    final wav = encodeWavPcm16(Float32List.fromList([0.0, 0.5, -0.5]), 22050);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(wav.length, 44 + 6);
    // 0.5 -> 16384 (0x4000), little-endian bytes 00 40 at offset 46.
    expect(wav[46], 0x00);
    expect(wav[47], 0x40);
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
