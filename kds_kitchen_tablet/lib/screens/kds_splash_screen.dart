import 'package:flutter/material.dart';

import '../config/api_config.dart';
import '../services/kds_api_service.dart';
import '../services/kds_socket_service.dart';
import 'kds_login_screen.dart';

/// Splash Screen profesional KDS Dapur dengan animasi logo usaha
/// (`assets/images/logo_kitchen_synch.png`), lalu mengarahkan ke [KdsLoginScreen]:
/// - Jika belum ada perusahaan tertaut -> tampil Registrasi / Login SaaS
/// - Jika perusahaan sudah tertaut -> cukup masukkan PIN 4 digit koki untuk masuk KDS
class KdsSplashScreen extends StatefulWidget {
  const KdsSplashScreen({
    super.key,
    this.splashDuration = const Duration(milliseconds: 1600),
    this.apiService,
    this.socketService,
  });

  final Duration splashDuration;
  final KdsApiService? apiService;
  final KdsSocketService? socketService;

  @override
  State<KdsSplashScreen> createState() => _KdsSplashScreenState();
}

class _KdsSplashScreenState extends State<KdsSplashScreen>
    with SingleTickerProviderStateMixin {
  static const Color _bgDark = Color(0xFF0B0C0E);
  static const Color _surfaceDark = Color(0xFF181A1F);
  static const Color _borderDark = Color(0xFF2A2D35);
  static const Color _primaryOrange = Color(0xFFF97316);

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
    await Future.wait<dynamic>(<Future<dynamic>>[
      ApiConfig.loadSavedConfig(),
      Future<void>.delayed(widget.splashDuration),
    ]);
    if (!mounted) return;

    // KdsLoginScreen otomatis menampilkan layar PIN 4 digit jika outlet sudah
    // tertaut, atau layar Registrasi/Login jika perangkat belum ditautkan.
    final nextScreen = KdsLoginScreen(
      apiService: widget.apiService,
      socketService: widget.socketService,
    );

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
      backgroundColor: _bgDark,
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
                      color: _surfaceDark,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: _borderDark, width: 1.5),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        'assets/images/logo_kitchen_synch.png',
                        key: const ValueKey<String>('kds_splash_logo'),
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Container(
                          decoration: BoxDecoration(
                            color: _primaryOrange,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.soup_kitchen_rounded,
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
                      color: Color(0xFFF9FAFB),
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Cloud Kitchen Display System (KDS)',
                    style: TextStyle(
                      color: Color(0xFF9CA3AF),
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
                        backgroundColor: _surfaceDark,
                        color: _primaryOrange,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Mempersiapkan layar antrean dapur...',
                    style: TextStyle(
                      color: Color(0xFF6B7280),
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
