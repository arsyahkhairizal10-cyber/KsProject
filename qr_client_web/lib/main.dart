import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'models/qr_models.dart';
import 'screens/qr_menu_screen.dart';
import 'services/qr_order_service.dart';
import 'theme/qr_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  runApp(const QrClientWebApp());
}

/// Root aplikasi **Web QR Client (WBS 1.3.5)** — Dark Mode Murni `#0B0C0E`.
///
/// Mengambil parameter `/order/:storeCode/:tableToken` atau query parameter
/// secara dinamis dari URL dan memvalidasinya langsung ke backend.
class QrClientWebApp extends StatelessWidget {
  const QrClientWebApp({
    super.key,
    this.initialRouteOverride,
    this.orderService,
  });

  final String? initialRouteOverride;
  final QrOrderService? orderService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KITCHEN SYNCH — QR Client',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: QrAppPalette.buildDarkTheme(),
      darkTheme: QrAppPalette.buildDarkTheme(),
      initialRoute: initialRouteOverride,
      onGenerateRoute: (RouteSettings settings) {
        final routeParams = QrRouteParams.fromRoute(
          settings.name,
          fallbackUri: initialRouteOverride != null ? null : Uri.base,
        );
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (BuildContext context) => QrMenuScreen(
            routeParams: routeParams,
            orderService: orderService,
          ),
        );
      },
    );
  }
}
