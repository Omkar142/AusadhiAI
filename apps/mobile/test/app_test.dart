import 'package:aushadhi_ai/app_controller.dart';
import 'package:aushadhi_ai/data/repository.dart';
import 'package:aushadhi_ai/data/vault.dart';
import 'package:aushadhi_ai/domain/mock_ai_provider.dart';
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
    await c.sendText(
        'Metformin 500 mg, 1 tablet by mouth with food at 08:00, '
        '1 tablet by mouth with food at 19:00, twice a day, daily, '
        'from 2026-12-16 for 5 days');
    expect(c.pendingDraft, isNotNull);
    expect(c.canConfirm, isTrue, reason: '${c.pendingBlockers}');
    final ok = await c.confirmAndSave();
    expect(ok, isTrue);
    expect(c.medications, isNotEmpty);
    expect(c.occurrences.length, 10); // 2 slots x 5 days
    expect(alarms.scheduled.length, greaterThan(0));
    expect(
        c.occurrences.every((o) => o['alarm_status'] == 'accepted_by_os'),
        isTrue);
    // Intake logging is idempotent by client action and undoable.
    final key = c.occurrences.first['occurrence_key'].toString();
    await c.logIntake(key, 'taken');
    expect(c.occurrences.firstWhere((o) => o['occurrence_key'] == key)['intake'],
        'taken');
    await c.logIntake(key, 'undo');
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
    expect(find.text('MOCK'), findsWidgets);
  });
}
