import 'package:flutter/material.dart';

class TillColors {
  static const sidebar = Color(0xFF131B2E);
  static const sidebarMuted = Color(0xFF7C839B);
  static const primary = Color(0xFF0051D5);
  static const primaryBright = Color(0xFF316BF3);
  static const primarySoft = Color(0xFF2563EB);
  static const canvas = Color(0xFFF7F9FB);
  static const surface = Color(0xFFFFFFFF);
  static const headerFill = Color(0xFFF2F4F6);
  static const line = Color(0x80C6C6CD);
  static const text = Color(0xFF191C1E);
  static const muted = Color(0xFF45464D);
  static const success = Color(0xFF10B981);
  static const successSoft = Color(0xFFD1FAE5);
  static const danger = Color(0xFFEF4444);
  static const dangerSoft = Color(0xFFFEE2E2);
  static const amber = Color(0xFFB45309);
  static const ink = Color(0xFF191C1E);
}

class AppTheme {
  static ThemeData light() {
    final textTheme = ThemeData.light().textTheme;
    const scheme = ColorScheme.light(
      primary: TillColors.primary,
      onPrimary: Colors.white,
      secondary: TillColors.sidebar,
      onSecondary: Colors.white,
      surface: TillColors.surface,
      onSurface: TillColors.text,
      error: TillColors.danger,
      onError: Colors.white,
    );

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: TillColors.canvas,
      visualDensity: VisualDensity.standard,
      textTheme: textTheme.apply(bodyColor: TillColors.text, displayColor: TillColors.text),
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: TillColors.canvas,
        foregroundColor: TillColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: TillColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: Color(0x80C6C6CD)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: TillColors.surface,
        hintStyle: const TextStyle(color: TillColors.muted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0x80C6C6CD)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0x80C6C6CD)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: TillColors.primary, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: TillColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 44),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12, letterSpacing: 0.6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: TillColors.primary,
          side: const BorderSide(color: Color(0x80C6C6CD)),
          minimumSize: const Size(48, 44),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12, letterSpacing: 0.6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        ),
      ),
    );
  }
}
