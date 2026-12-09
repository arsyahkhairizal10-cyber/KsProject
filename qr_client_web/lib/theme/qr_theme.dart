import 'package:flutter/material.dart';

/// Palet & tema Dark Mode Murni KITCHEN SYNCH untuk Web QR Client (WBS 1.3.5).
///
/// - Latar Belakang: `#0B0C0E`
/// - Kartu / Kontainer: `#181A1F` dengan border tipis tegas `#2A2D35`
/// - Aksen Utama: Oranye `#F97316` / `#EA580C`
/// - Tipografi tajam: Plus Jakarta Sans / Inter, radius seragam 12px.
class QrAppPalette {
  static const Color primaryOrange = Color(0xFFF97316);
  static const Color primaryOrangeDeep = Color(0xFFEA580C);
  static const Color primaryOrangeSoftBg = Color(0xFF2B180B);
  static const Color primaryOrangeBorder = Color(0x66F97316);

  static const Color darkOuterBackdrop = Color(0xFF060708);
  static const Color darkCanvas = Color(0xFF0B0C0E);
  static const Color darkSurface = Color(0xFF181A1F);
  static const Color darkElevated = Color(0xFF20232A);
  static const Color darkBorder = Color(0xFF2A2D35);
  static const Color darkTextPrimary = Color(0xFFF9FAFB);
  static const Color darkTextSecondary = Color(0xFF9CA3AF);

  static const Color statusGreen = Color(0xFF22C55E);
  static const Color statusGreenBg = Color(0xFF13261B);
  static const Color statusGreenBorder = Color(0x4D22C55E);

  static const Color statusRedBg = Color(0xFF3F1518);
  static const Color statusRedText = Color(0xFFFCA5A5);

  static const double cardRadius = 12.0;

  static ThemeData buildDarkTheme() {
    const colorScheme = ColorScheme.dark(
      primary: primaryOrange,
      onPrimary: Colors.white,
      secondary: primaryOrangeDeep,
      onSecondary: Colors.white,
      surface: darkSurface,
      onSurface: darkTextPrimary,
      onSurfaceVariant: darkTextSecondary,
      outline: darkBorder,
      surfaceContainerHighest: darkElevated,
    );

    final baseTextTheme = ThemeData.dark().textTheme.apply(
          fontFamily: 'Plus Jakarta Sans',
          fontFamilyFallback: const <String>['Inter', 'sans-serif'],
          bodyColor: darkTextPrimary,
          displayColor: darkTextPrimary,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Plus Jakarta Sans',
      fontFamilyFallback: const <String>['Inter', 'sans-serif'],
      colorScheme: colorScheme,
      scaffoldBackgroundColor: darkCanvas,
      canvasColor: darkSurface,
      dividerColor: darkBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkCanvas,
        foregroundColor: darkTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      textTheme: baseTextTheme,
      dividerTheme: const DividerThemeData(
        color: darkBorder,
        thickness: 1,
        space: 1,
      ),
    );
  }
}

/// Pembungkus responsif mobile-first: menampilkan lebar penuh pada ponsel (`<= 480px`)
/// dan memusatkan kontainer mobile selebar `430px` pada layar desktop/tablet.
class QrMobileViewport extends StatelessWidget {
  const QrMobileViewport({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (constraints.maxWidth <= 480) {
          return child;
        }

        return ColoredBox(
          color: QrAppPalette.darkOuterBackdrop,
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 430),
              decoration: const BoxDecoration(
                color: QrAppPalette.darkCanvas,
                border: Border.symmetric(
                  vertical: BorderSide(
                    color: QrAppPalette.darkBorder,
                    width: 1,
                  ),
                ),
              ),
              child: ClipRect(child: child),
            ),
          ),
        );
      },
    );
  }
}
