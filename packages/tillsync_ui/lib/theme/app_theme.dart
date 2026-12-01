import 'package:flutter/material.dart';

import 'tillsync_tokens.dart';

/// Temporary aliases for a few non-screen widgets still importing this file.
/// Prefer [TsColors] for new UI work.
class TillColors {
  static const sidebar = TsColors.wallBase;
  static const sidebarMuted = TsColors.textMuted;
  static const primary = TsColors.accent;
  static const primaryBright = TsColors.accent;
  static const primarySoft = TsColors.accent;
  static const canvas = TsColors.surface;
  static const surface = TsColors.surfaceRaised;
  static const headerFill = TsColors.titleBar;
  static const line = TsColors.border;
  static const text = TsColors.textPrimary;
  static const muted = TsColors.textMuted;
  static const success = Color(0xFF165236);
  static const successSoft = Color(0xFFDDEFE4);
  static const danger = TsColors.danger;
  static const dangerSoft = Color(0xFFF8D9D2);
  static const amber = Color(0xFF7A4300);
  static const ink = TsColors.textPrimary;
}

class AppTheme {
  /// Package-qualified so Material defaults resolve fonts from tillsync_ui.
  static const fontFamily = 'packages/tillsync_ui/Inter';

  /// Flat Material theme from design tokens.
  /// [accent] overrides the default brand colour (settings / license later).
  static ThemeData light({Color? accent}) {
    final brand = accent ?? TsColors.accent;
    final onBrand = TsColors.onAccent;

    final scheme = ColorScheme.light(
      primary: brand,
      onPrimary: onBrand,
      secondary: TsColors.wallBase,
      onSecondary: Colors.white,
      surface: TsColors.surfaceRaised,
      onSurface: TsColors.textPrimary,
      error: TsColors.danger,
      onError: Colors.white,
      outline: TsColors.borderInput,
    );

    final textTheme = TextTheme(
      displayLarge: TsText.display.copyWith(color: TsColors.textPrimary),
      displayMedium: TsText.h1Kpi,
      displaySmall: TsText.h1,
      headlineLarge: TsText.h1,
      headlineMedium: TsText.h2Large,
      headlineSmall: TsText.h2,
      titleLarge: TsText.h3Large,
      titleMedium: TsText.h3,
      titleSmall: TsText.bodyStrong,
      bodyLarge: TsText.body.copyWith(fontSize: 15),
      bodyMedium: TsText.body,
      bodySmall: TsText.caption,
      labelLarge: TsText.bodyStrong,
      labelMedium: TsText.label,
      labelSmall: TsText.captionStrong,
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(TsRadius.input),
      borderSide: const BorderSide(color: TsColors.borderInput),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: TsColors.surface,
      canvasColor: TsColors.surface,
      visualDensity: VisualDensity.standard,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: TsColors.surface,
        foregroundColor: TsColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: TsColors.surfaceRaised,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TsRadius.card),
          side: const BorderSide(color: TsColors.borderCard),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: TsColors.surfaceRaised,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TsRadius.card),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: TsColors.surfaceRaised,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: const DividerThemeData(
        color: TsColors.divider,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: TsColors.surfaceRaised,
        hintStyle: TsText.caption,
        labelStyle: TsText.label,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        border: inputBorder,
        enabledBorder: inputBorder,
        disabledBorder: inputBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TsRadius.input),
          borderSide: BorderSide(color: brand, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(TsRadius.input),
          borderSide: const BorderSide(color: TsColors.danger),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: brand,
          foregroundColor: onBrand,
          disabledBackgroundColor: TsColors.segmentBg,
          disabledForegroundColor: TsColors.textMuted,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(48, TsSize.buttonHeight),
          textStyle: TsText.bodyStrong,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TsRadius.button),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: brand,
          foregroundColor: onBrand,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(48, TsSize.buttonHeight),
          textStyle: TsText.bodyStrong,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TsRadius.button),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: TsColors.textPrimary,
          side: const BorderSide(color: TsColors.borderInput),
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(48, TsSize.buttonHeight),
          textStyle: TsText.bodyStrong,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TsRadius.button),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: TsColors.textBody,
          textStyle: TsText.bodyStrong,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: TsColors.surfaceRaised,
        selectedColor: TsColors.textPrimary,
        disabledColor: TsColors.segmentBg,
        secondarySelectedColor: TsColors.textPrimary,
        labelStyle: TsText.label,
        secondaryLabelStyle: TsText.label.copyWith(color: Colors.white),
        padding: const EdgeInsets.symmetric(
          horizontal: TsSize.chipPadH,
          vertical: TsSize.chipPadV,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TsRadius.chip),
          side: const BorderSide(color: TsColors.border),
        ),
        side: const BorderSide(color: TsColors.border),
        elevation: 0,
        pressElevation: 0,
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return brand;
          return TsColors.surfaceRaised;
        }),
        checkColor: WidgetStateProperty.all(onBrand),
        side: const BorderSide(color: TsColors.borderInput, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: brand),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: brand,
        foregroundColor: onBrand,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
      ),
    );
  }
}