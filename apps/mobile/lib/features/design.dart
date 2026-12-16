/// Design tokens (specs/UI_UX_SPEC.md): calm healthcare identity, emerald
/// primary, WCAG AA contrast, generous touch targets, elderly-friendly type.
library;

import 'package:flutter/material.dart';

class AppTokens {
  static const emerald = Color(0xFF126A53);
  static const emeraldDeep = Color(0xFF0B4A3A);
  static const bgLight = Color(0xFFF9FAF7);
  static const bgDark = Color(0xFF121614);
  static const surfaceDark = Color(0xFF1C2320);
  static const amber = Color(0xFFB7791F);
  static const danger = Color(0xFFB3261E);
  static const radius = 18.0;
  static const minTouch = 48.0;
}

ThemeData buildTheme(Brightness brightness, {bool highContrast = false}) {
  final dark = brightness == Brightness.dark;
  // High-contrast mode: deepened primary + pure black/white surfaces.
  final scheme = ColorScheme.fromSeed(
    seedColor: AppTokens.emerald,
    brightness: brightness,
    primary: highContrast && !dark
        ? AppTokens.emeraldDeep
        : AppTokens.emerald,
    secondary: AppTokens.amber,
    error: AppTokens.danger,
    surface: highContrast
        ? (dark ? Colors.black : Colors.white)
        : (dark ? AppTokens.surfaceDark : Colors.white),
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? AppTokens.bgDark : AppTokens.bgLight,
    fontFamily: 'Roboto',
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: dark ? const Color(0xFFE8ECE9) : const Color(0xFF16211C),
      displayColor: dark ? const Color(0xFFE8ECE9) : const Color(0xFF16211C),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? AppTokens.bgDark : AppTokens.bgLight,
      foregroundColor: dark ? const Color(0xFFE8ECE9) : const Color(0xFF16211C),
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: dark ? AppTokens.surfaceDark : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        side: BorderSide(
            color: (dark ? Colors.white : AppTokens.emerald)
                .withValues(alpha: highContrast ? 0.45 : 0.14)),
      ),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(AppTokens.minTouch, AppTokens.minTouch),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(AppTokens.minTouch, AppTokens.minTouch),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28)),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: AppTokens.emerald.withValues(alpha: 0.16),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide.none,
      ),
      filled: true,
      fillColor: dark ? AppTokens.surfaceDark : Colors.white,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    ),
  );
}

class MockBadge extends StatelessWidget {
  const MockBadge({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppTokens.amber.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTokens.amber.withValues(alpha: 0.5)),
        ),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.science_outlined, size: 14, color: AppTokens.amber),
          SizedBox(width: 5),
          Text('MOCK',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTokens.amber,
                  letterSpacing: 0.6)),
        ]),
      );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w700)),
      );
}
