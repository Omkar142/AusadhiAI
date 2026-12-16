import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import 'design.dart';

class FamilySettingsScreen extends StatefulWidget {
  const FamilySettingsScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<FamilySettingsScreen> createState() => _FamilySettingsScreenState();
}

class _FamilySettingsScreenState extends State<FamilySettingsScreen> {
  AppController get c => widget.controller;

  Future<void> _addProfile() async {
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add local profile'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name (stored only on this device)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, nameCtrl.text),
              child: const Text('Add')),
        ],
      ),
    );
    if (name != null) await c.createProfile(name);
  }

  Future<void> _deleteProfile() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this profile?'),
        content: const Text(
            'This permanently deletes this profile’s encrypted medicines, photos, recordings, and logs on this device. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTokens.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    if (ok == true) await c.deleteActiveProfile();
  }

  Future<void> _export() async {
    final json = c.exportActiveProfileJson();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Export (sensitive)'),
        content: const Text(
            'This export contains your private medication history in readable form. '
            'Only share it somewhere safe. It appears on the clipboard if you tap Copy.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          FilledButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: json));
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Copy export'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = c.profiles.firstWhere(
        (p) => p['id'] == c.activeProfileId,
        orElse: () => {'name': 'Me'});
    return Scaffold(
      appBar: AppBar(
        title: const Text('Family & Settings'),
        actions: const [Padding(padding: EdgeInsets.only(right: 12), child: MockBadge())],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const SectionTitle('Local profiles (no sync)'),
          Card(
            child: Column(children: [
              RadioGroup<String?>(
                groupValue: c.activeProfileId,
                onChanged: (v) {
                  if (v != null) c.switchProfile(v);
                },
                child: Column(
                  children: [
                    for (final p in c.profiles)
                      RadioListTile<String?>(
                        value: p['id'].toString(),
                        title: Text((p['name'] ?? 'Profile').toString()),
                        subtitle:
                            const Text('Stored encrypted on this device only'),
                        secondary: const Icon(Icons.person_outline),
                      ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(Icons.person_add_outlined),
                title: const Text('Add family member profile'),
                onTap: _addProfile,
              ),
            ]),
          ),
          const SectionTitle('Language'),
          Card(
            child: Column(children: [
              RadioGroup<String>(
                groupValue: c.locale,
                onChanged: (v) {
                  if (v != null) c.setLocale(v);
                },
                child: Column(
                  children: [
                    for (final l in ['en', 'hi'])
                      RadioListTile<String>(
                        value: l,
                        title: Text(l == 'en' ? 'English' : 'हिन्दी (Hindi)'),
                        subtitle: Text(
                            l == 'en' ? 'Validated' : 'सत्यापित (validated)'),
                      ),
                  ],
                ),
              ),
              const ListTile(
                dense: true,
                title: Text('Odia (or)'),
                subtitle: Text('Technical feasibility stage — not validated for medication use'),
                trailing: Chip(label: Text('Experimental', style: TextStyle(fontSize: 11))),
              ),
              for (final l in kFrameworkLocales.where((x) => !['en', 'hi', 'or'].contains(x)))
                ListTile(
                  dense: true,
                  title: Text(l),
                  trailing: const Chip(
                      label: Text('Not validated', style: TextStyle(fontSize: 11))),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Text(
                    'The app is built for all 22 scheduled Indian languages and international expansion; a language is only marked validated after native-speaker review and tests. Romanized/keyboard input and code-mixed messages are accepted — unclear clinical meaning always becomes a question, never a guess.'),
              ),
            ]),
          ),
          const SectionTitle('Voice (on-device only)'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.record_voice_over_outlined, color: AppTokens.emerald),
                  SizedBox(width: 8),
                  Text('Local voice packs',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                ]),
                const SizedBox(height: 8),
                const Text(
                    'No validated voice pack is installed in this MOCK build. '
                    'Fallback is on-screen text + the normal alarm + replay of your own original recording. '
                    'No cloud voice service is used, and unvalidated model text is never spoken.'),
                const SizedBox(height: 8),
                Text('Active profile: ${active['name']}'),
              ]),
            ),
          ),
          const SectionTitle('Alarms & permissions'),
          Card(
            child: Column(children: [
              SwitchListTile(
                title: const Text('Exact alarms allowed'),
                subtitle: Text(c.exactAlarmAllowed
                    ? 'Reminders can fire on time.'
                    : 'System may delay reminders. Allow exact alarms for timing.'),
                value: c.exactAlarmAllowed,
                onChanged: (_) => openAppSettings(),
              ),
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('Notification permission'),
                subtitle: const Text('Needed to show reminder alerts'),
                trailing: const Icon(Icons.open_in_new),
                onTap: () async {
                  await Permission.notification.request();
                },
              ),
              ListTile(
                leading: const Icon(Icons.health_and_safety_outlined),
                title: const Text('Alarm health check'),
                subtitle: const Text('Re-checks permissions and pending alarms'),
                trailing: const Icon(Icons.refresh),
                onTap: c.reconcile,
              ),
            ]),
          ),
          const SectionTitle('Accessibility'),
          Card(
            child: Column(children: [
              SwitchListTile(
                title: const Text('Higher contrast'),
                value: c.highContrast,
                onChanged: c.setHighContrast,
              ),
              SwitchListTile(
                title: const Text('Larger text'),
                subtitle: const Text('System text up to 200% is always respected'),
                value: c.largeText,
                onChanged: c.setLargeText,
              ),
            ]),
          ),
          const SectionTitle('Privacy & data'),
          Card(
            child: Column(children: [
              const ListTile(
                leading: Icon(Icons.wifi_off_outlined),
                title: Text('Network mode: MOCK_LOCAL'),
                subtitle: Text('Zero network in this build. Remote AI is off and locked.'),
                trailing: Chip(label: Text('OFF', style: TextStyle(fontSize: 11))),
              ),
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: const Text('Export this profile'),
                subtitle: const Text('Sensitive plaintext — explicit action only'),
                onTap: _export,
              ),
              ListTile(
                leading: const Icon(Icons.delete_forever_outlined, color: AppTokens.danger),
                title: const Text('Delete active profile',
                    style: TextStyle(color: AppTokens.danger)),
                onTap: _deleteProfile,
              ),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Text(
              'Aushadhi AI mock build: simulated AI on-device, encrypted local storage, '
              'offline reminders. It does not diagnose, prescribe, or verify doses.',
              style: TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
