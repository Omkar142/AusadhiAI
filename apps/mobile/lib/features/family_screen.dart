import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import 'design.dart';
import 'settings_screen.dart';

class FamilyScreen extends StatelessWidget {
  const FamilyScreen({super.key, required this.controller});
  final AppController controller;

  String? _nextFor(AppController c, String profileId) {
    // Occurrences in state are already profile-scoped to the active profile;
    // other profiles show their stored counts from the same views only when
    // active — label honestly rather than reading across isolation.
    if (profileId != c.activeProfileId) return null;
    final now = DateTime.now();
    final upcoming = c.occurrences
        .where((o) => c.occurrenceInstant(o)?.isAfter(now) ?? false)
        .toList()
      ..sort((a, b) => (c.occurrenceInstant(a) ?? now)
          .compareTo(c.occurrenceInstant(b) ?? now));
    if (upcoming.isEmpty) return null;
    final at = c.occurrenceInstant(upcoming.first)!;
    return '${DateFormat('EEE d MMM').format(at)} • ${upcoming.first['alert_time']}';
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Family'),
        actions: [
          const Padding(padding: EdgeInsets.only(right: 4), child: MockBadge()),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => SettingsScreen(controller: c))),
            icon: const Icon(Icons.settings_outlined, size: 26),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Text(
              'Each profile keeps its own medicines, photos, and reminders — completely separate on this phone. Nothing syncs anywhere.',
              style: TextStyle(fontSize: 15, height: 1.45, color: AppTokens.inkSoft),
            ),
          ),
          const SectionTitle('Profiles on this device'),
          RadioGroup<String?>(
            groupValue: c.activeProfileId,
            onChanged: (v) {
              if (v != null) c.switchProfile(v);
            },
            child: Column(children: [
              for (final p in c.profiles)
                Card(
                  child: RadioListTile<String?>(
                    value: p['id'].toString(),
                    title: Row(children: [
                      CircleAvatar(
                        backgroundColor: AppTokens.mint,
                        child: Text(
                            ((p['name'] ?? 'P').toString().isEmpty
                                ? 'P'
                                : (p['name'] ?? 'P').toString()[0].toUpperCase()),
                            style: const TextStyle(
                                color: AppTokens.emeraldDeep, fontWeight: FontWeight.w900)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text((p['name'] ?? 'Profile').toString(),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 16.5)),
                            Text(
                              p['id'] == c.activeProfileId
                                  ? '${c.medications.where((m) => m['profile_id'] == p['id']).length} medicines • ${_nextFor(c, p['id'].toString()) ?? 'no upcoming reminder'}'
                                  : 'Switch to view this profile’s routine',
                              style: const TextStyle(
                                  color: AppTokens.inkSoft, fontSize: 13.5),
                            ),
                          ],
                        ),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: OutlinedButton.icon(
              onPressed: () async {
                final nameCtrl = TextEditingController();
                final name = await showDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Add family profile'),
                    content: TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      decoration: const InputDecoration(
                          hintText: 'Name (only on this device)'),
                    ),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, nameCtrl.text),
                          child: const Text('Add profile')),
                    ],
                  ),
                );
                if (name != null && context.mounted) {
                  await c.createProfile(name);
                }
              },
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Add a family member'),
            ),
          ),
          const SectionTitle('Caregiver note'),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 0),
            child: Text(
              'Profiles are a safety boundary: switch explicitly before adding or logging a dose, so one person’s medicines can never appear in another’s routine.',
              style: TextStyle(color: AppTokens.inkSoft, height: 1.45),
            ),
          ),
          const SectionTitle('Language'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Card(
              margin: EdgeInsets.zero,
              child: Column(children: [
                for (final l in ['en', 'hi'])
                  ListTile(
                    leading: const Icon(Icons.language_rounded, color: AppTokens.emerald),
                    title: Text(languageName(l),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(languageStatus(l)),
                    trailing: c.locale == l
                        ? const Icon(Icons.check_circle, color: AppTokens.emerald)
                        : null,
                    onTap: () => c.setLocale(l),
                  ),
                ListTile(
                  leading: const Icon(Icons.language_rounded, color: AppTokens.inkSoft),
                  title: Text(languageName('or')),
                  subtitle: Text(languageStatus('or')),
                  trailing: const Chip(
                      label: Text('In testing', style: TextStyle(fontSize: 11))),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
