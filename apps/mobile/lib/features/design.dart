/// Aushadhi design system — premium, calm, elderly-friendly.
/// Identity: deep emerald + fresh mint, pill/leaf motif, soft surfaces,
/// generous type (≥16sp body), 48dp+ targets, motion that respects
/// reduced-motion preferences via MediaQuery.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppTokens {
  static const emerald = Color(0xFF0E7A5C);
  static const emeraldDeep = Color(0xFF07432F);
  static const mint = Color(0xFFE7F4EE);
  static const mintSoft = Color(0xFFF2F9F5);
  static const ink = Color(0xFF122B23);
  static const inkSoft = Color(0xFF4A5D55);
  // Dark-mode readable variants (V1.4 audit): deep greens vanish on
  // dark surfaces — use bright mint accents + pale soft text instead.
  static const emeraldBright = Color(0xFF3ECF9E);
  static const inkSoftDark = Color(0xFFB9CFC4);
  static const mintDark = Color(0xFF1E3A2E);
  static const mintSoftDark = Color(0xFF22382F);

  /// Accent readable on the current background (bright in dark mode).
  static Color accent(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? emeraldBright
          : emerald;

  /// Strong accent readable on the current background.
  static Color accentStrong(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? emeraldBright
          : emeraldDeep;

  /// Secondary text readable on the current background.
  static Color softText(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? inkSoftDark
          : inkSoft;

  /// Soft card fill (mint in light, deep green-grey in dark).
  static Color softFill(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? mintSoftDark
          : mintSoft;

  /// Chip/card mint fill (dark-aware).
  static Color mintFill(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? mintDark : mint;
  static const bgDark = Color(0xFF0C1210);
  static const surfaceDark = Color(0xFF18211D);
  static const amber = Color(0xFFC07A12);
  static const danger = Color(0xFFB3261E);
  static const radius = 24.0;
  static const radiusSm = 16.0;
  static const minTouch = 52.0;
}

const _grad = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF0E7A5C), Color(0xFF07432F)],
);

ThemeData buildTheme(Brightness brightness, {bool highContrast = false}) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: AppTokens.emerald,
    brightness: brightness,
    primary: highContrast && !dark ? AppTokens.emeraldDeep : AppTokens.emerald,
    secondary: AppTokens.amber,
    error: AppTokens.danger,
    surface: highContrast
        ? (dark ? Colors.black : Colors.white)
        : (dark ? AppTokens.surfaceDark : Colors.white),
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor:
        highContrast && !dark ? Colors.white : (dark ? AppTokens.bgDark : AppTokens.mintSoft),
    fontFamily: 'Roboto',
  );
  final inkColor = dark ? const Color(0xFFE9F0EC) : AppTokens.ink;
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: inkColor, displayColor: inkColor),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: inkColor,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      centerTitle: false,
      titleTextStyle: TextStyle(
          fontSize: 21, fontWeight: FontWeight.w800, color: inkColor, letterSpacing: -0.3),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: dark ? AppTokens.surfaceDark : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radius),
        side: BorderSide(
            color: (dark ? Colors.white : AppTokens.emerald)
                .withValues(alpha: highContrast ? 0.5 : 0.10),
            width: highContrast ? 1.4 : 1),
      ),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(AppTokens.minTouch, AppTokens.minTouch),
        backgroundColor: AppTokens.emerald,
        foregroundColor: Colors.white,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(AppTokens.minTouch, AppTokens.minTouch),
        foregroundColor: dark ? AppTokens.emeraldBright : AppTokens.emeraldDeep,
        side: BorderSide(
            color: dark ? AppTokens.emeraldBright : AppTokens.emerald,
            width: 1.4),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      selectedColor: AppTokens.emerald.withValues(alpha: dark ? 0.28 : 0.16),
      checkmarkColor: dark ? AppTokens.emeraldBright : AppTokens.emeraldDeep,
      labelStyle: TextStyle(
          color: dark ? const Color(0xFFE9F0EC) : AppTokens.ink,
          fontSize: 16,
          fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(
          color: dark ? const Color(0xFFE9F0EC) : AppTokens.ink),
      side: BorderSide(
          color: (dark ? AppTokens.emeraldBright : AppTokens.emerald)
              .withValues(alpha: 0.35)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? AppTokens.surfaceDark : Colors.white,
      indicatorColor: AppTokens.emerald.withValues(alpha: dark ? 0.26 : 0.14),
      elevation: 0,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? (dark ? AppTokens.emeraldBright : AppTokens.emeraldDeep)
              : (dark ? AppTokens.inkSoftDark : AppTokens.inkSoft),
          size: 25)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(26),
        borderSide: BorderSide.none,
      ),
      filled: true,
      fillColor: dark ? AppTokens.surfaceDark : Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      hintStyle: TextStyle(
          color: (dark ? AppTokens.inkSoftDark : AppTokens.inkSoft)
              .withValues(alpha: 0.85)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? Colors.white
              : AppTokens.inkSoft),
      trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? AppTokens.emerald
              : AppTokens.inkSoft.withValues(alpha: 0.35)),
      trackOutlineColor: WidgetStateProperty.all(
          AppTokens.inkSoft.withValues(alpha: 0.45)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// Brand mark: emerald tile with a capsule + leaf-cross motif.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 52});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: _grad,
          borderRadius: BorderRadius.circular(size * 0.32),
          boxShadow: [
            BoxShadow(
                color: AppTokens.emerald.withValues(alpha: 0.30),
                blurRadius: 18,
                offset: const Offset(0, 8)),
          ],
        ),
        child: const Icon(Icons.medication_rounded, color: Colors.white, size: 30),
      );
}

/// Status indicator: honest demo/connected state, always visible.
/// Connected (gateway-backed) builds must never claim "Demo build".
class MockBadge extends StatelessWidget {
  const MockBadge({super.key, this.connected = false, this.locale = 'en'});
  final bool connected;
  final String locale;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: connected
              ? AppTokens.mint
              : AppTokens.amber.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: connected
                  ? AppTokens.emeraldDeep.withValues(alpha: 0.45)
                  : AppTokens.amber.withValues(alpha: 0.45)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(connected ? Icons.cloud_done_outlined : Icons.science_outlined,
              size: 13,
              color: connected ? AppTokens.emeraldDeep : AppTokens.amber),
          const SizedBox(width: 5),
          Text(connected ? 'Aushadhi Saathi' : 'Demo build',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: connected ? AppTokens.emeraldDeep : AppTokens.amber)),
        ]),
      );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w800, fontSize: 18)),
          ),
          ?trailing,
        ]),
      );
}

/// Backwards-compatible alias used across screens.
typedef SectionTitle = SectionHeader;

/// Deterministic decorative waveform from a seed (evidence id hash).
class WaveformBars extends StatelessWidget {
  const WaveformBars({super.key, required this.seed, this.bars = 28, this.height = 30, this.color});
  final String seed;
  final int bars;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final rnd = math.Random(seed.hashCode);
    final c = color ?? AppTokens.emerald;
    return SizedBox(
      height: height,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(bars, (i) {
          final h = 6 + rnd.nextDouble() * (height - 8);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.6),
            child: Container(
              width: 3.4,
              height: h,
              decoration: BoxDecoration(
                  color: c.withValues(alpha: 0.55 + (i % 5) * 0.09),
                  borderRadius: BorderRadius.circular(2)),
            ),
          );
        }),
      ),
    );
  }
}

/// Neutral placeholder when no medicine photo exists. A clean pill
/// icon + initial on a soft mint tile — deliberately NOT fake
/// packaging art (§3: never invent packaging; reviewer P1: identical
/// pixelated images across medicines look broken).
class MedFallbackArt extends StatelessWidget {
  const MedFallbackArt({super.key, required this.name, this.size = 64});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty ? '?' : name[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTokens.mint,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTokens.emerald.withValues(alpha: 0.18)),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.medication_outlined,
            size: size * 0.32, color: AppTokens.emeraldDeep.withValues(alpha: 0.75)),
        const SizedBox(height: 2),
        Text(initial,
            style: TextStyle(
                fontSize: size * 0.24,
                fontWeight: FontWeight.w900,
                color: AppTokens.emeraldDeep)),
      ]),
    );
  }
}

/// Soft press-scale wrapper for cards/buttons (respects reduced motion).
class Pressable extends StatelessWidget {
  const Pressable({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppTokens.radius),
      onTap: onTap,
      child: child,
    );
  }
}

/// Animated typing indicator (three soft dots).
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});
  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ac = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat();
  @override
  void dispose() {
    _ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return const Text('…');
    }
    return AnimatedBuilder(
      animation: _ac,
      builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTokens.emerald.withValues(
                    alpha: 0.35 +
                        0.45 *
                            (0.5 -
                                0.5 *
                                    math.cos((_ac.value * 6.28) - i * 0.9))),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Gradient hero panel used on onboarding / detail headers.
class HeroPanel extends StatelessWidget {
  const HeroPanel({super.key, required this.child, this.padding = const EdgeInsets.all(22)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: _grad,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
                color: AppTokens.emeraldDeep.withValues(alpha: 0.28),
                blurRadius: 24,
                offset: const Offset(0, 12)),
          ],
        ),
        child: child,
      );
}
