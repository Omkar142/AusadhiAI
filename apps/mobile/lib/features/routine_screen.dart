import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import 'design.dart';

class RoutineScreen extends StatefulWidget {
  const RoutineScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<RoutineScreen> createState() => _RoutineScreenState();
}

class _RoutineScreenState extends State<RoutineScreen> {
  AppController get c => widget.controller;

  String _medName(Object? id) {
    final m = c.medications.firstWhere((x) => x['id'] == id,
        orElse: () => {'name': 'Medicine'});
    return (m['name'] ?? 'Medicine').toString();
  }

  String _groupOf(DateTime at) {
    if (at.hour < 12) return 'Morning';
    if (at.hour < 17) return 'Afternoon';
    return 'Evening';
  }

  Future<void> _openExactSettings() async {
    try {
      await const MethodChannel('com.aushadhi/alarms')
          .invokeMethod('openExactAlarmSettings');
    } catch (_) {
      await openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayOcc = c.todaysOccurrences;
    final past = todayOcc
        .where((o) => !(c.occurrenceInstant(o)?.isAfter(now) ?? false))
        .toList();
    final future = todayOcc
        .where((o) => c.occurrenceInstant(o)?.isAfter(now) ?? false)
        .toList();
    final takenCount = todayOcc.where((o) => o['intake'] == 'taken').length;
    final loggedCount = todayOcc.where((o) => o['intake'] != null).length;
    final next = future.isEmpty
        ? null
        : ([...future]..sort((a, b) => (c.occurrenceInstant(a)!)
            .compareTo(c.occurrenceInstant(b)!)))
            .first;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final o in [...past, ...future]) {
      if (next != null && o['occurrence_key'] == next['occurrence_key']) {
        continue; // shown first as "Up next"
      }
      final at = c.occurrenceInstant(o);
      if (at == null) continue;
      groups.putIfAbsent(_groupOf(at), () => []).add(o);
    }
    for (final list in groups.values) {
      list.sort((a, b) =>
          (c.occurrenceInstant(a)!).compareTo(c.occurrenceInstant(b)!));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(uiText('todayRoutine', c.locale)),
        actions: const [],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(DateFormat('EEEE, d MMMM').format(now),
                  style: const TextStyle(color: AppTokens.inkSoft, fontSize: 14.5)),
              const SizedBox(height: 2),
              Text(
                todayOcc.isEmpty
                    ? 'Nothing scheduled today'
                    : next == null
                        ? 'All of today’s doses are behind you'
                        : 'Next: ${_medName(next['medication_id'])} at ${formatTime12h(next['alert_time']?.toString())}',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.3),
              ),
            ]),
          ),
          _WeekStrip(now: now),
          if (todayOcc.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: HeroPanel(
                padding: const EdgeInsets.all(18),
                child: Row(children: [
                  SizedBox(
                    width: 64,
                    height: 64,
                    child: Stack(alignment: Alignment.center, children: [
                      CircularProgressIndicator(
                        value: todayOcc.isEmpty
                            ? 0
                            : takenCount / todayOcc.length,
                        strokeWidth: 7,
                        backgroundColor: Colors.white.withValues(alpha: 0.22),
                        valueColor: const AlwaysStoppedAnimation(Color(0xFFFFC46B)),
                      ),
                      Text('$takenCount/${todayOcc.length}',
                          style: const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
                    ]),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Today’s progress',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                      Text(
                        '$loggedCount of ${todayOcc.length} doses logged',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
                      ),
                      if (next != null)
                        Text('Coming up at ${formatTime12h(next['alert_time']?.toString())}',
                            style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.75), fontSize: 13)),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: todayOcc.isEmpty ? 0 : takenCount / todayOcc.length,
                          minHeight: 6,
                          backgroundColor: Colors.white.withValues(alpha: 0.22),
                          valueColor: const AlwaysStoppedAnimation(Color(0xFFFFC46B)),
                        ),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: (c.exactAlarmAllowed ? AppTokens.emerald : AppTokens.amber)
                  .withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(18),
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
                      ? 'Reminders will ring on time, even offline.'
                      : 'Reminders may ring late. Tap Allow so dose reminders ring on time.',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              if (!c.exactAlarmAllowed)
                FilledButton(
                  onPressed: _openExactSettings,
                  style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                  child: const Text('Allow'),
                ),
            ]),
          ),
          if (todayOcc.isEmpty)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Column(children: [
                Icon(Icons.event_available_outlined, size: 52, color: AppTokens.emerald),
                SizedBox(height: 12),
                Text('No reminders today.\nSaved instructions from Chat will appear here.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
              ]),
            ),
          if (next != null) ...[
            SectionHeader(uiText('upNext', c.locale)),
            _OccurrenceCard(
              occ: next,
              medName: _medName(next['medication_id']),
              controller: c,
              isPast: false,
            ),
          ],
          for (final g in ['Morning', 'Afternoon', 'Evening'])
            if (groups[g]?.isNotEmpty ?? false) ...[
              SectionHeader(g),
              for (final o in groups[g]!) _OccurrenceCard(
                occ: o,
                medName: _medName(o['medication_id']),
                controller: c,
                isPast: !(c.occurrenceInstant(o)?.isAfter(now) ?? false),
              ),
            ],
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Text(
              'Missed a dose? Follow only your printed instructions, or ask your pharmacist/prescriber. '
              'This app never suggests extra doses. Future doses can’t be logged early.',
              style: TextStyle(fontSize: 13, color: AppTokens.inkSoft, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.now});
  final DateTime now;
  @override
  Widget build(BuildContext context) {
    final monday = now.subtract(Duration(days: now.weekday - 1));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(7, (i) {
          final d = monday.add(Duration(days: i));
          final isToday = d.year == now.year && d.month == now.month && d.day == now.day;
          return Column(children: [
            Text(DateFormat('EEE').format(d),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isToday ? AppTokens.emeraldDeep : AppTokens.inkSoft)),
            const SizedBox(height: 5),
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isToday ? AppTokens.emerald : Colors.transparent,
                shape: BoxShape.circle,
                border: isToday
                    ? null
                    : Border.all(color: AppTokens.emerald.withValues(alpha: 0.25)),
              ),
              child: Center(
                child: Text('${d.day}',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: isToday ? Colors.white : AppTokens.ink)),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

class _OccurrenceCard extends StatelessWidget {
  const _OccurrenceCard({
    required this.occ,
    required this.medName,
    required this.controller,
    required this.isPast,
  });
  final Map<String, dynamic> occ;
  final String medName;
  final AppController controller;
  final bool isPast;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final key = occ['occurrence_key'].toString();
    final loggable = c.isLoggableNow(occ);
    final logged = occ['intake']?.toString();
    final summary = doseSummary(
      occ['dose_quantity']?.toString(),
      occ['dose_unit']?.toString(),
      occ['route']?.toString(),
      occ['meal_relation']?.toString(),
      c.locale,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: AppTokens.mint, borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.medication_rounded, color: AppTokens.emeraldDeep),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(medName,
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5)),
                Text(summary, style: const TextStyle(color: AppTokens.inkSoft, fontSize: 14)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(formatTime12h(occ['alert_time']?.toString()),
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              Text(
                  logged != null
                      ? (logged == 'taken' ? 'Taken' : 'Not taken')
                      : isPast
                          ? (loggable
                              ? 'Due now'
                              : 'Was due ${formatTime12h(occ['alert_time']?.toString())}')
                          : 'Upcoming',
                  style: TextStyle(
                      fontSize: 12,
                      color: isPast
                          ? (loggable ? AppTokens.amber : AppTokens.inkSoft)
                          : AppTokens.emerald,
                      fontWeight: FontWeight.w700)),
            ]),
          ]),
          const SizedBox(height: 10),
          if (logged == null)
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: loggable ? () => c.logIntake(key, 'taken') : null,
                icon: const Icon(Icons.check),
                label: Text(isPast ? 'Taken now' : 'Taken'),
              ),
              OutlinedButton.icon(
                onPressed: loggable ? () => c.logIntake(key, 'not_taken') : null,
                icon: const Icon(Icons.close),
                label: const Text('Not taken'),
              ),
              OutlinedButton.icon(
                onPressed: loggable ? () => c.logIntake(key, 'snooze') : null,
                icon: const Icon(Icons.snooze_outlined),
                label: const Text('Snooze 15m'),
              ),
            ])
          else
            Row(children: [
              Icon(logged == 'taken' ? Icons.check_circle : Icons.cancel_outlined,
                  color: logged == 'taken' ? AppTokens.emerald : AppTokens.danger),
              const SizedBox(width: 8),
              Text(logged == 'taken' ? 'Logged as taken — well done' : 'Logged as not taken'),
              const Spacer(),
              TextButton(
                onPressed: () => c.logIntake(key, 'undo'),
                child: const Text('Undo'),
              ),
            ]),
          if (logged == null && !loggable)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('You can log this from 15 minutes before its time.',
                  style: TextStyle(fontSize: 12.5, color: AppTokens.inkSoft)),
            ),
          if (occ['alarm_status'] == 'dst_gap_needs_review')
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Clock-change day: please review this time in Medicines.',
                  style: TextStyle(fontSize: 12.5, color: AppTokens.amber)),
            ),
        ]),
      ),
    );
  }
}
