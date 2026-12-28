import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import 'design.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  String _locale = 'en';
  bool _largeText = false;
  bool _highContrast = false;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final hi = _locale == 'hi';
    return Scaffold(
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
          child: FilledButton.icon(
            onPressed: () async {
              await c.setHighContrast(_highContrast);
              await c.setLargeText(_largeText);
              await c.completeOnboarding(_name.text, _locale);
            },
            icon: const Icon(Icons.arrow_forward_rounded),
            label: Text(hi ? 'शुरू करें — साइन-अप नहीं चाहिए' : 'Continue'),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Row(children: [
              const BrandMark(),
              const SizedBox(width: 14),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Aushadhi AI',
                      style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900, letterSpacing: -0.4)),
                  Text('Snap. Speak. Remember.',
                      style: TextStyle(color: AppTokens.emerald, fontWeight: FontWeight.w600)),
                ],
              ),
              const Spacer(),
              const MockBadge(),
            ]),
            const SizedBox(height: 22),
            HeroPanel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hi ? 'नमस्ते 👋' : 'Namaste 👋',
                    style: const TextStyle(color: Color(0xFFFFC46B), fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                  hi ? 'आपकी दवाइयों की याद, सुरक्षित और सरल' : 'Your medicines, remembered gently',
                  style: const TextStyle(
                      color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900, height: 1.15),
                ),
                const SizedBox(height: 10),
                Text(
                  hi
                      ? 'फोटो लें, वॉयस नोट भेजें या बताएं क्या कहा गया था — सहेजने से पहले सब कुछ आपकी समीक्षा के सामने रखा जाएगा।'
                      : 'Snap a photo, send a voice note, or tell us what you were told — everything is shown back for your approval before it is saved.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 15.5, height: 1.45),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            _Feature(
                icon: Icons.photo_camera_outlined,
                title: hi ? 'तस्वीर लें' : 'Snap the strip',
                body: hi ? 'आपकी फोटो, सबूत के रूप में सहेजी जाती है।' : 'Your photo stays as proof.'),
            _Feature(
                icon: Icons.mic_none_rounded,
                title: hi ? 'बोलकर बताएं' : 'Just say it',
                body: hi ? 'वॉयस नोट भेजें, जैसे WhatsApp पर।' : 'Send a voice note, like WhatsApp.'),
            _Feature(
                icon: Icons.alarm_outlined,
                title: hi ? 'समय पर याद' : 'Reminders without internet',
                body: hi ? 'इंटरनेट के बिना भी अलार्म बजते हैं।' : 'Reminders ring even without internet.'),
            _Feature(
                icon: Icons.lock_outline_rounded,
                title: hi ? 'पूरी तरह निजी' : 'Private by design',
                body: hi ? 'सब कुछ एन्क्रिप्टेड, केवल इस फ़ोन पर।' : 'Encrypted on this phone. No account.'),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const Icon(Icons.science_outlined, color: AppTokens.amber, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(mockBanner(_locale),
                        style: const TextStyle(fontSize: 14, height: 1.4)),
                  ),
                ]),
              ),
            ),
            const SectionTitle('Your name (optional)'),
            TextField(
              controller: _name,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                  hintText: 'e.g. Me / मुझे', prefixIcon: const Icon(Icons.person_outline)),
            ),
            const SectionTitle('Language / भाषा'),
            RadioGroup<String>(
              groupValue: _locale,
              onChanged: (v) => setState(() => _locale = v ?? 'en'),
              child: Card(
                margin: EdgeInsets.zero,
                child: Column(children: [
                  for (final l in ['en', 'hi'])
                    RadioListTile<String>(
                      value: l,
                      title: Text(languageName(l),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      subtitle: Text(capabilitySummary(l)),
                    ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  for (final l in ['or', 'mr', 'ta', 'bn'])
                    ListTile(
                      dense: true,
                      title: Text(languageName(l),
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, color: AppTokens.inkSoft)),
                      subtitle: Text(capabilitySummary(l)),

                    ),
                ]),
              ),
            ),
            SectionTitle(hi ? 'पढ़ने में आसानी' : 'Easier to read'),
            Card(
              margin: EdgeInsets.zero,
              child: Column(children: [
                SwitchListTile(
                  title: Text(hi ? 'बड़ा अक्षर' : 'Larger text'),
                  subtitle: Text(hi
                      ? 'ऐप में शब्द बड़े दिखेंगे।'
                      : 'Bigger words everywhere in the app.'),
                  value: _largeText,
                  onChanged: (v) => setState(() => _largeText = v),
                ),
                SwitchListTile(
                  title: Text(hi ? 'तेज़ कंट्रास्ट' : 'Higher contrast'),
                  subtitle: Text(hi
                      ? 'मज़बूत अक्षर और किनारे।'
                      : 'Stronger text and borders.'),
                  value: _highContrast,
                  onChanged: (v) => setState(() => _highContrast = v),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            const Text(
              'We will show you what we understood and ask you to check it before saving.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: AppTokens.inkSoft, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title;
  final String body;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
                color: AppTokens.mint, borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: AppTokens.emeraldDeep, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text(body, style: const TextStyle(color: AppTokens.inkSoft, fontSize: 14.5, height: 1.35)),
            ]),
          ),
        ]),
      );
}
