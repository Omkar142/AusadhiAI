import 'dart:typed_data';

import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import '../domain/models.dart';
import 'chat_screen.dart';
import 'design.dart';
import 'review_screen.dart';

enum _Filter { all, active, needsReview, archived }

class MedicinesScreen extends StatefulWidget {
  const MedicinesScreen({super.key, required this.controller, this.onAddMedicine});
  final AppController controller;
  final VoidCallback? onAddMedicine;
  @override
  State<MedicinesScreen> createState() => _MedicinesScreenState();
}

class _MedicinesScreenState extends State<MedicinesScreen> {
  String _query = '';
  _Filter _filter = _Filter.all;

  AppController get c => widget.controller;

  /// Captured photo for the pending draft, shown without claiming the
  /// medicine was identified from it.
  Widget _draftLeading(AppController c) {
    final evId = c.pendingEvidenceId;
    final photoEv = c.evidence.lastWhere(
        (e) => e['kind'] == 'photo' && e['id'] == evId,
        orElse: () => {});
    if (photoEv.isEmpty) {
      return const Icon(Icons.drafts_outlined, color: AppTokens.amber);
    }
    return FutureBuilder<List<int>?>(
      future: c.loadEvidenceBytes(photoEv['id'].toString()),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null) {
          return const Icon(Icons.photo_outlined, color: AppTokens.amber);
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.memory(Uint8List.fromList(bytes),
              width: 48, height: 48, fit: BoxFit.cover),
        );
      },
    );
  }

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
        actions: const [],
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
                    _Filter.active => 'Taking',
                    _Filter.needsReview => 'Needs checking',
                    _Filter.archived => 'Finished',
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
                leading: _draftLeading(c),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: FilledButton.tonalIcon(
              onPressed: widget.onAddMedicine ??
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => ChatScreen(controller: c))),
              icon: const Icon(Icons.add),
              label: const Text('Add a medicine'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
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
                        label: Text('Finished', style: TextStyle(fontSize: 11))),
                ]),
                if (fields?.printedStrength != null)
                  Text(fields!.printedStrength!,
                      style: const TextStyle(color: AppTokens.inkSoft, fontSize: 13.5)),
                if (c.possibleDuplicateMedicines(name).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Possibly same as: ${c.possibleDuplicateMedicines(name).join(', ')} — please check',
                      style: const TextStyle(
                          color: AppTokens.amber,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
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

  Future<void> _addPhoto(BuildContext context) async {
    final shot = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (shot == null) return;
    final bytes = await File(shot.path).readAsBytes();
    await controller.attachPhotoEvidence(med['id'].toString(), bytes);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo saved with this medicine.')));
    }
  }

  Widget _thumb(AppController c, String? photoId, String name) {
    if (photoId == null) {
      return Builder(
        builder: (context) => InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _addPhoto(context),
          child: Stack(alignment: Alignment.bottomCenter, children: [
            MedFallbackArt(name: name, size: 68),
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(10)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.camera_alt_outlined, size: 11, color: AppTokens.emeraldDeep),
                SizedBox(width: 3),
                Text('Add photo',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTokens.emeraldDeep)),
              ]),
            ),
          ]),
        ),
      );
    }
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
      if (e['kind'] == 'photo' && e['medication_id'] == med['id']) {
        return e['id'].toString();
      }
    }
    for (final e in c.evidence.reversed) {
      if (e['kind'] == 'photo') return e['id'].toString();
    }
    return null;
  }

  String? _nextLabel(AppController c, String medId) {
    final now = DateTime.now();
    // Live-only: Finished/quarantined meds must never show a next
    // reminder (V1.3 P0 audit — display bug, now reconciled).
    final upcoming = c.upcomingForMedicine(medId);
    if (upcoming.isEmpty) return null;
    final o = upcoming.first;
    final at = c.occurrenceInstant(o)!;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final when = day == today
        ? 'Today ${formatTime12h(o['alert_time']?.toString())}'
        : day == today.add(const Duration(days: 1))
            ? 'Tomorrow ${formatTime12h(o['alert_time']?.toString())}'
            : '${friendlyDate(at.toIso8601String())} ${formatTime12h(o['alert_time']?.toString())}';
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
    // Quarantined (unsafe legacy) current version needs a loud banner:
    // alarms are off and the user must clarify before reactivation.
    final isQuarantined =
        history.isNotEmpty && history.first['status'] == 'quarantined';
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
                          ? 'Finished'
                          : 'Saved ${friendlyDate(history.first['created_at']?.toString())}',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.75), fontSize: 13),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
          if (isQuarantined)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Card(
                color: AppTokens.amber.withValues(alpha: 0.12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.warning_amber_rounded,
                            color: AppTokens.amber, size: 26),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Needs checking: this older save doesn’t pass today’s safety check (for example, the amount looks wrong), so its reminders are OFF. Please Edit it and confirm the correct amount before using it again. Nothing was deleted.',
                            style: const TextStyle(fontSize: 15, height: 1.45),
                          ),
                        ),
                      ]),
                ),
              ),
            ),
          const SectionTitle('Instructions as you reported them'),
          if (current != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _InfoRow(
                      icon: Icons.schedule_rounded,
                      label: 'When',
                      value: current.administrations
                          .map((a) => formatTime12h(a.alertLocalTime))
                          .where((s) => s.isNotEmpty)
                          .join(' and '),
                    ),
                    for (final a in current.administrations)
                      _InfoRow(
                        icon: Icons.medication_rounded,
                        label: 'How much',
                        value: doseSummary(
                            a.doseQuantity,
                            a.doseUnit,
                            a.route,
                            a.mealRelation == MealRelation.unknown
                                ? null
                                : mealToJson(a.mealRelation),
                            c.locale),
                      ),
                    _InfoRow(
                      icon: Icons.repeat_rounded,
                      label: 'How often',
                      value: recurrenceText(current, c.locale),
                    ),
                    _InfoRow(
                      icon: Icons.event_outlined,
                      label: 'How long',
                      value: current.ongoingExplicit == true
                          ? 'Ongoing — no end date reported'
                          : '${friendlyDate(current.startDate)} to ${friendlyDate(current.endDate)}',
                    ),
                  ],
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
                      // Edit in place: land directly on Review, where the
                      // correction draft is edited and confirmed.
                      Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => ReviewScreen(controller: c)));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text(
                              'Correction draft opened — review and confirm the change. The saved version stays active until you confirm.')));
                    }
                  },
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(c.locale == 'hi' ? 'बदलें' : 'Edit'),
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
                  label: const Text('Stop & hide'),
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
                color: AppTokens.mint, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 20, color: AppTokens.emeraldDeep),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTokens.inkSoft,
                      letterSpacing: 0.4)),
              Text(value,
                  style: const TextStyle(
                      fontSize: 16.5, fontWeight: FontWeight.w700, height: 1.3)),
            ]),
          ),
        ]),
      );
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
            children: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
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
                      : color.withValues(alpha: 0.16),
                  border: (occs.isEmpty && !isToday)
                      ? null // days outside the course: plain numbers, no dose circle
                      : Border.all(
                          color: isToday
                              ? AppTokens.emerald
                              : color.withValues(alpha: 0.6),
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
            _Legend(color: AppTokens.inkSoft, label: 'Medicine days (planned)'),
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
