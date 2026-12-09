import 'package:flutter/material.dart';

import 'screens/pos_shell_screen.dart';
import 'theme/pos_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PosAdminApp());
}

class PosAdminApp extends StatelessWidget {
  const PosAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KITCHEN SYNCH — POS & Admin',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      theme: PosPalette.buildDarkTheme(),
      darkTheme: PosPalette.buildDarkTheme(),
      home: const PosShellScreen(),
    );
  }
}
