import 'package:flutter/material.dart';

/// Bold and clean: black on white, one strong accent, big type, big targets.
/// High contrast so it reads in bright daylight; buttons at least 56px tall for
/// gloves and cracked screens. Text sizes come from the theme and follow the
/// phone's large-text setting.
class KerbwiseColors {
  static const ink = Color(0xFF111111);
  static const muted = Color(0xFF555555);
  static const surface = Color(0xFFFFFFFF);
  static const line = Color(0xFFE2E2E2);
  static const accent = Color(0xFFD6246E); // Kerbwise pink (placeholder until we have their brand)
  static const good = Color(0xFF0B7A3B);
  static const warn = Color(0xFF9A5B00);
  static const bad = Color(0xFFB3261E);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: KerbwiseColors.accent,
      primary: KerbwiseColors.ink,
      onPrimary: Colors.white,
      secondary: KerbwiseColors.accent,
      surface: KerbwiseColors.surface,
      error: KerbwiseColors.bad,
    ),
    scaffoldBackgroundColor: KerbwiseColors.surface,
  );
  final text = base.textTheme.apply(bodyColor: KerbwiseColors.ink, displayColor: KerbwiseColors.ink);
  return base.copyWith(
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 17),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: KerbwiseColors.surface,
      foregroundColor: KerbwiseColors.ink,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: KerbwiseColors.ink),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        foregroundColor: KerbwiseColors.ink,
        side: const BorderSide(color: KerbwiseColors.ink, width: 2),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    ),
    dividerTheme: const DividerThemeData(color: KerbwiseColors.line, space: 1),
  );
}
