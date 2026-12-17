import 'package:flutter/material.dart';

import 'screens/pos_splash_screen.dart';
import 'services/pos_api_service.dart';
import 'theme/pos_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PosAdminApp());
}

class PosAdminApp extends StatelessWidget {
  const PosAdminApp({
    super.key,
    this.splashDuration = const Duration(milliseconds: 1600),
    this.apiService,
  });

  final Duration splashDuration;
  final PosApiService? apiService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KITCHEN SYNCH — Cloud POS & Admin',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: PosPalette.buildDarkTheme(),
      darkTheme: PosPalette.buildDarkTheme(),
      home: PosSplashScreen(
        splashDuration: splashDuration,
        apiService: apiService,
      ),
    );
  }
}
