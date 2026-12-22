import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/kds_models.dart';
import '../services/kds_api_service.dart';
import '../services/kds_socket_service.dart';
import 'kds_board_screen.dart';

/// Kunci penyimpanan lokal Device Binding pada [SharedPreferences].
class KdsDeviceBindingKeys {
  static const String tenantId = ApiConfig.prefTenantId;
  static const String storeCode = ApiConfig.prefStoreCode;
  static const String cafeName = 'cafe_name';
  static const String cafeEmail = 'cafe_email';
  static const String cafeAddress = 'cafe_address';
  static const String defaultStation = 'default_station';
  static const String chefPin = 'chef_pin';
  static const String pinLocked = 'kds_pin_locked';

  /// Menyimpan status kunci shift PIN pada perangkat KDS.
  static Future<void> setPinLocked(bool locked) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(pinLocked, locked);
  }

  /// Menghapus seluruh data tautan outlet & sesi token dari [SharedPreferences]
  /// tanpa menghapus preferensi tema tampilan.
  static Future<void> clearOutletBinding() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(tenantId);
    await prefs.remove(storeCode);
    await prefs.remove(cafeName);
    await prefs.remove(cafeEmail);
    await prefs.remove(cafeAddress);
    await prefs.remove(defaultStation);
    await prefs.remove(chefPin);
    await prefs.remove(pinLocked);
    await ApiConfig.clearAuthSession();
  }
}

enum _KdsAuthTab { register, emailLogin, devicePairing }

class _KdsStationPreset {
  const _KdsStationPreset({
    required this.code,
    required this.name,
    required this.avgPrepMinutes,
  });

  final String code;
  final String name;
  final int avgPrepMinutes;
}

/// Gerbang Autentikasi Multi-Tenant SaaS & Kunci Shift PIN untuk KDS Dapur.
///
/// - Jika perangkat belum ditautkan: menampilkan layar 2 kolom profesional dengan
///   3 mode autentikasi (**Daftar Bisnis Baru**, **Masuk Akun Email/Password**,
///   dan **Pairing KDS via Kode Toko + PIN 4 Digit**).
/// - Jika perangkat sudah ditautkan ke perusahaan: menampilkan layar **Kunci Shift
///   PIN 4 Digit Koki** (seperti Loyverse / Accurate POS) beserta opsi Ganti Bisnis.
class KdsLoginScreen extends StatefulWidget {
  const KdsLoginScreen({
    super.key,
    this.apiService,
    this.socketService,
  });

  final KdsApiService? apiService;
  final KdsSocketService? socketService;

  @override
  State<KdsLoginScreen> createState() => _KdsLoginScreenState();
}

class _KdsLoginScreenState extends State<KdsLoginScreen> {
  static const Color _bgDark = Color(0xFF0B0C0E);
  static const Color _railBg = Color(0xFF121418);
  static const Color _surface = Color(0xFF181A1F);
  static const Color _elevated = Color(0xFF20232A);
  static const Color _border = Color(0xFF2A2D35);
  static const Color _divider = Color(0xFF23262E);
  static const Color _orange = Color(0xFFF97316);
  static const Color _orangeSoftBg = Color(0xFF2B180B);
  static const Color _orangeBorder = Color(0x99F97316);
  static const Color _textPrimary = Color(0xFFF9FAFB);
  static const Color _textSecondary = Color(0xFF9CA3AF);
  static const Color _textMuted = Color(0xFF6B7280);
  static const Color _green = Color(0xFF22C55E);
  static const Color _greenBg = Color(0xFF11261B);
  static const Color _greenBorder = Color(0x6622C55E);
  static const Color _redSolid = Color(0xFFEF4444);
  static const Color _redBg = Color(0xFF3F1518);
  static const Color _redText = Color(0xFFFCA5A5);

  static const List<String> _businessTypes = <String>[
    'Kafe & Coffee Shop',
    'Restoran / Rumah Makan',
    'Fast Food / QSR',
    'Bakery & Pastry',
    'Cloud Kitchen',
    'Food Court / Kedai',
  ];

  static const List<_KdsStationPreset> _stationPresets = <_KdsStationPreset>[
    _KdsStationPreset(
      code: 'ST-01',
      name: 'Dapur Utama / Wok',
      avgPrepMinutes: 8,
    ),
    _KdsStationPreset(
      code: 'ST-02',
      name: 'Panggangan / Grill',
      avgPrepMinutes: 12,
    ),
    _KdsStationPreset(
      code: 'ST-03',
      name: 'Pastry & Camilan',
      avgPrepMinutes: 6,
    ),
  ];

  late final KdsApiService _apiService;
  late final bool _ownsApiService;

  bool _isLoadingBinding = true;
  bool _isSubmitting = false;
  String? _errorMsg;

  // Status Device Binding (untuk Mode Kunci Shift PIN)
  String? _boundTenantId;
  String? _boundStoreCode;
  String? _boundCafeName;
  String _boundCafeEmail = '';
  String _boundCafeAddress = '';
  String _boundDefaultStation = 'ALL';
  String _boundChefPin = '';

  String _enteredQuickPin = '';
  String? _quickPinError;

  // Mode Auth SaaS (saat perangkat belum tertaut)
  _KdsAuthTab _activeTab = _KdsAuthTab.register;
  int _registerStep = 0;

  // Registrasi Langkah 1
  final TextEditingController _regOutletNameCtrl = TextEditingController();
  final TextEditingController _regCityCtrl = TextEditingController();
  final TextEditingController _regPhoneCtrl = TextEditingController();
  final TextEditingController _regAddressCtrl = TextEditingController();
  String _regBusinessType = _businessTypes.first;

  // Registrasi Langkah 2
  final TextEditingController _regOwnerNameCtrl = TextEditingController();
  final TextEditingController _regEmailCtrl = TextEditingController();
  final TextEditingController _regPasswordCtrl = TextEditingController();
  final TextEditingController _regConfirmPasswordCtrl = TextEditingController();
  final TextEditingController _regPinCtrl = TextEditingController();
  bool _obscureRegPass = true;
  bool _obscureRegConfirm = true;
  final Set<String> _selectedStationCodes = <String>{'ST-01', 'ST-02', 'ST-03'};
  int _initialTableCount = 4;

  // Login Akun (Email + Password)
  final TextEditingController _loginEmailCtrl = TextEditingController();
  final TextEditingController _loginPasswordCtrl = TextEditingController();
  bool _obscureLoginPass = true;

  // Pairing KDS (Kode Toko + PIN 4 Digit)
  final TextEditingController _pairStoreCtrl = TextEditingController();
  final TextEditingController _pairPinCtrl = TextEditingController();

  bool get _isDeviceBound =>
      _boundStoreCode != null &&
      _boundStoreCode!.trim().isNotEmpty &&
      _boundCafeName != null &&
      _boundCafeName!.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _ownsApiService = widget.apiService == null;
    _apiService = widget.apiService ?? KdsApiService();
    _loadSavedDeviceBinding();
  }

  @override
  void dispose() {
    if (_ownsApiService) {
      _apiService.dispose();
    }
    _regOutletNameCtrl.dispose();
    _regCityCtrl.dispose();
    _regPhoneCtrl.dispose();
    _regAddressCtrl.dispose();
    _regOwnerNameCtrl.dispose();
    _regEmailCtrl.dispose();
    _regPasswordCtrl.dispose();
    _regConfirmPasswordCtrl.dispose();
    _regPinCtrl.dispose();
    _loginEmailCtrl.dispose();
    _loginPasswordCtrl.dispose();
    _pairStoreCtrl.dispose();
    _pairPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSavedDeviceBinding() async {
    final prefs = await SharedPreferences.getInstance();
    final savedTenantId = prefs.getString(KdsDeviceBindingKeys.tenantId);
    final savedStoreCode = prefs.getString(KdsDeviceBindingKeys.storeCode);
    final savedCafeName = prefs.getString(KdsDeviceBindingKeys.cafeName);
    final savedEmail = prefs.getString(KdsDeviceBindingKeys.cafeEmail);
    final savedAddress = prefs.getString(KdsDeviceBindingKeys.cafeAddress);
    final savedStation =
        prefs.getString(KdsDeviceBindingKeys.defaultStation) ?? 'ALL';
    final savedPin = prefs.getString(KdsDeviceBindingKeys.chefPin) ?? '';

    if (!mounted) return;
    setState(() {
      _boundTenantId = savedTenantId;
      _boundStoreCode = savedStoreCode;
      _boundCafeName = savedCafeName;
      _boundCafeEmail = savedEmail ?? '';
      _boundCafeAddress = savedAddress ?? '';
      _boundDefaultStation = savedStation;
      _boundChefPin = savedPin;
      _isLoadingBinding = false;
    });
  }

  Future<void> _saveBindingAndEnter(
    OutletActivationResult result, {
    String? chefPin,
  }) async {
    await ApiConfig.saveAuthSession(
      token: result.token,
      tenantId: result.tenantId,
      storeCode: result.storeCode,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(KdsDeviceBindingKeys.cafeName, result.cafeName);
    await prefs.setString(KdsDeviceBindingKeys.cafeEmail, result.cafeEmail);
    await prefs.setString(KdsDeviceBindingKeys.cafeAddress, result.cafeAddress);
    await prefs.setString(KdsDeviceBindingKeys.defaultStation, 'ALL');
    if (chefPin != null && chefPin.length == 4) {
      await prefs.setString(KdsDeviceBindingKeys.chefPin, chefPin);
    }
    await prefs.setBool(KdsDeviceBindingKeys.pinLocked, false);

    if (!mounted) return;
    await _navigateToBoard(
      tenantId: result.tenantId,
      cafeName: result.cafeName,
      storeCode: result.storeCode,
      cafeEmail: result.cafeEmail,
      cafeAddress: result.cafeAddress,
      stationCode: 'ALL',
    );
  }

  Future<void> _navigateToBoard({
    required String tenantId,
    required String cafeName,
    required String storeCode,
    required String cafeEmail,
    required String cafeAddress,
    required String stationCode,
  }) async {
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => KdsBoardScreen(
          apiService: widget.apiService,
          socketService: widget.socketService,
          tenantId: tenantId,
          cafeName: cafeName,
          storeCode: storeCode,
          cafeEmail: cafeEmail,
          cafeAddress: cafeAddress,
          initialStationCode: stationCode,
        ),
      ),
    );
  }

  void _switchTab(_KdsAuthTab tab) {
    setState(() {
      _activeTab = tab;
      _errorMsg = null;
    });
  }

  void _goToRegisterStep2() {
    if (_regOutletNameCtrl.text.trim().length < 2) {
      setState(() => _errorMsg = 'Nama usaha / perusahaan wajib diisi.');
      return;
    }
    if (_regCityCtrl.text.trim().isEmpty) {
      setState(() => _errorMsg = 'Kota lokasi outlet wajib diisi.');
      return;
    }
    if (_regPhoneCtrl.text.trim().length < 8) {
      setState(
        () => _errorMsg = 'Nomor telepon / WhatsApp usaha minimal 8 digit.',
      );
      return;
    }
    setState(() {
      _errorMsg = null;
      _registerStep = 1;
    });
  }

  Future<void> _submitRegister() async {
    final ownerName = _regOwnerNameCtrl.text.trim();
    final email = _regEmailCtrl.text.trim();
    final password = _regPasswordCtrl.text;
    final confirmPassword = _regConfirmPasswordCtrl.text;
    final pin = _regPinCtrl.text.trim();

    if (ownerName.isEmpty) {
      setState(() => _errorMsg = 'Nama lengkap pemilik usaha wajib diisi.');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _errorMsg = 'Format alamat email bisnis tidak valid.');
      return;
    }
    if (password.length < 6) {
      setState(() => _errorMsg = 'Password minimal 6 karakter.');
      return;
    }
    if (password != confirmPassword) {
      setState(() => _errorMsg = 'Konfirmasi password tidak sama.');
      return;
    }
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      setState(() => _errorMsg = 'PIN Koki/Owner wajib tepat 4 digit angka.');
      return;
    }
    if (_selectedStationCodes.isEmpty) {
      setState(() => _errorMsg = 'Pilih minimal 1 stasiun dapur awal.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMsg = null;
    });

    try {
      final stationsPayload = _stationPresets
          .where((p) => _selectedStationCodes.contains(p.code))
          .map(
            (p) => <String, dynamic>{
              'code': p.code,
              'name': p.name,
              'avg_prep_minutes': p.avgPrepMinutes,
            },
          )
          .toList();

      final result = await _apiService.registerBusiness(
        outletName: _regOutletNameCtrl.text.trim(),
        businessType: _regBusinessType,
        ownerName: ownerName,
        email: email,
        password: password,
        phone: _regPhoneCtrl.text.trim(),
        city: _regCityCtrl.text.trim(),
        address: _regAddressCtrl.text.trim(),
        pinCode: pin,
        stations: stationsPayload,
        initialTableCount: _initialTableCount,
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showRegistrationSuccessDialog(result);
      if (!mounted) return;
      await _saveBindingAndEnter(result, chefPin: pin);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _errorMsg = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _submitEmailLogin() async {
    final email = _loginEmailCtrl.text.trim();
    final password = _loginPasswordCtrl.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _errorMsg = 'Email bisnis dan password wajib diisi.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMsg = null;
    });

    try {
      final result = await _apiService.loginBusiness(
        email: email,
        password: password,
      );
      if (!mounted) return;
      await _saveBindingAndEnter(result);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _errorMsg = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _submitDevicePairing() async {
    final store = _pairStoreCtrl.text.trim();
    final pin = _pairPinCtrl.text.trim();

    if (store.isEmpty || !RegExp(r'^\d{4}$').hasMatch(pin)) {
      setState(
        () => _errorMsg = 'Masukkan Kode Toko / Email Outlet dan 4 digit PIN.',
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMsg = null;
    });

    try {
      final result = await _apiService.activateOutlet(store, pin);
      if (!mounted) return;
      await _saveBindingAndEnter(result, chefPin: pin);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _errorMsg = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _showRegistrationSuccessDialog(
    OutletActivationResult result,
  ) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _border),
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: _greenBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: _greenBorder),
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: _green,
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Bisnis Berhasil Terdaftar!',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${result.cafeName} siap menerima antrean pesanan real-time di layar KDS.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: _textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _bgDark,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _orangeBorder),
                ),
                child: Column(
                  children: <Widget>[
                    const Text(
                      'KODE TOKO UNIK (PAIRING POS & KDS)',
                      style: TextStyle(
                        color: _textSecondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          result.storeCode,
                          key: const ValueKey<String>('kds_registered_code'),
                          style: const TextStyle(
                            color: _orange,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Salin Kode Toko',
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: result.storeCode),
                            );
                          },
                          icon: const Icon(
                            Icons.copy_rounded,
                            size: 18,
                            color: _textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Gunakan Kode Toko & email ini juga untuk login di aplikasi POS Kasir dan Web QR Meja pelanggan.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _textSecondary, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _orange,
                    foregroundColor: _bgDark,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Buka Papan Antrean KDS →',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editServerUrl() async {
    final ctrl = TextEditingController(text: ApiConfig.socketUrl);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: _border),
        ),
        title: const Text(
          'Pengaturan Server Cloud / Backend',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'URL backend cloud sudah terhubung otomatis. Ubah hanya jika ingin memakai server lain.',
              style: TextStyle(color: _textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              style: const TextStyle(color: _textPrimary, fontSize: 13),
              decoration: _fieldDecoration(
                'https://ksproject-production.up.railway.app',
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: _orange,
              foregroundColor: _bgDark,
            ),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null && saved.isNotEmpty && mounted) {
      final clean =
          saved.endsWith('/') ? saved.substring(0, saved.length - 1) : saved;
      final apiUrl = clean.endsWith('/api') ? clean : '$clean/api';
      final socketUrl =
          clean.endsWith('/api') ? clean.substring(0, clean.length - 4) : clean;
      await ApiConfig.saveServerUrls(baseUrl: apiUrl, socketUrl: socketUrl);
      setState(() {});
    }
  }

  // === Handlers Mode Kunci Shift PIN 4 Digit ===
  void _handleKeypadDigit(String digit) {
    if (_isSubmitting || _enteredQuickPin.length >= 4) return;
    final nextPin = '$_enteredQuickPin$digit';
    setState(() {
      _enteredQuickPin = nextPin;
      _quickPinError = null;
    });
    if (nextPin.length == 4) {
      _verifyQuickPin(nextPin);
    }
  }

  void _handleKeypadBackspace() {
    if (_isSubmitting || _enteredQuickPin.isEmpty) return;
    setState(() {
      _enteredQuickPin =
          _enteredQuickPin.substring(0, _enteredQuickPin.length - 1);
      _quickPinError = null;
    });
  }

  Future<void> _verifyQuickPin(String pin) async {
    setState(() {
      _isSubmitting = true;
      _quickPinError = null;
    });

    final boundCode = _boundStoreCode ?? '';
    if (_apiService.enableNetwork) {
      try {
        final verified = await _apiService.activateOutlet(boundCode, pin);
        if (!mounted) return;
        await _saveBindingAndEnter(verified, chefPin: pin);
        return;
      } catch (err) {
        if (!mounted) return;
        setState(() {
          _enteredQuickPin = '';
          _isSubmitting = false;
          _quickPinError = err.toString().replaceFirst('Exception: ', '');
        });
        return;
      }
    }

    // Fallback offline untuk unit test tanpa jaringan
    final isValid = _boundChefPin.length == 4 && pin == _boundChefPin;
    if (!isValid) {
      setState(() {
        _enteredQuickPin = '';
        _isSubmitting = false;
        _quickPinError = 'PIN tidak valid. Silakan periksa kembali.';
      });
      return;
    }

    await KdsDeviceBindingKeys.setPinLocked(false);
    if (!mounted) return;
    await _navigateToBoard(
      tenantId: _boundTenantId ??
          ApiConfig.tenantId ??
          (boundCode.isNotEmpty ? 'tenant-${boundCode.toLowerCase()}' : ''),
      cafeName: _boundCafeName ?? '',
      storeCode: boundCode,
      cafeEmail: _boundCafeEmail,
      cafeAddress: _boundCafeAddress,
      stationCode: _boundDefaultStation,
    );
  }

  Future<void> _switchCompanyAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: _border),
        ),
        title: const Text(
          'Keluar dari Akun Bisnis?',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'Tautan tablet KDS untuk "${_boundCafeName ?? ''}" (${_boundStoreCode ?? ''}) akan dilepas agar Anda dapat menautkan perusahaan lain.',
          style: const TextStyle(color: _textSecondary, fontSize: 13),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: _redSolid,
              foregroundColor: Colors.white,
            ),
            child: const Text('Keluar Bisnis'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await KdsDeviceBindingKeys.clearOutletBinding();
    if (!mounted) return;
    setState(() {
      _boundTenantId = null;
      _boundStoreCode = null;
      _boundCafeName = null;
      _boundCafeEmail = '';
      _boundCafeAddress = '';
      _boundChefPin = '';
      _enteredQuickPin = '';
      _quickPinError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingBinding) {
      return const Scaffold(
        backgroundColor: _bgDark,
        body: Center(child: CircularProgressIndicator(color: _orange)),
      );
    }

    if (_isDeviceBound) {
      return _buildPinLockView();
    }

    final maxCardWidth = _activeTab == _KdsAuthTab.register ? 680.0 : 500.0;
    return Scaffold(
      backgroundColor: _bgDark,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            // Top Minimal Executive Header
            Container(
              height: 64,
              padding: const EdgeInsets.symmetric(horizontal: 28),
              decoration: const BoxDecoration(
                color: _railBg,
                border: Border(bottom: BorderSide(color: _border)),
              ),
              child: Row(
                children: <Widget>[
                  _buildLogoBadge(size: 38),
                  const SizedBox(width: 12),
                  const Text(
                    'KITCHEN SYNCH',
                    style: TextStyle(
                      color: _textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.0,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: _orangeSoftBg,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: _orangeBorder),
                    ),
                    child: const Text(
                      'KDS DAPUR',
                      style: TextStyle(
                        color: _orange,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: _editServerUrl,
                    tooltip: 'Alamat Server (${ApiConfig.socketUrl})',
                    icon: const Icon(
                      Icons.settings_ethernet_rounded,
                      size: 20,
                      color: _textSecondary,
                    ),
                  ),
                ],
              ),
            ),

            // Full-Screen Centered Auth Card
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 28,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxCardWidth),
                    child: _buildAuthCard(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPinLockView() {
    return Scaffold(
      backgroundColor: _bgDark,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              width: 390,
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: _surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _buildLogoBadge(size: 52),
                  const SizedBox(height: 14),
                  Text(
                    _boundCafeName ?? '',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _textPrimary,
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
                      color: _elevated,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: _border),
                    ),
                    child: Text(
                      'Kode Toko: ${_boundStoreCode ?? ""}',
                      style: const TextStyle(
                        color: _textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Masukkan PIN 4 Digit Koki untuk Masuk KDS',
                    style: TextStyle(color: _textSecondary, fontSize: 12.5),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List<Widget>.generate(4, (idx) {
                      final filled = idx < _enteredQuickPin.length;
                      return Container(
                        width: 16,
                        height: 16,
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled ? _orange : _bgDark,
                          border: Border.all(
                            color: filled ? _orange : _border,
                            width: 1.5,
                          ),
                        ),
                      );
                    }),
                  ),
                  if (_quickPinError != null) ...<Widget>[
                    const SizedBox(height: 14),
                    Text(
                      _quickPinError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _redText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  if (_isSubmitting)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: CircularProgressIndicator(color: _orange),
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
                                onPressed: _handleKeypadBackspace,
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: _bgDark,
                                  side: const BorderSide(color: _border),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: const Icon(
                                  Icons.backspace_outlined,
                                  size: 20,
                                  color: _textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  const SizedBox(height: 20),
                  const Divider(color: _divider, height: 1),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: _switchCompanyAccount,
                    icon: const Icon(
                      Icons.swap_horiz_rounded,
                      size: 16,
                      color: _textSecondary,
                    ),
                    label: const Text(
                      'Keluar Akun Perusahaan / Ganti Bisnis',
                      style: TextStyle(
                        color: _textSecondary,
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
        key: ValueKey<String>('kds_pin_key_$d'),
        onPressed: () => _handleKeypadDigit(d),
        style: OutlinedButton.styleFrom(
          backgroundColor: _bgDark,
          foregroundColor: _textPrimary,
          side: const BorderSide(color: _border),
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

  Widget _buildAuthCard() {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 3-Mode Auth Switcher
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: _bgDark,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: _border),
            ),
            child: Row(
              children: <Widget>[
                _buildTabPill(
                  tab: _KdsAuthTab.register,
                  label: 'Daftar Bisnis',
                  keyName: 'kds_tab_register',
                ),
                _buildTabPill(
                  tab: _KdsAuthTab.emailLogin,
                  label: 'Masuk Akun',
                  keyName: 'kds_tab_login',
                ),
                _buildTabPill(
                  tab: _KdsAuthTab.devicePairing,
                  label: 'Pairing KDS',
                  keyName: 'kds_tab_pairing',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          if (_activeTab == _KdsAuthTab.register) _buildRegisterForm(),
          if (_activeTab == _KdsAuthTab.emailLogin) _buildEmailLoginForm(),
          if (_activeTab == _KdsAuthTab.devicePairing) _buildPairingForm(),

          if (_errorMsg != null) ...<Widget>[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: _redBg,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: _redSolid),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.error_outline_rounded,
                    color: _redText,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMsg!,
                      style: const TextStyle(
                        color: _redText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTabPill({
    required _KdsAuthTab tab,
    required String label,
    required String keyName,
  }) {
    final active = _activeTab == tab;
    return Expanded(
      child: InkWell(
        key: ValueKey<String>(keyName),
        onTap: () => _switchTab(tab),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? _orange : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? _bgDark : _textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRegisterForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _registerStep == 0
                        ? 'Registrasi Perusahaan Baru'
                        : 'Akun Pemilik & Setup Dapur',
                    style: const TextStyle(
                      color: _textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _registerStep == 0
                        ? 'Langkah 1 dari 2 • Lengkapi identitas bisnis Anda'
                        : 'Langkah 2 dari 2 • Akun owner, PIN koki & stasiun awal',
                    style: const TextStyle(
                      color: _textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _orangeSoftBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _orangeBorder),
              ),
              child: Text(
                '${_registerStep + 1}/2',
                style: const TextStyle(
                  color: _orange,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_registerStep == 0) ...<Widget>[
          _buildLabel('Nama Usaha / Perusahaan *'),
          TextField(
            key: const ValueKey<String>('kds_reg_outlet_name'),
            controller: _regOutletNameCtrl,
            style: const TextStyle(color: _textPrimary, fontSize: 13.5),
            decoration: _fieldDecoration('Masukkan nama usaha atau perusahaan'),
          ),
          const SizedBox(height: 12),
          _buildLabel('Kategori Bisnis F&B *'),
          DropdownButtonFormField<String>(
            initialValue: _regBusinessType,
            dropdownColor: _surface,
            style: const TextStyle(color: _textPrimary, fontSize: 13.5),
            decoration: _fieldDecoration('Pilih kategori'),
            items: _businessTypes
                .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _regBusinessType = v);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildLabel('Kota / Wilayah *'),
                    TextField(
                      key: const ValueKey<String>('kds_reg_city'),
                      controller: _regCityCtrl,
                      style: const TextStyle(color: _textPrimary, fontSize: 13.5),
                      decoration: _fieldDecoration('Masukkan nama kota'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildLabel('No. Telepon / WA *'),
                    TextField(
                      key: const ValueKey<String>('kds_reg_phone'),
                      controller: _regPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(color: _textPrimary, fontSize: 13.5),
                      decoration: _fieldDecoration('Masukkan no. telepon / WA'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildLabel('Alamat Lengkap Outlet'),
          TextField(
            key: const ValueKey<String>('kds_reg_address'),
            controller: _regAddressCtrl,
            maxLines: 2,
            style: const TextStyle(color: _textPrimary, fontSize: 13.5),
            decoration:
                _fieldDecoration('Nama jalan, nomor bangunan, kecamatan...'),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 46,
            child: ElevatedButton(
              key: const ValueKey<String>('kds_reg_next_btn'),
              onPressed: _goToRegisterStep2,
              style: ElevatedButton.styleFrom(
                backgroundColor: _orange,
                foregroundColor: _bgDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Lanjut ke Akun Pemilik →',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ] else ...<Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildLabel('Nama Lengkap Pemilik *'),
                    TextField(
                      key: const ValueKey<String>('kds_reg_owner_name'),
                      controller: _regOwnerNameCtrl,
                      style: const TextStyle(color: _textPrimary, fontSize: 13.5),
                      decoration: _fieldDecoration('Nama pemilik usaha'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 135,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildLabel('PIN Koki (4 Digit) *'),
                    TextField(
                      key: const ValueKey<String>('kds_reg_pin'),
                      controller: _regPinCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      obscureText: true,
                      style: const TextStyle(color: _textPrimary, fontSize: 13.5),
                      decoration: _fieldDecoration('4 digit angka')
                          .copyWith(counterText: ''),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildLabel('Email Bisnis (Untuk Login) *'),
          TextField(
            key: const ValueKey<String>('kds_reg_email'),
            controller: _regEmailCtrl,
            keyboardType: TextInputType.emailAddress,
            style: const TextStyle(color: _textPrimary, fontSize: 13.5),
            decoration: _fieldDecoration('Masukkan email bisnis'),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildLabel('Password (Min. 6) *'),
                    TextField(
                      key: const ValueKey<String>('kds_reg_password'),
                      controller: _regPasswordCtrl,
                      obscureText: _obscureRegPass,
                      style: const TextStyle(color: _textPrimary, fontSize: 13.5),
                      decoration: _fieldDecoration('••••••').copyWith(
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _obscureRegPass = !_obscureRegPass,
                          ),
                          icon: Icon(
                            _obscureRegPass
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 18,
                            color: _textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildLabel('Konfirmasi Password *'),
                    TextField(
                      key: const ValueKey<String>('kds_reg_confirm'),
                      controller: _regConfirmPasswordCtrl,
                      obscureText: _obscureRegConfirm,
                      style: const TextStyle(color: _textPrimary, fontSize: 13.5),
                      decoration: _fieldDecoration('••••••').copyWith(
                        suffixIcon: IconButton(
                          onPressed: () => setState(
                            () => _obscureRegConfirm = !_obscureRegConfirm,
                          ),
                          icon: Icon(
                            _obscureRegConfirm
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                            size: 18,
                            color: _textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildLabel('Stasiun Dapur Awal'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _stationPresets.map((st) {
              final selected = _selectedStationCodes.contains(st.code);
              return FilterChip(
                selected: selected,
                label: Text('${st.code} ${st.name}'),
                selectedColor: _orangeSoftBg,
                checkmarkColor: _orange,
                backgroundColor: _bgDark,
                side: BorderSide(color: selected ? _orange : _border),
                labelStyle: TextStyle(
                  color: selected ? _orange : _textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
                onSelected: (v) {
                  setState(() {
                    if (v) {
                      _selectedStationCodes.add(st.code);
                    } else {
                      _selectedStationCodes.remove(st.code);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _bgDark,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _border),
            ),
            child: Row(
              children: <Widget>[
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Jumlah Meja Dine-In Awal',
                        style: TextStyle(
                          color: _textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Tersinkronisasi otomatis ke POS & QR Client',
                        style: TextStyle(color: _textSecondary, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _initialTableCount > 0
                      ? () => setState(() => _initialTableCount--)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                  color: _textSecondary,
                ),
                SizedBox(
                  width: 30,
                  child: Text(
                    '$_initialTableCount',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: _textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _initialTableCount < 30
                      ? () => setState(() => _initialTableCount++)
                      : null,
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                  color: _orange,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              SizedBox(
                height: 46,
                child: OutlinedButton(
                  onPressed: _isSubmitting
                      ? null
                      : () => setState(() {
                            _registerStep = 0;
                            _errorMsg = null;
                          }),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _textPrimary,
                    side: const BorderSide(color: _border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('← Kembali'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton(
                    key: const ValueKey<String>('kds_reg_submit_btn'),
                    onPressed: _isSubmitting ? null : _submitRegister,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _orange,
                      foregroundColor: _bgDark,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: _bgDark,
                            ),
                          )
                        : const Text(
                            'Daftarkan Bisnis & Aktifkan KDS',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildEmailLoginForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          'Masuk Akun Perusahaan',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        const Text(
          'Hubungkan tablet dapur ke akun bisnis yang sudah terdaftar.',
          style: TextStyle(color: _textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 18),
        _buildLabel('Email Bisnis'),
        TextField(
          key: const ValueKey<String>('kds_login_email'),
          controller: _loginEmailCtrl,
          keyboardType: TextInputType.emailAddress,
          style: const TextStyle(color: _textPrimary, fontSize: 13.5),
          decoration: _fieldDecoration('owner@namausaha.com'),
        ),
        const SizedBox(height: 14),
        _buildLabel('Password'),
        TextField(
          key: const ValueKey<String>('kds_login_password'),
          controller: _loginPasswordCtrl,
          obscureText: _obscureLoginPass,
          onSubmitted: (_) => _submitEmailLogin(),
          style: const TextStyle(color: _textPrimary, fontSize: 13.5),
          decoration: _fieldDecoration('Masukkan password akun').copyWith(
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscureLoginPass = !_obscureLoginPass),
              icon: Icon(
                _obscureLoginPass
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 18,
                color: _textSecondary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        SizedBox(
          height: 46,
          child: ElevatedButton(
            key: const ValueKey<String>('kds_login_submit_btn'),
            onPressed: _isSubmitting ? null : _submitEmailLogin,
            style: ElevatedButton.styleFrom(
              backgroundColor: _orange,
              foregroundColor: _bgDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: _bgDark,
                    ),
                  )
                : const Text(
                    'Hubungkan & Masuk KDS',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildPairingForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          'Pairing Perangkat KDS (Kode Toko & PIN)',
          style: TextStyle(
            color: _textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        const Text(
          'Masukkan Kode Toko dari POS Admin dan PIN 4 digit koki / kepala koki.',
          style: TextStyle(color: _textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 18),
        _buildLabel('Kode Toko atau Email Outlet'),
        TextField(
          key: const ValueKey<String>('kds_pair_store'),
          controller: _pairStoreCtrl,
          style: const TextStyle(color: _textPrimary, fontSize: 13.5),
          decoration: _fieldDecoration('Masukkan Kode Toko atau Email Outlet'),
        ),
        const SizedBox(height: 14),
        _buildLabel('PIN Koki / Staf (4 Digit)'),
        TextField(
          key: const ValueKey<String>('kds_pair_pin'),
          controller: _pairPinCtrl,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          onSubmitted: (_) => _submitDevicePairing(),
          style: const TextStyle(
            color: _textPrimary,
            fontSize: 16,
            letterSpacing: 6,
            fontWeight: FontWeight.w700,
          ),
          decoration: _fieldDecoration('Masukkan 4 digit PIN')
              .copyWith(counterText: ''),
        ),
        const SizedBox(height: 22),
        SizedBox(
          height: 46,
          child: ElevatedButton(
            key: const ValueKey<String>('kds_pair_submit_btn'),
            onPressed: _isSubmitting ? null : _submitDevicePairing,
            style: ElevatedButton.styleFrom(
              backgroundColor: _orange,
              foregroundColor: _bgDark,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: _bgDark,
                    ),
                  )
                : const Text(
                    'Hubungkan & Simpan Perangkat',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildLogoBadge({required double size}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.asset(
        'assets/images/logo_kitchen_synch.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: _orange,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.soup_kitchen_rounded,
            color: _bgDark,
            size: size * 0.5,
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: _textSecondary,
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: _textMuted,
        fontSize: 13,
        letterSpacing: 0,
        fontWeight: FontWeight.w400,
      ),
      filled: true,
      fillColor: _bgDark,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: _orange),
      ),
    );
  }
}
