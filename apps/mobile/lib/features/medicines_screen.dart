import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import '../domain/models.dart';
import 'chat_screen.dart';
import 'design.dart';

enum _Filter { all, active, needsReview, archived }

class MedicinesScreen extends StatefulWidget {
  const MedicinesScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<MedicinesScreen> createState() => _MedicinesScreenState();
}

class _MedicinesScreenState extends State<MedicinesScreen> {
  String _query = '';
  _Filter _filter = _Filter.all;

  AppController get c => widget.controller;

  @override
  Widget build(BuildContext context) {
    final meds = c.medications.where((m) {
      final name = (m['name'] ?? '').toString();
      if (_query.isNotEmpty &&
          !name.toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      final archived = c.versions.any((v) =>
          v['medication_id'] == m['id'] && v['status'] == 'archived') &&
          c.versionFor(m['id'].toString()) == null;
      return switch (_filter) {
        _Filter.all => true,
        _Filter.active => !archived,
        _Filter.needsReview => false,
        _Filter.archived => archived,
      };
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Medicine library'),
        actions: const [Padding(padding: EdgeInsets.only(right: 12), child: MockBadge())],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                hintText: 'Search medicines…',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: Wrap(spacing: 8, children: [
              for (final f in _Filter.values)
                FilterChip(
                  label: Text(switch (f) {
                    _Filter.all => 'All',
                    _Filter.active => 'Active',
                    _Filter.needsReview => 'Needs review',
                    _Filter.archived => 'Archived',
                  }),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
            ]),
          ),
          if (c.pendingDraft != null && _filter != _Filter.archived)
            Card(
              color: AppTokens.amber.withValues(alpha: 0.10),
              child: ListTile(
                leading: const Icon(Icons.drafts_outlined, color: AppTokens.amber),
                title: Text(c.pendingDraft!.fields.medicineLabel ?? 'Unnamed draft',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text(
                    'Still being clarified — no medicine reminder is set for this yet.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => ChatScreen(controller: c))),
              ),
            ),
          const SectionTitle('Saved on this device'),
          if (meds.isEmpty)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Column(children: [
                MedFallbackArt(name: 'A', size: 76),
                SizedBox(height: 14),
                Text('No medicines here yet',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                SizedBox(height: 6),
                Text('Add one from Chat — a photo, a voice note, or a message.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTokens.inkSoft)),
              ]),
            ),
          for (final med in meds) _MedCard(med: med, controller: c),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Text(
              'Photos shown are your own saved photos. The patterned tile appears only when no photo was saved — it never imitates real packaging.',
              style: TextStyle(fontSize: 12.5, color: AppTokens.inkSoft),
            ),
          ),
        ],
      ),
    );
  }
}

class _MedCard extends StatelessWidget {
  const _MedCard({required this.med, required this.controller});
  final Map<String, dynamic> med;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final v = c.versionFor(med['id'].toString());
    final fields = v == null
        ? null
        : DraftFields.fromJson(Map<String, dynamic>.from(v['fields'] as Map));
    final name = (med['name'] ?? 'Medicine').toString();
    final next = _nextLabel(c, med['id'].toString());
    final photoId = _latestPhotoFor(c);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => MedicineDetailScreen(med: med, controller: c))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            _thumb(c, photoId, name),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Text(name,
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                        overflow: TextOverflow.ellipsis),
                  ),
                  if (v == null)
                    const Chip(
                        label: Text('Archived', style: TextStyle(fontSize: 11))),
                ]),
                if (fields?.printedStrength != null)
                  Text(fields!.printedStrength!,
                      style: const TextStyle(color: AppTokens.inkSoft, fontSize: 13.5)),
                if (fields != null)
                  Text(renderReadBack(fields, c.locale).skip(1).take(2).join('\n'),
                      style: const TextStyle(fontSize: 14, height: 1.35)),
                if (next != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    const Icon(Icons.alarm_rounded, size: 16, color: AppTokens.emerald),
                    const SizedBox(width: 5),
                    Text(next,
                        style: const TextStyle(
                            color: AppTokens.emeraldDeep,
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5)),
                  ]),
                ],
              ]),
            ),
            const Icon(Icons.chevron_right, color: AppTokens.inkSoft),
          ]),
        ),
      ),
    );
  }

  Widget _thumb(AppController c, String? photoId, String name) {
    if (photoId == null) return MedFallbackArt(name: name, size: 68);
    return FutureBuilder<List<int>?>(
      future: c.loadEvidenceBytes(photoId),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) return MedFallbackArt(name: name, size: 68);
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.memory(Uint8List.fromList(bytes),
              width: 68, height: 68, fit: BoxFit.cover),
        );
      },
    );
  }

  String? _latestPhotoFor(AppController c) {
    for (final e in c.evidence.reversed) {
      if (e['kind'] == 'photo') return e['id'].toString();
    }
    return null;
  }

  String? _nextLabel(AppController c, String medId) {
    final now = DateTime.now();
    final upcoming = c.occurrences.where((o) {
      if (o['medication_id'] != medId) return false;
      final at = c.occurrenceInstant(o);
      return at != null && at.isAfter(now);
    }).toList()
      ..sort((a, b) => (c.occurrenceInstant(a) ?? now)
          .compareTo(c.occurrenceInstant(b) ?? now));
    if (upcoming.isEmpty) return null;
    final o = upcoming.first;
    final at = c.occurrenceInstant(o)!;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final when = day == today
        ? 'Today ${o['alert_time']}'
        : day == today.add(const Duration(days: 1))
            ? 'Tomorrow ${o['alert_time']}'
            : '${DateFormat('EEE d MMM').format(at)} ${o['alert_time']}';
    return 'Next reminder: $when';
  }
}

class MedicineDetailScreen extends StatelessWidget {
  const MedicineDetailScreen({super.key, required this.med, required this.controller});
  final Map<String, dynamic> med;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final medId = med['id'].toString();
    final name = (med['name'] ?? 'Medicine').toString();
    final history = c.versions
        .where((v) => v['medication_id'] == medId)
        .toList()
      ..sort((a, b) => ((b['revision'] as num?)?.toInt() ?? 0)
          .compareTo((a['revision'] as num?)?.toInt() ?? 0));
    final current = history.isEmpty
        ? null
        : DraftFields.fromJson(
            Map<String, dynamic>.from(history.first['fields'] as Map));
    final past = c.pastOccurrencesFor(medId);
    final upcoming = c.occurrences
        .where((o) =>
            o['medication_id'] == medId &&
            (c.occurrenceInstant(o)?.isAfter(DateTime.now()) ?? false))
        .toList()
      ..sort((a, b) => (c.occurrenceInstant(a) ?? DateTime(2000))
          .compareTo(c.occurrenceInstant(b) ?? DateTime(2000)));
    final photos =
        c.evidence.where((e) => e['kind'] == 'photo').toList().reversed;
    final audios = c.evidence.where((e) => e['kind'] == 'audio').toList();
    final player = AudioPlayer();

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: HeroPanel(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                _headerThumb(c, photos.isEmpty ? null : photos.first['id'].toString(), name),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
                    if (current?.printedStrength != null)
                      Text('Printed strength: ${current!.printedStrength}',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85), fontSize: 14)),
                    Text(
                      history.isEmpty
                          ? 'Archived'
                          : 'Version ${history.first['revision']} • ${history.first['status']}',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.75), fontSize: 13),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
          const SectionTitle('Instructions as you reported them'),
          if (current != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: renderReadBack(current, c.locale)
                      .map((l) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2.5),
                            child: Text(l, style: const TextStyle(fontSize: 16, height: 1.35)),
                          ))
                      .toList(),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final ok = c.startCorrection(medId);
                    if (!context.mounted) return;
                    if (ok) {
                      Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => ChatScreen(controller: c)));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text(
                              'Correction draft opened — review it in Chat. The saved version stays active until you confirm the change.')));
                    }
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Correct instructions'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await c.archiveMedication(medId);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('Archived — future reminders cancelled, history kept.')));
                      Navigator.of(context).pop();
                    }
                  },
                  icon: const Icon(Icons.archive_outlined),
                  label: const Text('Archive'),
                ),
              ),
            ]),
          ),
          if (photos.isNotEmpty) ...[
            const SectionTitle('Your photos'),
            SizedBox(
              height: 120,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final p in photos)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: FutureBuilder<List<int>?>(
                          future: c.loadEvidenceBytes(p['id'].toString()),
                          builder: (context, snap) => snap.data == null
                              ? Container(
                                  width: 120,
                                  height: 120,
                                  color: AppTokens.mint,
                                  child: const Icon(Icons.photo_outlined),
                                )
                              : Image.memory(Uint8List.fromList(snap.data!),
                                  width: 150, height: 120, fit: BoxFit.cover),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (audios.isNotEmpty) ...[
            const SectionTitle('Your voice notes'),
            for (final e in audios)
              Card(
                child: ListTile(
                  leading:
                      const Icon(Icons.play_circle_fill, color: AppTokens.emerald, size: 34),
                  title: const Text('Original recording'),
                  subtitle: const Text(
                      'Your own recording — played back exactly as sent, not advice.'),
                  onTap: () async {
                    final bytes = await c.loadEvidenceBytes(e['id'].toString());
                    if (bytes != null) {
                      await player.play(BytesSource(Uint8List.fromList(bytes)));
                    }
                  },
                ),
              ),
          ],
          const SectionTitle('Intake calendar'),
          _IntakeCalendar(controller: c, medicationId: medId),
          const SectionTitle('Past doses (your reports)'),
          if (past.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text('No past doses logged yet. Upcoming reminders are listed below.'),
            ),
          for (final o in past.take(12))
            ListTile(
              leading: Icon(
                o['intake'] == 'taken'
                    ? Icons.check_circle
                    : o['intake'] == 'not_taken'
                        ? Icons.cancel_outlined
                        : Icons.schedule,
                color: o['intake'] == 'taken'
                    ? AppTokens.emerald
                    : o['intake'] == 'not_taken'
                        ? AppTokens.danger
                        : AppTokens.amber,
              ),
              title: Text(
                  '${DateFormat('EEE d MMM').format(c.occurrenceInstant(o)!)} • ${o['alert_time']}'),
              subtitle: Text(o['intake'] == 'taken'
                  ? 'Taken (you reported)'
                  : o['intake'] == 'not_taken'
                      ? 'Not taken (you reported)'
                      : 'Not logged'),
            ),
          const SectionTitle('Upcoming reminders'),
          if (upcoming.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text('None scheduled.'),
            ),
          for (final o in upcoming.take(6))
            ListTile(
              leading: const Icon(Icons.event_outlined, color: AppTokens.emerald),
              title: Text(
                  '${DateFormat('EEE d MMM').format(c.occurrenceInstant(o)!)} • ${o['alert_time']}'),
              subtitle: Text(alarmLabel(o['alarm_status']?.toString())),
            ),
          const SectionTitle('Version history'),
          for (final v in history)
            ListTile(
              leading: CircleAvatar(
                  backgroundColor: AppTokens.mint,
                  child: Text('${v['revision']}',
                      style: const TextStyle(
                          color: AppTokens.emeraldDeep, fontWeight: FontWeight.w800))),
              title: Text('Version ${v['revision']} — ${v['status']}'),
              subtitle: Text(renderReadBack(
                      DraftFields.fromJson(
                          Map<String, dynamic>.from(v['fields'] as Map)),
                      c.locale)
                  .take(2)
                  .join('\n')),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Text(
              'These instructions record what you reported hearing. They are not verified by a doctor or pharmacist in this app.',
              style: TextStyle(fontSize: 13, color: AppTokens.inkSoft),
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerThumb(AppController c, String? photoId, String name) {
    if (photoId == null) {
      return Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(20)),
        child: const Icon(Icons.medication_rounded, color: Colors.white, size: 36),
      );
    }
    return FutureBuilder<List<int>?>(
      future: c.loadEvidenceBytes(photoId),
      builder: (context, snap) => ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: snap.data == null
            ? Container(
                width: 72,
                height: 72,
                color: Colors.white.withValues(alpha: 0.16),
                child: const Icon(Icons.medication_rounded, color: Colors.white),
              )
            : Image.memory(Uint8List.fromList(snap.data!),
                width: 72, height: 72, fit: BoxFit.cover),
      ),
    );
  }
}

class _IntakeCalendar extends StatelessWidget {
  const _IntakeCalendar({required this.controller, required this.medicationId});
  final AppController controller;
  final String medicationId;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final first = DateTime(now.year, now.month, 1);
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final byDay = <int, List<Map<String, dynamic>>>{};
    for (final o in controller.occurrences) {
      if (o['medication_id'] != medicationId) continue;
      final at = controller.occurrenceInstant(o);
      if (at == null || at.year != now.year || at.month != now.month) continue;
      byDay.putIfAbsent(at.day, () => []).add(o);
    }
    final leading = (first.weekday - 1); // Mon-first
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Text(DateFormat('MMMM yyyy').format(first),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: ['M', 'T', 'W', 'T', 'F', 'S', 'S']
                .map((d) => Text(d,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, color: AppTokens.inkSoft)))
                .toList(),
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7, mainAxisSpacing: 6, crossAxisSpacing: 6),
            itemCount: leading + daysInMonth,
            itemBuilder: (context, i) {
              if (i < leading) return const SizedBox();
              final day = i - leading + 1;
              final occs = byDay[day] ?? [];
              final taken = occs.any((o) => o['intake'] == 'taken');
              final missed = occs.any((o) => o['intake'] == 'not_taken');
              final planned = occs.isNotEmpty &&
                  occs.every((o) => o['intake'] == null);
              final isToday = day == now.day;
              final color = taken
                  ? AppTokens.emerald
                  : missed
                      ? AppTokens.danger
                      : planned
                          ? AppTokens.inkSoft.withValues(alpha: 0.45)
                          : Colors.transparent;
              return Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: occs.isEmpty
                      ? Colors.transparent
                      : color.withValues(alpha: occs.isEmpty ? 0 : 0.16),
                  border: Border.all(
                      color: isToday ? AppTokens.emerald : color.withValues(alpha: 0.6),
                      width: isToday ? 2 : 1),
                ),
                child: Center(
                  child: Text('$day',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: occs.isEmpty
                              ? AppTokens.inkSoft.withValues(alpha: 0.55)
                              : AppTokens.ink)),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          const Wrap(spacing: 14, children: [
            _Legend(color: AppTokens.emerald, label: 'Taken'),
            _Legend(color: AppTokens.danger, label: 'Not taken'),
            _Legend(color: AppTokens.inkSoft, label: 'Planned'),
          ]),
        ],),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.35), shape: BoxShape.circle,
                border: Border.all(color: color))),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 12.5)),
      ]);
}
