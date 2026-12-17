import 'package:flutter/material.dart';

import '../services/pos_api_service.dart';
import '../services/pos_session_store.dart';
import '../theme/pos_theme.dart';
import 'pos_auth_screen.dart';
import 'pos_pin_lock_screen.dart';

/// Splash Screen profesional dengan logo usaha (`assets/images/logo_usaha.png`),
/// mengecek sesi perusahaan tersimpan di perangkat lalu mengarahkan ke:
/// - [PosAuthScreen] (registrasi/login bisnis baru) jika belum ada perusahaan tertaut
/// - [PosPinLockScreen] jika perusahaan sudah tertaut (cukup masukkan PIN 4 digit)
class PosSplashScreen extends StatefulWidget {
  const PosSplashScreen({
    super.key,
    this.splashDuration = const Duration(milliseconds: 1600),
    this.apiService,
  });

  final Duration splashDuration;
  final PosApiService? apiService;

  @override
  State<PosSplashScreen> createState() => _PosSplashScreenState();
}

class _PosSplashScreenState extends State<PosSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.easeOut);
    _scaleAnim = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic),
    );
    _animCtrl.forward();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      PosSessionStore.load(),
      Future<void>.delayed(widget.splashDuration),
    ]);
    if (!mounted) return;

    final saved = results[0] as PosSavedState;
    final Widget nextScreen;
    if (saved.session == null) {
      nextScreen = PosAuthScreen(
        initialBaseUrl: saved.baseUrl,
        apiService: widget.apiService,
      );
    } else {
      // Perusahaan sudah tertaut -> saat buka aplikasi cukup masukkan PIN 4 digit
      nextScreen = PosPinLockScreen(
        session: saved.session!,
        baseUrl: saved.baseUrl,
        apiService: widget.apiService,
      );
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => nextScreen,
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PosPalette.canvas,
      body: SafeArea(
        child: Center(
          child: FadeTransition(
            opacity: _fadeAnim,
            child: ScaleTransition(
              scale: _scaleAnim,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 112,
                    height: 112,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: PosPalette.surface,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: PosPalette.border, width: 1.5),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        'assets/images/logo_usaha.png',
                        key: const ValueKey<String>('pos_splash_logo'),
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Container(
                          decoration: BoxDecoration(
                            color: PosPalette.orange,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.restaurant_rounded,
                            color: Color(0xFF0B0C0E),
                            size: 46,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'KITCHEN SYNCH',
                    style: TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Cloud POS & Kitchen Operating System',
                    style: TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: 180,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: const LinearProgressIndicator(
                        minHeight: 3,
                        backgroundColor: PosPalette.surface,
                        color: PosPalette.orange,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Mempersiapkan sistem outlet...',
                    style: TextStyle(
                      color: PosPalette.textMuted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
