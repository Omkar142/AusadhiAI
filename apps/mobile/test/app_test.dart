import 'package:aushadhi_ai/app_controller.dart';
import 'package:aushadhi_ai/data/repository.dart';
import 'package:aushadhi_ai/data/vault.dart';
import 'package:aushadhi_ai/domain/mock_ai_provider.dart';
import 'package:aushadhi_ai/domain/scheduler.dart';
import 'package:aushadhi_ai/main.dart';
import 'package:aushadhi_ai/platform/alarm_scheduler.dart';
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

void main() {
  test('full local flow: onboarding -> sample -> confirm -> alarms scheduled',
      () async {
    final alarms = FakeAlarmScheduler();
    final c = await _controller(alarms);
    await c.completeOnboarding('Test User', 'en');
    final start = DateTime.now().subtract(const Duration(days: 2));
    await c.sendText(
        'Metformin 500 mg, 1 tablet by mouth with food at 08:00, '
        '1 tablet by mouth with food at 19:00, twice a day, daily, '
        'from ${fmtDate(start)} for 5 days');
    expect(c.pendingDraft, isNotNull);
    expect(c.canConfirm, isTrue, reason: '${c.pendingBlockers}');
    final ok = await c.confirmAndSave();
    expect(ok, isTrue);
    expect(c.medications, isNotEmpty);
    expect(c.occurrences.length, 10); // 2 slots x 5 days
    expect(alarms.scheduled.length, greaterThan(0));
    // Every future occurrence got an OS alarm; past ones got none (§8: 10 vs 9).
    final futureOcc = c.occurrences
        .where((o) => c.occurrenceInstant(o)!.isAfter(DateTime.now()))
        .toList();
    expect(futureOcc.every((o) => o['alarm_status'] == 'accepted_by_os'), isTrue,
        reason: '${c.occurrences.map((o) => o['alarm_status']).toList()}');
    expect(alarms.scheduled.length, futureOcc.length);
    // Intake logging works on a past occurrence and is undoable.
    final medId = c.medications.first['id'].toString();
    final past = c.pastOccurrencesFor(medId);
    expect(past, isNotEmpty);
    final key = past.first['occurrence_key'].toString();
    expect(await c.logIntake(key, 'taken'), isTrue);
    expect(c.occurrences.firstWhere((o) => o['occurrence_key'] == key)['intake'],
        'taken');
    expect(await c.logIntake(key, 'undo'), isTrue);
    expect(c.occurrences.firstWhere((o) => o['occurrence_key'] == key)['intake'],
        isNull);
  });

  test('incomplete instruction stays a draft and cannot confirm', () async {
    final c = await _controller(FakeAlarmScheduler());
    await c.completeOnboarding('Test User', 'en');
    await c.sendText('maybe a tablet sometime');
    expect(c.canConfirm, isFalse);
    expect(await c.confirmAndSave(), isFalse);
    expect(c.medications, isEmpty);
  });

  testWidgets('onboarding renders brand and mock badge', (tester) async {
    final c = await _controller(FakeAlarmScheduler());
    await tester.pumpWidget(AushadhiApp(controller: c));
    await tester.pump();
    expect(find.text('Aushadhi AI'), findsWidgets);
    expect(find.text('Demo build'), findsWidgets);
  });
}
