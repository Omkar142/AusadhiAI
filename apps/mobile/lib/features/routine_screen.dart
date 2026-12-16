import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app_controller.dart';
import 'design.dart';

class RoutineScreen extends StatelessWidget {
  const RoutineScreen({super.key, required this.controller});
  final AppController controller;

  String _medName(AppController c, Object? id) {
    final m = c.medications.firstWhere((x) => x['id'] == id,
        orElse: () => {'name': 'Medicine'});
    return (m['name'] ?? 'Medicine').toString();
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final today = c.todaysOccurrences;
    final upcoming = c.occurrences
        .where((o) =>
            o['intake'] == null &&
            (o['alarm_status'] == 'accepted_by_os' ||
                o['alarm_status'] == 'pending_os'))
        .toList()
      ..sort((a, b) =>
          '${a['local_date']}${a['alert_time']}'.compareTo('${b['local_date']}${b['alert_time']}'));
    final dstIssues = c.occurrences
        .where((o) => o['alarm_status'] == 'dst_gap_needs_review')
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Routine'),
        actions: [
          IconButton(
            tooltip: 'Refresh alarm status',
            onPressed: c.reconcile,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const Padding(padding: EdgeInsets.only(right: 12), child: MockBadge()),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: (c.exactAlarmAllowed ? AppTokens.emerald : AppTokens.amber)
                  .withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: (c.exactAlarmAllowed ? AppTokens.emerald : AppTokens.amber)
                      .withValues(alpha: 0.45)),
            ),
            child: Row(children: [
              Icon(c.exactAlarmAllowed ? Icons.alarm_on_outlined : Icons.alarm_off_outlined,
                  color: c.exactAlarmAllowed ? AppTokens.emerald : AppTokens.amber),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  c.exactAlarmAllowed
                      ? 'Exact alarms allowed — reminders are set on this device, even offline.'
                      : 'Exact alarm permission is off — reminders may be delayed by the system. You can allow it in Settings.',
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              if (!c.exactAlarmAllowed)
                TextButton(
                  onPressed: () => openAppSettings(),
                  child: const Text('Open'),
                ),
            ]),
          ),
          if (dstIssues.isNotEmpty)
            Card(
              color: AppTokens.amber.withValues(alpha: 0.12),
              child: const Padding(
                padding: EdgeInsets.all(14),
                child: Text(
                    'Some alert times fall in a daylight-saving gap and need your review in Medicines. They were not silently shifted.'),
              ),
            ),
          const SectionTitle('Today'),
          if (today.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No reminders today. Saved instructions will appear here.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
            ),
          for (final o in today)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.alarm_rounded, color: AppTokens.emerald),
                    const SizedBox(width: 8),
                    Text(_medName(c, o['medication_id']),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                    const Spacer(),
                    Text(o['alert_time']?.toString() ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 4),
                  Text('${o['dose_quantity'] ?? ''} ${o['dose_unit'] ?? ''} • ${o['meal_relation'] ?? ''}'),
                  const SizedBox(height: 10),
                  if (o['intake'] == null)
                    Wrap(spacing: 8, children: [
                      FilledButton.icon(
                        onPressed: () => c.logIntake(o['occurrence_key'].toString(), 'taken'),
                        icon: const Icon(Icons.check),
                        label: const Text('Taken'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => c.logIntake(o['occurrence_key'].toString(), 'not_taken'),
                        icon: const Icon(Icons.close),
                        label: const Text('Not taken'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => c.logIntake(o['occurrence_key'].toString(), 'snooze'),
                        icon: const Icon(Icons.snooze_outlined),
                        label: const Text('Snooze 15m'),
                      ),
                    ])
                  else
                    Row(children: [
                      Icon(
                        o['intake'] == 'taken' ? Icons.check_circle : Icons.cancel_outlined,
                        color: o['intake'] == 'taken' ? AppTokens.emerald : AppTokens.danger,
                      ),
                      const SizedBox(width: 8),
                      Text(o['intake'] == 'taken'
                          ? 'Logged as taken (your report)'
                          : 'Logged as not taken (your report)'),
                      const Spacer(),
                      TextButton(
                        onPressed: () => c.logIntake(o['occurrence_key'].toString(), 'undo'),
                        child: const Text('Undo'),
                      ),
                    ]),
                ]),
              ),
            ),
          const SectionTitle('Coming up'),
          if (upcoming.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Text('Nothing upcoming.'),
            ),
          for (final o in upcoming.take(8))
            ListTile(
              leading: const Icon(Icons.event_outlined, color: AppTokens.emerald),
              title: Text('${_medName(c, o['medication_id'])} • ${o['alert_time']}'),
              subtitle: Text('${o['local_date']} • alarm: ${o['alarm_status']}'),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(
              'Missed a dose? Follow only your printed instructions or ask your pharmacist/prescriber. '
              'This app never suggests extra doses. Force-stop, power-off, or Do Not Disturb can delay alerts.',
              style: TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
