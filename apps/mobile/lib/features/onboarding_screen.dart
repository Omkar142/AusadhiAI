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
  final _name = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppTokens.emerald,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.medication_rounded,
                    color: Colors.white, size: 30),
              ),
              const SizedBox(width: 14),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Aushadhi AI',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  Text('Snap. Speak. Remember.',
                      style: TextStyle(color: AppTokens.emerald)),
                ],
              ),
              const Spacer(),
              const MockBadge(),
            ]),
            const SizedBox(height: 28),
            Text(
              _locale == 'hi'
                  ? 'अपनी दवाइयों की याद, आपकी जेब में'
                  : 'Your medicine memory, in your pocket',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.2),
            ),
            const SizedBox(height: 10),
            Text(
              mockBanner(_locale),
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.75),
                  fontSize: 16,
                  height: 1.45),
            ),
            const SizedBox(height: 12),
            Text(
              _locale == 'hi'
                  ? 'फोटो लें, वॉयस नोट भेजें या निर्देश लिखें। सहेजने से पहले हर विवरण आपकी समीक्षा के लिए दिखाया जाएगा। कोई खाता आवश्यक नहीं — सब कुछ इस डिवाइस पर एन्क्रिप्टेड रहता है।'
                  : 'Snap a photo, send a voice note, or type what you were told. Every detail is shown back for your review before anything is saved. No account needed — everything stays encrypted on this device.',
              style: const TextStyle(fontSize: 16, height: 1.5),
            ),
            const SectionTitle('Your name (optional)'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _name,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                    hintText: 'e.g. Me / मुझे', prefixIcon: Icon(Icons.person_outline)),
              ),
            ),
            const SectionTitle('Language / भाषा'),
            RadioGroup<String>(
              groupValue: _locale,
              onChanged: (v) => setState(() => _locale = v ?? 'en'),
              child: Column(
                children: ['en', 'hi']
                    .map((l) => Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 4),
                          child: RadioListTile<String>(
                            value: l,
                            title: Text(
                                l == 'en' ? 'English' : 'हिन्दी (Hindi)'),
                            subtitle: Text(l == 'en'
                                ? 'Validated in this build'
                                : 'इस बिल्ड में सत्यापित • Odia: feasibility stage'),
                            secondary: const Icon(Icons.language),
                          ),
                        ))
                    .toList(),
              ),
            ),
            for (final l in ['or', 'mr', 'ta', 'bn'])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.language, size: 20),
                  title: Text(l),
                  trailing: const Chip(
                      label: Text('Coming — not validated yet', style: TextStyle(fontSize: 11))),
                ),
              ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () =>
                  c.completeOnboarding(_name.text, _locale),
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Get started — no sign-up'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Simulated AI in this build never leaves the device and never invents doses. '
              'Missing details stay as questions.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
