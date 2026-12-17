import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config/api_config.dart';
import 'screens/kds_splash_screen.dart';
import 'services/kds_api_service.dart';
import 'services/kds_socket_service.dart';

/// Pengelola tema Gelap (Black-Orange-Grey, default) & Terang (Grey-Orange)
/// yang tersimpan di [SharedPreferences].
class KdsThemeController extends ValueNotifier<ThemeMode> {
  KdsThemeController() : super(ThemeMode.dark);

  static const String themeModeKey = 'kds_theme_mode';

  bool get isDarkMode => value == ThemeMode.dark;

  /// Memuat preferensi tema terakhir dari penyimpanan lokal (default Dark).
  Future<void> loadSavedTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(themeModeKey);
      value = saved == 'light' ? ThemeMode.light : ThemeMode.dark;
    } catch (_) {
      value = ThemeMode.dark;
    }
  }

  /// Mengubah tema secara instan dan menyimpan pilihannya ke [SharedPreferences].
  Future<void> setDarkMode(bool dark) async {
    final nextMode = dark ? ThemeMode.dark : ThemeMode.light;
    if (value != nextMode) {
      value = nextMode;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(themeModeKey, dark ? 'dark' : 'light');
    } catch (_) {
      // Abaikan jika penyimpanan sementara tidak tersedia.
    }
  }
}

/// Instance global pengelola tema aplikasi KDS.
final KdsThemeController kdsThemeController = KdsThemeController();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Muat tema terakhir & konfigurasi server/sesi sebelum aplikasi dirender.
  await kdsThemeController.loadSavedTheme();
  await ApiConfig.loadSavedConfig();

  // Kunci orientasi layar khusus Tablet Landscape pada platform mobile/tablet.
  // Pada Web/Chrome dilewati agar tidak memicu error atau layar blank.
  if (!kIsWeb) {
    try {
      await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      SystemChrome.setSystemUIOverlayStyle(
        SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: kdsThemeController.isDarkMode
              ? Brightness.light
              : Brightness.dark,
          statusBarBrightness: kdsThemeController.isDarkMode
              ? Brightness.dark
              : Brightness.light,
        ),
      );
    } catch (_) {
      // Abaikan jika platform tidak mendukung pengaturan orientasi sistem.
    }
  }

  runApp(const KdsKitchenApp());
}

/// Root widget Aplikasi Tablet KDS Dapur (Kitchen Synch — WBS 1.3.4)
/// dengan palet warna modern Orange, Black & Grey (flat & crisp, tanpa glow).
class KdsKitchenApp extends StatelessWidget {
  const KdsKitchenApp({
    super.key,
    this.splashDuration = const Duration(milliseconds: 1600),
    this.apiService,
    this.socketService,
  });

  final Duration splashDuration;
  final KdsApiService? apiService;
  final KdsSocketService? socketService;

  // Palet Dark Theme — Black, Charcoal Grey & Orange (Default)
  static const Color darkBackground = Color(0xFF0B0C0E);
  static const Color darkSidebar = Color(0xFF121316);
  static const Color darkCard = Color(0xFF181A1F);
  static const Color darkCardHeader = Color(0xFF20232A);
  static const Color darkBorder = Color(0xFF2A2D35);
  static const Color darkTextPrimary = Color(0xFFF9FAFB);
  static const Color darkTextSecondary = Color(0xFF9CA3AF);

  // Palet Light Theme — Clean Grey, White & Orange
  static const Color lightBackground = Color(0xFFF3F4F6);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightCardHeader = Color(0xFFF9FAFB);
  static const Color lightBorder = Color(0xFFE5E7EB);
  static const Color lightTextPrimary = Color(0xFF111827);
  static const Color lightTextSecondary = Color(0xFF6B7280);

  // Aksen utama Oranye KITCHEN SYNCH
  static const Color primaryOrange = Color(0xFFF97316);
  static const Color primaryOrangeDeep = Color(0xFFEA580C);

  static ThemeData _buildLightTheme() {
    const colorScheme = ColorScheme.light(
      primary: primaryOrange,
      onPrimary: Colors.white,
      secondary: primaryOrangeDeep,
      onSecondary: Colors.white,
      surface: lightCard,
      onSurface: lightTextPrimary,
      onSurfaceVariant: lightTextSecondary,
      outline: lightBorder,
      surfaceContainerHighest: lightCardHeader,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: lightBackground,
      canvasColor: lightCard,
      dividerColor: lightBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: lightCard,
        foregroundColor: lightTextPrimary,
        elevation: 0,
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

  static ThemeData _buildDarkTheme() {
    const colorScheme = ColorScheme.dark(
      primary: primaryOrange,
      onPrimary: Colors.white,
      secondary: primaryOrangeDeep,
      onSecondary: Colors.white,
      surface: darkCard,
      onSurface: darkTextPrimary,
      onSurfaceVariant: darkTextSecondary,
      outline: darkBorder,
      surfaceContainerHighest: darkCardHeader,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: darkBackground,
      canvasColor: darkCard,
      dividerColor: darkBorder,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkCard,
        foregroundColor: darkTextPrimary,
        elevation: 0,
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

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: kdsThemeController,
      builder: (BuildContext context, ThemeMode mode, _) {
        return MaterialApp(
          title: 'Kitchen Synch — KDS Dapur',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: _buildLightTheme(),
          darkTheme: _buildDarkTheme(),
          home: KdsSplashScreen(
            splashDuration: splashDuration,
            apiService: apiService,
            socketService: socketService,
          ),
        );
      },
    );
  }
}
