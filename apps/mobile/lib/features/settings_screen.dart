import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import 'design.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppController get c => widget.controller;

  Future<void> _openExactSettings() async {
    try {
      await const MethodChannel('com.aushadhi/alarms')
          .invokeMethod('openExactAlarmSettings');
    } catch (_) {
      await openAppSettings();
    }
  }

  Future<void> _deleteProfile() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this profile?'),
        content: const Text(
            'This permanently deletes this profile’s encrypted medicines, photos, recordings, and logs on this device. This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep it')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTokens.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await c.deleteActiveProfile();
  }

  Future<void> _export() async {
    final json = c.exportActiveProfileJson();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Export profile data'),
        content: const Text(
            'This creates a readable copy of this profile’s private history. '
            'Only keep it somewhere safe — anyone who gets it can read it.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          FilledButton.icon(
            icon: const Icon(Icons.copy_rounded),
            label: const Text('Copy export'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: json));
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: const [Padding(padding: EdgeInsets.only(right: 12), child: MockBadge())],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const SectionTitle('Accessibility'),
          Card(
            child: Column(children: [
              SwitchListTile(
                title: const Text('Higher contrast'),
                subtitle: const Text('Stronger text and borders'),
                value: c.highContrast,
                onChanged: c.setHighContrast,
              ),
              SwitchListTile(
                title: const Text('Larger text'),
                subtitle: const Text('Your system text size (up to 200%) is always respected'),
                value: c.largeText,
                onChanged: c.setLargeText,
              ),
            ]),
          ),
          const SectionTitle('Voice'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.record_voice_over_outlined, color: AppTokens.emerald),
                  SizedBox(width: 8),
                  Text('On-device voice',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ]),
                const SizedBox(height: 8),
                Text(
                  c.tts.supports(c.locale)
                      ? 'A validated voice pack is ready for ${languageName(c.locale)}.'
                      : 'No voice pack is installed yet for ${languageName(c.locale)}. '
                          'Reminders still show as text and ring normally, and your own voice notes can be replayed. '
                          'No voice is ever sent to the cloud.',
                  style: const TextStyle(height: 1.45),
                ),
              ]),
            ),
          ),
          const SectionTitle('Privacy'),
          Card(
            child: Column(children: [
              const ListTile(
                leading: Icon(Icons.wifi_off_outlined, color: AppTokens.emerald),
                title: Text('Demo build — nothing leaves this phone'),
                subtitle: Text('The simulated assistant runs entirely on-device.'),
                trailing: Chip(label: Text('Offline', style: TextStyle(fontSize: 11))),
              ),
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: const Text('Export this profile'),
                subtitle: const Text('Sensitive readable copy — explicit action only'),
                onTap: _export,
              ),
              ListTile(
                leading: const Icon(Icons.delete_forever_outlined, color: AppTokens.danger),
                title: const Text('Delete active profile',
                    style: TextStyle(color: AppTokens.danger)),
                subtitle: const Text('Permanently erases encrypted data for this profile'),
                onTap: _deleteProfile,
              ),
            ]),
          ),
          const SectionTitle('Reminders & permissions'),
          Card(
            child: Column(children: [
              ListTile(
                leading: Icon(
                    c.exactAlarmAllowed ? Icons.alarm_on_outlined : Icons.alarm_off_outlined,
                    color: c.exactAlarmAllowed ? AppTokens.emerald : AppTokens.amber),
                title: Text(c.exactAlarmAllowed
                    ? 'Exact alarms: allowed'
                    : 'Exact alarms: off — reminders may be delayed'),
                subtitle: const Text('Tap to open Android’s exact-alarm settings'),
                trailing: const Icon(Icons.open_in_new),
                onTap: _openExactSettings,
              ),
              ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('Notifications'),
                subtitle: const Text('Needed to show reminder alerts'),
                trailing: const Icon(Icons.open_in_new),
                onTap: () async {
                  await Permission.notification.request();
                },
              ),
              ListTile(
                leading: const Icon(Icons.health_and_safety_outlined),
                title: const Text('Check reminder health'),
                subtitle: const Text('Re-checks permissions and pending reminders'),
                trailing: const Icon(Icons.refresh),
                onTap: c.reconcile,
              ),
            ]),
          ),
          const SectionTitle('Advanced · diagnostics'),
          Card(
            child: Column(children: [
              ListTile(
                title: const Text('Alarm engine state'),
                subtitle: Text(
                    'Exact alarms: ${c.exactAlarmAllowed ? 'allowed' : 'not allowed'} • '
                    '${c.occurrences.where((o) => o['intake'] == null).length} upcoming reminders tracked'),
              ),
              ListTile(
                title: const Text('Language coverage'),
                subtitle: Text(
                    'Available now: English, हिन्दी (Hindi)\n'
                    'In testing: ${languageName('or')}\n'
                    'All 22 scheduled Indian languages are planned; each is enabled only after native-speaker review and tests.'),
              ),
              const ListTile(
                title: Text('Build'),
                subtitle: Text(
                    'MOCK_LOCAL demo build — simulated AI on-device.\nConnected AI is a separate, owner-authorized step.'),
              ),
            ]),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 20, 0),
            child: Text(
              'Aushadhi AI records what you report hearing from your doctor or pharmacist. '
              'It does not diagnose, prescribe, or verify doses.',
              style: TextStyle(fontSize: 13, color: AppTokens.inkSoft, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
