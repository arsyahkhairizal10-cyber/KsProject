import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api_service.dart';
import '../services/pos_session_store.dart';
import '../theme/pos_theme.dart';
import 'pos_auth_screen.dart';
import 'pos_shell_screen.dart';

/// Layar Kunci Shift PIN 4 Digit (seperti Loyverse / Accurate POS).
/// Menjaga tautan perusahaan tetap aktif di perangkat sementara kasir berganti shift.
class PosPinLockScreen extends StatefulWidget {
  const PosPinLockScreen({
    super.key,
    required this.session,
    required this.baseUrl,
    this.apiService,
  });

  final PosOutletSession session;
  final String baseUrl;
  final PosApiService? apiService;

  @override
  State<PosPinLockScreen> createState() => _PosPinLockScreenState();
}

class _PosPinLockScreenState extends State<PosPinLockScreen> {
  String _pin = '';
  bool _isVerifying = false;
  String? _errorMsg;

  void _appendDigit(String d) {
    if (_isVerifying || _pin.length >= 4) return;
    setState(() {
      _pin += d;
      _errorMsg = null;
    });
    if (_pin.length == 4) {
      _verifyPin();
    }
  }

  void _backspace() {
    if (_isVerifying || _pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _errorMsg = null;
    });
  }

  Future<void> _verifyPin() async {
    setState(() {
      _isVerifying = true;
      _errorMsg = null;
    });

    final api = widget.apiService ?? PosApiService(baseUrl: widget.baseUrl);
    try {
      final verified = await api.deviceLogin(
        storeCodeOrEmail: widget.session.storeCode,
        pin: _pin,
      );
      if (verified == null || verified.tenantId.isEmpty) {
        throw Exception('PIN tidak dikenali untuk outlet ini.');
      }

      await PosSessionStore.saveSession(
        verified,
        baseUrl: widget.baseUrl,
        isPinLocked: false,
      );

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PosShellScreen(
            apiService:
                widget.apiService ?? PosApiService(baseUrl: widget.baseUrl),
            session: verified,
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _pin = '';
        _errorMsg = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (widget.apiService == null) {
        api.dispose();
      }
      if (mounted) {
        setState(() => _isVerifying = false);
      }
    }
  }

  Future<void> _switchCompanyAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: const Text(
          'Keluar dari Akun Bisnis?',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: Text(
          'Tautan perangkat untuk "${widget.session.outletName}" (${widget.session.storeCode}) akan dilepas agar Anda dapat masuk atau mendaftarkan perusahaan lain.',
          style: const TextStyle(color: PosPalette.textSecondary, fontSize: 13),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.redSolid,
              foregroundColor: Colors.white,
            ),
            child: const Text('Keluar Bisnis'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await PosSessionStore.clearCompanySession();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PosAuthScreen(
          initialBaseUrl: widget.baseUrl,
          apiService: widget.apiService,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PosPalette.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              width: 390,
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: PosPalette.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: PosPalette.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/images/logo_usaha.png',
                      width: 52,
                      height: 52,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: PosPalette.orange,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.restaurant_rounded,
                          color: Color(0xFF0B0C0E),
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    widget.session.outletName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: PosPalette.elevated,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: PosPalette.border),
                    ),
                    child: Text(
                      'Kode Toko: ${widget.session.storeCode}',
                      style: const TextStyle(
                        color: PosPalette.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Masukkan 4 Digit PIN Staf untuk Masuk POS',
                    style: TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 4 PIN Dots
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List<Widget>.generate(4, (idx) {
                      final filled = idx < _pin.length;
                      return Container(
                        width: 16,
                        height: 16,
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled
                              ? PosPalette.orange
                              : PosPalette.canvas,
                          border: Border.all(
                            color: filled
                                ? PosPalette.orange
                                : PosPalette.border,
                            width: 1.5,
                          ),
                        ),
                      );
                    }),
                  ),

                  if (_errorMsg != null) ...<Widget>[
                    const SizedBox(height: 14),
                    Text(
                      _errorMsg!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFFCA5A5),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // Numeric Keypad
                  if (_isVerifying)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: CircularProgressIndicator(
                        color: PosPalette.orange,
                      ),
                    )
                  else
                    Column(
                      children: <Widget>[
                        _buildKeyRow(<String>['1', '2', '3']),
                        const SizedBox(height: 10),
                        _buildKeyRow(<String>['4', '5', '6']),
                        const SizedBox(height: 10),
                        _buildKeyRow(<String>['7', '8', '9']),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            const SizedBox(width: 78, height: 52),
                            const SizedBox(width: 12),
                            _buildDigitButton('0'),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 78,
                              height: 52,
                              child: OutlinedButton(
                                onPressed: _backspace,
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: PosPalette.canvas,
                                  side: const BorderSide(
                                    color: PosPalette.border,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.backspace_outlined,
                                  size: 20,
                                  color: PosPalette.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),

                  const SizedBox(height: 20),
                  const Divider(color: PosPalette.divider, height: 1),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: _switchCompanyAccount,
                    icon: const Icon(
                      Icons.swap_horiz_rounded,
                      size: 16,
                      color: PosPalette.textSecondary,
                    ),
                    label: const Text(
                      'Keluar Akun Perusahaan / Ganti Bisnis',
                      style: TextStyle(
                        color: PosPalette.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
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

  Widget _buildKeyRow(List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        _buildDigitButton(digits[0]),
        const SizedBox(width: 12),
        _buildDigitButton(digits[1]),
        const SizedBox(width: 12),
        _buildDigitButton(digits[2]),
      ],
    );
  }

  Widget _buildDigitButton(String d) {
    return SizedBox(
      width: 78,
      height: 52,
      child: OutlinedButton(
        key: ValueKey<String>('pin_key_$d'),
        onPressed: () => _appendDigit(d),
        style: OutlinedButton.styleFrom(
          backgroundColor: PosPalette.canvas,
          foregroundColor: PosPalette.textPrimary,
          side: const BorderSide(color: PosPalette.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Text(
          d,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
