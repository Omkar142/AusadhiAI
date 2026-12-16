import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import '../domain/models.dart';
import 'chat_screen.dart';
import 'design.dart';

class MedicinesScreen extends StatelessWidget {
  const MedicinesScreen({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final drafts = c.pendingDraft == null ? [] : [c.pendingDraft!];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Medicines'),
        actions: const [Padding(padding: EdgeInsets.only(right: 12), child: MockBadge())],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          for (final d in drafts)
            Card(
              color: AppTokens.amber.withValues(alpha: 0.10),
              child: ListTile(
                leading: const Icon(Icons.drafts_outlined, color: AppTokens.amber),
                title: Text(d.fields.medicineLabel ?? 'Unnamed draft',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Draft — clarifying reminder only, not a medication reminder'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ChatScreen(controller: c))),
              ),
            ),
          const SectionTitle('Saved on this device'),
          if (c.medications.isEmpty && drafts.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Column(children: [
                Icon(Icons.medication_outlined, size: 48, color: AppTokens.emerald),
                SizedBox(height: 12),
                Text('Nothing saved yet.\nSend a photo, voice note, or message in Chat.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
              ]),
            ),
          for (final med in c.medications) _MedCard(med: med, controller: c),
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
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => _MedDetail(med: med, controller: c),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: AppTokens.emerald.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Center(
                child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                    style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppTokens.emerald)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                if (fields != null)
                  Text(renderReadBack(fields, c.locale).take(3).join('\n'),
                      style: const TextStyle(fontSize: 14)),
              ]),
            ),
            const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}

class _MedDetail extends StatelessWidget {
  const _MedDetail({required this.med, required this.controller});
  final Map<String, dynamic> med;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final history = c.versions
        .where((v) => v['medication_id'] == med['id'])
        .toList()
      ..sort((a, b) => ((b['revision'] as num?)?.toInt() ?? 0)
          .compareTo((a['revision'] as num?)?.toInt() ?? 0));
    final log = c.occurrences
        .where((o) => o['medication_id'] == med['id'])
        .toList()
      ..sort((a, b) => (b['local_date'] ?? '').toString().compareTo((a['local_date'] ?? '').toString()));
    final player = AudioPlayer();
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text((med['name'] ?? 'Medicine').toString(),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('How you reported it — tap a version to replay the original recording.'),
          const SizedBox(height: 16),
          for (final v in history.take(3)) ...[
            Text('Version ${v['revision']} • ${v['status']}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            ...renderReadBack(
                    DraftFields.fromJson(
                        Map<String, dynamic>.from(v['fields'] as Map)),
                    c.locale)
                .map((l) => Text(l)),
            const SizedBox(height: 8),
          ],
          const SectionTitle('Original voice notes'),
          for (final e in c.evidence.where((e) => e['kind'] == 'audio'))
            ListTile(
              leading: const Icon(Icons.play_circle_fill, color: AppTokens.emerald),
              title: const Text('Original recording'),
              subtitle: const Text('Patient-recorded audio — not verified medical advice'),
              onTap: () async {
                final bytes = await c.loadEvidenceBytes(e['id'].toString());
                if (bytes != null) {
                  await player.play(BytesSource(Uint8List.fromList(bytes)));
                } else if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Recording unavailable on this device.')));
                }
              },
            ),
          if (c.evidence.where((e) => e['kind'] == 'audio').isEmpty)
            const Text('No voice notes saved for this profile yet.'),
          const SectionTitle('Intake log (your reports)'),
          if (log.isEmpty) const Text('No reminder occurrences yet.'),
          for (final o in log.take(10))
            ListTile(
              dense: true,
              leading: Icon(
                o['intake'] == 'taken'
                    ? Icons.check_circle
                    : o['intake'] == 'not_taken'
                        ? Icons.cancel_outlined
                        : Icons.schedule,
                color: o['intake'] == 'taken' ? AppTokens.emerald : null,
              ),
              title: Text('${o['local_date']} ${o['alert_time']}'),
              subtitle: Text(o['intake']?.toString() ?? 'not logged yet'),
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () async {
              await c.archiveMedication(med['id'].toString());
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text(
                        'Archived. Future reminders cancelled; history kept.')));
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.archive_outlined),
            label: const Text('Archive medicine (cancel future reminders)'),
          ),
        ],
      ),
    );
  }
}
