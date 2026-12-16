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
        actions: const [],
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
                subtitle: const Text('Makes text bigger in this app. Your phone’s own text size is always respected too.'),
                value: c.largeText,
                onChanged: c.setLargeText,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Aa  Sample text',
                      style: TextStyle(
                          fontSize: c.largeText ? 30 : 19,
                          fontWeight: FontWeight.w700,
                          color: AppTokens.emeraldDeep)),
                ),
              ),
            ]),
          ),
          const SectionTitle('Language'),
          Card(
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
                trailing: const Text('Coming soon',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTokens.inkSoft)),
              ),
              const ListTile(
                dense: true,
                title: Text('More languages are on the way',
                    style: TextStyle(color: AppTokens.inkSoft)),
                subtitle: Text(
                    'Odia is being tested first, then other Indian languages. Each one is switched on only after native-speaker checking.'),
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
                      ? 'Voice is ready for ${languageName(c.locale)} — generated on this phone, no internet needed.'
                      : 'Voice is not ready yet for ${languageName(c.locale)}. '
                          'Reminders still show as text and ring normally, and your own voice notes can be replayed.',
                  style: const TextStyle(height: 1.45),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final sample = c.locale == 'hi'
                        ? 'एक गोली भोजन के साथ सुबह आठ बजे लें।'
                        : 'Take one tablet with food at 8:00 AM.';
                    final ok = await c.speakApproved(sample);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: Text(ok
                            ? 'Sample played on this device.'
                            : 'Voice sample is not available for this language yet.')));
                  },
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Listen to a sample'),
                ),
              ]),
            ),
          ),
          const SectionTitle('Privacy'),
          Card(
            child: Column(children: [
              const ListTile(
                leading: Icon(Icons.lock_outline_rounded, color: AppTokens.emerald),
                title: Text('Your medicines stay on this phone'),
                subtitle: Text('No account is needed. Nothing is uploaded in this demo.'),
              ),
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: const Text('Download my medicines'),
                subtitle: const Text('A readable copy of this profile. We will ask you to confirm first.'),
                onTap: _export,
              ),
              ListTile(
                leading: const Icon(Icons.delete_forever_outlined, color: AppTokens.danger),
                title: const Text('Delete this profile',
                    style: TextStyle(color: AppTokens.danger)),
                subtitle: const Text('Deletes this profile and all its medicines and reminders. This cannot be undone.'),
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
                    'English and हिन्दी (Hindi) are available now. '
                    '${languageName('or')} is being tested. More Indian languages are on the way, each checked by native speakers first.'),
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
