import 'package:flutter/material.dart';

/// Palet warna persis desain Figma KITCHEN SYNCH — POS & Admin.
class PosPalette {
  static const Color canvas = Color(0xFF0B0C0E);
  static const Color railBg = Color(0xFF121418);
  static const Color panelBg = Color(0xFF13151A);
  static const Color surface = Color(0xFF181A1F);
  static const Color elevated = Color(0xFF20232A);
  static const Color border = Color(0xFF2A2D35);
  static const Color divider = Color(0xFF23262E);

  static const Color orange = Color(0xFFF97316);
  static const Color orangeSoftBg = Color(0xFF2B180B);
  static const Color orangeBorder = Color(0x99F97316);

  static const Color textPrimary = Color(0xFFF9FAFB);
  static const Color textSecondary = Color(0xFF9CA3AF);
  static const Color textMuted = Color(0xFF6B7280);

  static const Color green = Color(0xFF22C55E);
  static const Color greenBg = Color(0xFF11261B);
  static const Color greenBorder = Color(0x6622C55E);

  static const Color redSolid = Color(0xFFEF4444);
  static const Color redBg = Color(0xFF3F1518);
  static const Color redBorder = Color(0x66EF4444);
  static const Color redText = Color(0xFFFCA5A5);

  static ThemeData buildDarkTheme() {
    const colorScheme = ColorScheme.dark(
      primary: orange,
      onPrimary: Color(0xFF0B0C0E),
      secondary: Color(0xFFEA580C),
      onSecondary: Colors.white,
      surface: surface,
      onSurface: textPrimary,
      onSurfaceVariant: textSecondary,
      outline: border,
      surfaceContainerHighest: elevated,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Plus Jakarta Sans',
      fontFamilyFallback: const <String>['Inter', 'sans-serif'],
      colorScheme: colorScheme,
      scaffoldBackgroundColor: canvas,
      canvasColor: surface,
      dividerColor: divider,
      textTheme: ThemeData.dark().textTheme.apply(
            fontFamily: 'Plus Jakarta Sans',
            fontFamilyFallback: const <String>['Inter', 'sans-serif'],
            bodyColor: textPrimary,
            displayColor: textPrimary,
          ),
    );
  }
}
