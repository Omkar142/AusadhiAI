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

  final _inviteController = TextEditingController();
  bool _consent = false;

  @override
  void dispose() {
    _inviteController.dispose();
    super.dispose();
  }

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
                  subtitle: Text(capabilitySummary(l)),
                  trailing: c.locale == l
                      ? const Icon(Icons.check_circle, color: AppTokens.emerald)
                      : null,
                  onTap: () => c.setLocale(l),
                ),
              ListTile(
                leading: const Icon(Icons.language_rounded, color: AppTokens.inkSoft),
                title: Text(languageName('or')),
                subtitle: Text(languageStatus('or')),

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
              ListTile(
                leading: const Icon(Icons.lock_outline_rounded,
                    color: AppTokens.emerald),
                title: const Text('Your medicines stay on this phone'),
                subtitle: Text(c.connectedAiActive
                    ? 'No account is needed. Only messages, photos, or recordings you send for analysis leave this phone — see Aushadhi Saathi below.'
                    : 'No account is needed. Nothing is uploaded in this demo.'),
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
                  final status = await Permission.notification.request();
                  if (!status.isGranted && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text(
                            'Notifications are off — enable them for Aushadhi AI in Android Settings or reminder alerts won\'t show.')));
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.health_and_safety_outlined),
                title: const Text('Check reminder health'),
                subtitle: const Text('Re-checks permissions and pending reminders'),
                trailing: const Icon(Icons.refresh),
                onTap: () async {
                  await c.reconcile();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content:
                          Text(c.notice ?? 'Reminder health checked.')));
                },
              ),
            ]),
          ),
          const SectionTitle('Aushadhi Saathi (owner-authorized)'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    Icon(Icons.cloud_outlined, color: AppTokens.emerald),
                    SizedBox(width: 8),
                    Text('Aushadhi Saathi',
                        style:
                            TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ]),
                  const SizedBox(height: 8),
                  const Text(
                    'With your permission, the message, photo, or recording you '
                    'choose to send for analysis goes through our secure gateway '
                    'to Google Gemini. Your saved medicines list, reminders, '
                    'and profile never leave this phone. Nothing sent here is '
                    'stored or used for training. You can disconnect any time. '
                    'This study build only works with dummy (synthetic) data — '
                    'never real patient information.',
                    style: TextStyle(height: 1.45),
                  ),
                  if (c.gateway == null) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'This build is on-device only — Aushadhi Saathi is not configured.',
                      style: TextStyle(color: AppTokens.inkSoft, height: 1.45),
                    ),
                  ] else if (c.connectedAiActive) ...[
                    const SizedBox(height: 12),
                    const Row(children: [
                      Icon(Icons.check_circle, color: AppTokens.emerald),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Connected — new analyses go through the gateway.',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: c.gatewayBusy
                          ? null
                          : () async {
                              final messenger = ScaffoldMessenger.of(context);
                              await c.disconnectGateway();
                              if (!mounted) return;
                              setState(() {});
                              messenger.showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'Disconnected. Back to the on-device demo.')),
                              );
                            },
                      icon: const Icon(Icons.cloud_off_outlined),
                      label: const Text('Disconnect'),
                    ),
                  ] else ...[
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _consent,
                      onChanged: (v) => setState(() => _consent = v ?? false),
                      title: const Text(
                        'I understand and agree',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(
                        'I understand my messages, photos, and voice notes I choose '
                        'to analyse will be sent to the connected service.',
                      ),
                    ),
                    TextField(
                      controller: _inviteController,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Invite code',
                        hintText: 'From your clinic or the study team',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (c.gatewayError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        c.gatewayError!,
                        style: const TextStyle(
                            color: AppTokens.danger, height: 1.45),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: (!c.gatewayBusy &&
                              _consent &&
                              _inviteController.text.trim().isNotEmpty)
                          ? () async {
                              final messenger = ScaffoldMessenger.of(context);
                              final ok = await c
                                  .connectGateway(_inviteController.text);
                              if (!mounted) return;
                              setState(() {
                                if (ok) {
                                  _inviteController.clear();
                                  _consent = false;
                                }
                              });
                              if (ok) {
                                messenger.showSnackBar(
                                  const SnackBar(
                                      content: Text(
                                          'Aushadhi Saathi on. New analyses now use the gateway.')),
                                );
                              }
                            }
                          : null,
                      icon: c.gatewayBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_outlined),
                      label: Text(c.gatewayBusy ? 'Connecting…' : 'Connect'),
                    ),
                  ],
                ],
              ),
            ),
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
              ListTile(
                title: const Text('Build'),
                subtitle: Text(c.connectedAiActive
                    ? 'Aushadhi Saathi (synthetic study mode) via the owner gateway.\nDisconnect any time to return to the on-device demo.'
                    : 'On-device demo — simulated AI.\nAushadhi Saathi is a separate, owner-authorized step.'),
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
