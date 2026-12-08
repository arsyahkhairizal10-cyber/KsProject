import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'models/qr_models.dart';
import 'screens/qr_menu_screen.dart';
import 'theme/qr_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  await qrThemeController.loadSavedTheme();
  runApp(const QrClientWebApp());
}

/// Root aplikasi **Web QR Client (WBS 1.3.5)** untuk pemesanan dine-in pelanggan.
///
/// Mendukung rute multi-tenant `/order/:storeCode/:tableToken` dengan fallback
/// otomatis ke `Kopi Senja • KS-8821` dan `Meja 08`.
class QrClientWebApp extends StatelessWidget {
  const QrClientWebApp({
    super.key,
    this.initialRouteOverride,
  });

  final String? initialRouteOverride;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: qrThemeController,
      builder: (BuildContext context, ThemeMode mode, _) {
        return MaterialApp(
          title: 'Kitchen Synch — Pemesanan Meja',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: QrAppPalette.buildLightTheme(),
          darkTheme: QrAppPalette.buildDarkTheme(),
          initialRoute: initialRouteOverride,
          onGenerateRoute: (RouteSettings settings) {
            final session = QrTableSession.fromRoute(
              settings.name,
              fallbackUri: Uri.base,
            );
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (BuildContext context) => QrMenuScreen(session: session),
            );
          },
        );
      },
    );
  }
}
