import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pengelola tema Terang & Gelap untuk Web QR Client (persisten di [SharedPreferences]).
class QrThemeController extends ValueNotifier<ThemeMode> {
  QrThemeController() : super(ThemeMode.dark);

  static const String prefKey = 'qr_client_theme_mode';

  bool get isDark => value == ThemeMode.dark;

  Future<void> loadSavedTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(prefKey);
      value = saved == 'light' ? ThemeMode.light : ThemeMode.dark;
    } catch (_) {
      value = ThemeMode.dark;
    }
  }

  Future<void> toggleTheme() => setDarkMode(!isDark);

  Future<void> setDarkMode(bool dark) async {
    final next = dark ? ThemeMode.dark : ThemeMode.light;
    if (value != next) {
      value = next;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefKey, dark ? 'dark' : 'light');
    } catch (_) {
      // Abaikan jika penyimpanan lokal tidak tersedia.
    }
  }
}

final QrThemeController qrThemeController = QrThemeController();

/// Definisi palet warna modern Orange, Black & Grey (flat & crisp, tanpa glow).
class QrAppPalette {
  static const Color primaryOrange = Color(0xFFF97316);
  static const Color primaryOrangeDeep = Color(0xFFEA580C);

  // Dark Theme
  static const Color darkOuterBackdrop = Color(0xFF060708);
  static const Color darkCanvas = Color(0xFF0B0C0E);
  static const Color darkSurface = Color(0xFF181A1F);
  static const Color darkElevated = Color(0xFF20232A);
  static const Color darkBorder = Color(0xFF2A2D35);
  static const Color darkTextPrimary = Color(0xFFF9FAFB);
  static const Color darkTextSecondary = Color(0xFF9CA3AF);

  // Light Theme
  static const Color lightOuterBackdrop = Color(0xFFE5E7EB);
  static const Color lightCanvas = Color(0xFFF3F4F6);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightElevated = Color(0xFFF9FAFB);
  static const Color lightBorder = Color(0xFFE5E7EB);
  static const Color lightTextPrimary = Color(0xFF111827);
  static const Color lightTextSecondary = Color(0xFF6B7280);

  static ThemeData buildLightTheme() {
    const colorScheme = ColorScheme.light(
      primary: primaryOrange,
      onPrimary: Colors.white,
      secondary: primaryOrangeDeep,
      onSecondary: Colors.white,
      surface: lightSurface,
      onSurface: lightTextPrimary,
      onSurfaceVariant: lightTextSecondary,
      outline: lightBorder,
      surfaceContainerHighest: lightElevated,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: lightCanvas,
      canvasColor: lightSurface,
      dividerColor: lightBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: lightSurface,
        foregroundColor: lightTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      textTheme: ThemeData.light().textTheme.apply(
            bodyColor: lightTextPrimary,
            displayColor: lightTextPrimary,
          ),
      dividerTheme: const DividerThemeData(
        color: lightBorder,
        thickness: 1,
        space: 1,
      ),
    );
  }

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

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: darkCanvas,
      canvasColor: darkSurface,
      dividerColor: darkBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkSurface,
        foregroundColor: darkTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      textTheme: ThemeData.dark().textTheme.apply(
            bodyColor: darkTextPrimary,
            displayColor: darkTextPrimary,
          ),
      dividerTheme: const DividerThemeData(
        color: darkBorder,
        thickness: 1,
        space: 1,
      ),
    );
  }
}

/// Pembungkus responsif mobile-first: menampilkan lebar penuh pada ponsel (`<= 480px`)
/// dan memusatkan kontainer selebar `480px` secara rapi ketika dibuka pada layar desktop/tablet.
class QrMobileViewport extends StatelessWidget {
  const QrMobileViewport({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        if (constraints.maxWidth <= 480) {
          return child;
        }

        return ColoredBox(
          color: isDark
              ? QrAppPalette.darkOuterBackdrop
              : QrAppPalette.lightOuterBackdrop,
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              decoration: BoxDecoration(
                color: theme.scaffoldBackgroundColor,
                border: Border.symmetric(
                  vertical: BorderSide(
                    color: theme.colorScheme.outline,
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
