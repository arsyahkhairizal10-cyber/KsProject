import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/pos_models.dart';
import '../services/pos_api_service.dart';
import '../services/pos_session_store.dart';
import '../theme/pos_theme.dart';
import 'pos_shell_screen.dart';

enum _AuthTab { register, emailLogin, staffPin }

class _StationPreset {
  const _StationPreset({
    required this.code,
    required this.name,
    required this.avgPrepMinutes,
  });

  final String code;
  final String name;
  final int avgPrepMinutes;
}

/// Gerbang Autentikasi Multi-Tenant SaaS (seperti Accurate POS / Loyverse):
/// - Pendaftaran Bisnis / Perusahaan Baru secara lengkap (2 langkah + auto-setup)
/// - Masuk Akun Bisnis (Email & Password)
/// - Masuk Perangkat Staf (Kode Toko & PIN 4 Digit)
class PosAuthScreen extends StatefulWidget {
  const PosAuthScreen({
    super.key,
    this.initialBaseUrl = PosSessionStore.defaultBaseUrl,
    this.apiService,
  });

  final String initialBaseUrl;
  final PosApiService? apiService;

  @override
  State<PosAuthScreen> createState() => _PosAuthScreenState();
}

class _PosAuthScreenState extends State<PosAuthScreen> {
  static const List<String> _businessTypes = <String>[
    'Kafe & Coffee Shop',
    'Restoran / Rumah Makan',
    'Fast Food / QSR',
    'Bakery & Pastry',
    'Cloud Kitchen',
    'Food Court / Kedai',
  ];

  static const List<_StationPreset> _stationPresets = <_StationPreset>[
    _StationPreset(code: 'ST-01', name: 'Dapur Utama / Wok', avgPrepMinutes: 8),
    _StationPreset(code: 'ST-02', name: 'Panggangan / Grill', avgPrepMinutes: 12),
    _StationPreset(code: 'ST-03', name: 'Bar & Minuman', avgPrepMinutes: 4),
    _StationPreset(code: 'ST-04', name: 'Pastry & Dessert', avgPrepMinutes: 6),
  ];

  _AuthTab _activeTab = _AuthTab.register;
  int _registerStep = 0; // 0 = Profil Usaha, 1 = Akun Owner & Setup Outlet

  late String _baseUrl;
  bool _isSubmitting = false;
  String? _errorMsg;

  // === Controllers: Registrasi Langkah 1 (Profil Bisnis) ===
  final TextEditingController _regOutletNameCtrl = TextEditingController();
  final TextEditingController _regCityCtrl = TextEditingController();
  final TextEditingController _regPhoneCtrl = TextEditingController();
  final TextEditingController _regAddressCtrl = TextEditingController();
  String _regBusinessType = _businessTypes.first;

  // === Controllers: Registrasi Langkah 2 (Owner & Setup) ===
  final TextEditingController _regOwnerNameCtrl = TextEditingController();
  final TextEditingController _regEmailCtrl = TextEditingController();
  final TextEditingController _regPasswordCtrl = TextEditingController();
  final TextEditingController _regConfirmPasswordCtrl = TextEditingController();
  final TextEditingController _regPinCtrl = TextEditingController();
  bool _obscureRegPass = true;
  bool _obscureRegConfirm = true;
  final Set<String> _selectedStationCodes = <String>{'ST-01', 'ST-02', 'ST-03'};
  int _initialTableCount = 4;

  // === Controllers: Login Akun Bisnis (Email + Password) ===
  final TextEditingController _loginEmailCtrl = TextEditingController();
  final TextEditingController _loginPasswordCtrl = TextEditingController();
  bool _obscureLoginPass = true;

  // === Controllers: Login Perangkat Staf (Store Code + PIN) ===
  final TextEditingController _staffStoreCtrl = TextEditingController();
  final TextEditingController _staffPinCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _baseUrl = widget.initialBaseUrl;
  }

  @override
  void dispose() {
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
    _staffStoreCtrl.dispose();
    _staffPinCtrl.dispose();
    super.dispose();
  }

  void _switchTab(_AuthTab tab) {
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
      setState(() => _errorMsg = 'PIN Owner/Kasir wajib tepat 4 digit angka.');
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

    final api = widget.apiService ?? PosApiService(baseUrl: _baseUrl);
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

      final session = await api.registerBusiness(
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

      await PosSessionStore.saveSession(
        session,
        baseUrl: _baseUrl,
        isPinLocked: false,
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);
      await _showRegistrationSuccessDialog(session);
      if (!mounted) return;
      _enterPosShell(session);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _errorMsg = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (widget.apiService == null) {
        api.dispose();
      }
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

    final api = widget.apiService ?? PosApiService(baseUrl: _baseUrl);
    try {
      final session = await api.loginBusiness(email: email, password: password);
      await PosSessionStore.saveSession(
        session,
        baseUrl: _baseUrl,
        isPinLocked: false,
      );
      if (!mounted) return;
      _enterPosShell(session);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _errorMsg = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (widget.apiService == null) {
        api.dispose();
      }
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _submitStaffPinLogin() async {
    final store = _staffStoreCtrl.text.trim();
    final pin = _staffPinCtrl.text.trim();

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

    final api = widget.apiService ?? PosApiService(baseUrl: _baseUrl);
    try {
      final session = await api.deviceLogin(
        storeCodeOrEmail: store,
        pin: pin,
      );
      if (session == null || session.tenantId.isEmpty) {
        throw Exception('Respons server tidak valid.');
      }
      await PosSessionStore.saveSession(
        session,
        baseUrl: _baseUrl,
        isPinLocked: false,
      );
      if (!mounted) return;
      _enterPosShell(session);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _errorMsg = err.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (widget.apiService == null) {
        api.dispose();
      }
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _enterPosShell(PosOutletSession session) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PosShellScreen(
          apiService: widget.apiService ?? PosApiService(baseUrl: _baseUrl),
          session: session,
        ),
      ),
    );
  }

  Future<void> _showRegistrationSuccessDialog(PosOutletSession session) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: PosPalette.border),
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
                  color: PosPalette.greenBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: PosPalette.greenBorder),
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: PosPalette.green,
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Bisnis Berhasil Terdaftar!',
                style: TextStyle(
                  color: PosPalette.textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${session.outletName} telah aktif di ekosistem cloud KITCHEN SYNCH.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PosPalette.textSecondary,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: PosPalette.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: PosPalette.orangeBorder),
                ),
                child: Column(
                  children: <Widget>[
                    const Text(
                      'KODE TOKO UNIK (PAIRING KDS & KASIR)',
                      style: TextStyle(
                        color: PosPalette.textSecondary,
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
                          session.storeCode,
                          key: const ValueKey<String>('registered_store_code'),
                          style: const TextStyle(
                            color: PosPalette.orange,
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
                              ClipboardData(text: session.storeCode),
                            );
                          },
                          icon: const Icon(
                            Icons.copy_rounded,
                            size: 18,
                            color: PosPalette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Gunakan Kode Toko ini & PIN 4 digit staf untuk menautkan Tablet Dapur (KDS) dan QR Meja pelanggan.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: PosPalette.textSecondary,
                        fontSize: 11.5,
                      ),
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
                    backgroundColor: PosPalette.orange,
                    foregroundColor: const Color(0xFF0B0C0E),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Mulai Kelola Outlet Sekarang →',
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
    final ctrl = TextEditingController(text: _baseUrl);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: const Text(
          'Pengaturan Server Cloud / Backend',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'URL backend cloud sudah terhubung otomatis. Ubah hanya jika ingin memakai server lain.',
              style: TextStyle(color: PosPalette.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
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
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
            ),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved != null && saved.isNotEmpty && mounted) {
      await PosSessionStore.saveBaseUrl(saved);
      setState(() => _baseUrl = saved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxCardWidth = _activeTab == _AuthTab.register ? 680.0 : 500.0;
    return Scaffold(
      backgroundColor: PosPalette.canvas,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            // Top Minimal Executive Header
            Container(
              height: 64,
              padding: const EdgeInsets.symmetric(horizontal: 28),
              decoration: const BoxDecoration(
                color: PosPalette.railBg,
                border: Border(bottom: BorderSide(color: PosPalette.border)),
              ),
              child: Row(
                children: <Widget>[
                  _buildLogoBadge(size: 38),
                  const SizedBox(width: 12),
                  const Text(
                    'KITCHEN SYNCH',
                    style: TextStyle(
                      color: PosPalette.textPrimary,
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
                      color: PosPalette.orangeSoftBg,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: PosPalette.orangeBorder),
                    ),
                    child: const Text(
                      'POS & ADMIN',
                      style: TextStyle(
                        color: PosPalette.orange,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: _editServerUrl,
                    tooltip: 'Alamat Server ($_baseUrl)',
                    icon: const Icon(
                      Icons.settings_ethernet_rounded,
                      size: 20,
                      color: PosPalette.textSecondary,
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

  Widget _buildAuthCard() {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: PosPalette.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PosPalette.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 3-Mode Auth Switcher
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: PosPalette.canvas,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: PosPalette.border),
            ),
            child: Row(
              children: <Widget>[
                _buildTabPill(
                  tab: _AuthTab.register,
                  label: 'Daftar Bisnis',
                  keyName: 'auth_tab_register',
                ),
                _buildTabPill(
                  tab: _AuthTab.emailLogin,
                  label: 'Masuk Akun',
                  keyName: 'auth_tab_login',
                ),
                _buildTabPill(
                  tab: _AuthTab.staffPin,
                  label: 'PIN Staf',
                  keyName: 'auth_tab_pin',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          if (_activeTab == _AuthTab.register) _buildRegisterForm(),
          if (_activeTab == _AuthTab.emailLogin) _buildEmailLoginForm(),
          if (_activeTab == _AuthTab.staffPin) _buildStaffPinForm(),

          if (_errorMsg != null) ...<Widget>[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: PosPalette.redBg,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: PosPalette.redSolid),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.error_outline_rounded,
                    color: PosPalette.redText,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _errorMsg!,
                      style: const TextStyle(
                        color: PosPalette.redText,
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
    required _AuthTab tab,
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
            color: active ? PosPalette.orange : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active
                  ? const Color(0xFF0B0C0E)
                  : PosPalette.textSecondary,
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
                        : 'Akun Pemilik & Setup Outlet',
                    style: const TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _registerStep == 0
                        ? 'Langkah 1 dari 2 • Lengkapi identitas bisnis Anda'
                        : 'Langkah 2 dari 2 • Akun owner, PIN 4 digit & stasiun awal',
                    style: const TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: PosPalette.orangeSoftBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: PosPalette.orangeBorder),
              ),
              child: Text(
                '${_registerStep + 1}/2',
                style: const TextStyle(
                  color: PosPalette.orange,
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
            key: const ValueKey<String>('reg_outlet_name'),
            controller: _regOutletNameCtrl,
            decoration: _fieldDecoration('Masukkan nama usaha atau perusahaan'),
          ),
          const SizedBox(height: 12),
          _buildLabel('Kategori Bisnis F&B *'),
          DropdownButtonFormField<String>(
            initialValue: _regBusinessType,
            dropdownColor: PosPalette.surface,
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
                      key: const ValueKey<String>('reg_city'),
                      controller: _regCityCtrl,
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
                      key: const ValueKey<String>('reg_phone'),
                      controller: _regPhoneCtrl,
                      keyboardType: TextInputType.phone,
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
            key: const ValueKey<String>('reg_address'),
            controller: _regAddressCtrl,
            maxLines: 2,
            decoration: _fieldDecoration('Nama jalan, nomor bangunan, kecamatan...'),
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 46,
            child: ElevatedButton(
              key: const ValueKey<String>('reg_next_step_btn'),
              onPressed: _goToRegisterStep2,
              style: ElevatedButton.styleFrom(
                backgroundColor: PosPalette.orange,
                foregroundColor: const Color(0xFF0B0C0E),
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
                      key: const ValueKey<String>('reg_owner_name'),
                      controller: _regOwnerNameCtrl,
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
                    _buildLabel('PIN Owner (4 Digit) *'),
                    TextField(
                      key: const ValueKey<String>('reg_pin'),
                      controller: _regPinCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      obscureText: true,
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
            key: const ValueKey<String>('reg_email'),
            controller: _regEmailCtrl,
            keyboardType: TextInputType.emailAddress,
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
                      key: const ValueKey<String>('reg_password'),
                      controller: _regPasswordCtrl,
                      obscureText: _obscureRegPass,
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
                            color: PosPalette.textSecondary,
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
                      key: const ValueKey<String>('reg_confirm_password'),
                      controller: _regConfirmPasswordCtrl,
                      obscureText: _obscureRegConfirm,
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
                            color: PosPalette.textSecondary,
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
          _buildLabel('Stasiun Dapur Awal (Otomatis Terhubung ke KDS)'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _stationPresets.map((st) {
              final selected = _selectedStationCodes.contains(st.code);
              return FilterChip(
                selected: selected,
                label: Text('${st.code} ${st.name}'),
                selectedColor: PosPalette.orangeSoftBg,
                checkmarkColor: PosPalette.orange,
                backgroundColor: PosPalette.canvas,
                side: BorderSide(
                  color: selected ? PosPalette.orange : PosPalette.border,
                ),
                labelStyle: TextStyle(
                  color: selected
                      ? PosPalette.orange
                      : PosPalette.textSecondary,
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
              color: PosPalette.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: PosPalette.border),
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
                          color: PosPalette.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'QR Code tiap meja otomatis dibuat di server',
                        style: TextStyle(
                          color: PosPalette.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _initialTableCount > 0
                      ? () => setState(() => _initialTableCount--)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
                  color: PosPalette.textSecondary,
                ),
                SizedBox(
                  width: 30,
                  child: Text(
                    '$_initialTableCount',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: PosPalette.textPrimary,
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
                  color: PosPalette.orange,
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
                    foregroundColor: PosPalette.textPrimary,
                    side: const BorderSide(color: PosPalette.border),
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
                    key: const ValueKey<String>('reg_submit_btn'),
                    onPressed: _isSubmitting ? null : _submitRegister,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PosPalette.orange,
                      foregroundColor: const Color(0xFF0B0C0E),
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
                              color: Color(0xFF0B0C0E),
                            ),
                          )
                        : const Text(
                            'Daftarkan Bisnis & Aktifkan POS',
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
            color: PosPalette.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        const Text(
          'Gunakan email bisnis dan password yang telah didaftarkan.',
          style: TextStyle(color: PosPalette.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 18),
        _buildLabel('Email Bisnis'),
        TextField(
          key: const ValueKey<String>('login_email'),
          controller: _loginEmailCtrl,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          decoration: _fieldDecoration('owner@namausaha.com'),
        ),
        const SizedBox(height: 14),
        _buildLabel('Password'),
        TextField(
          key: const ValueKey<String>('login_password'),
          controller: _loginPasswordCtrl,
          obscureText: _obscureLoginPass,
          onSubmitted: (_) => _submitEmailLogin(),
          decoration: _fieldDecoration('Masukkan password akun').copyWith(
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscureLoginPass = !_obscureLoginPass),
              icon: Icon(
                _obscureLoginPass
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 18,
                color: PosPalette.textSecondary,
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        SizedBox(
          height: 46,
          child: ElevatedButton(
            key: const ValueKey<String>('login_submit_btn'),
            onPressed: _isSubmitting ? null : _submitEmailLogin,
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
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
                      color: Color(0xFF0B0C0E),
                    ),
                  )
                : const Text(
                    'Masuk ke Dashboard POS',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildStaffPinForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const Text(
          'Aktivasi Perangkat Kasir (PIN Staf)',
          style: TextStyle(
            color: PosPalette.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        const Text(
          'Tautkan tablet kasir tambahan ke outlet aktif dengan Kode Toko dan PIN 4 digit staf.',
          style: TextStyle(color: PosPalette.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 18),
        _buildLabel('Kode Toko atau Email Outlet'),
        TextField(
          key: const ValueKey<String>('pin_store_code'),
          controller: _staffStoreCtrl,
          textInputAction: TextInputAction.next,
          decoration: _fieldDecoration('Masukkan Kode Toko atau Email Outlet'),
        ),
        const SizedBox(height: 14),
        _buildLabel('PIN Staf (4 Digit)'),
        TextField(
          key: const ValueKey<String>('pin_code_input'),
          controller: _staffPinCtrl,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          onSubmitted: (_) => _submitStaffPinLogin(),
          style: const TextStyle(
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
            key: const ValueKey<String>('pin_submit_btn'),
            onPressed: _isSubmitting ? null : _submitStaffPinLogin,
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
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
                      color: Color(0xFF0B0C0E),
                    ),
                  )
                : const Text(
                    'Aktivasi & Masuk POS',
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
        'assets/images/logo_usaha.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: PosPalette.orange,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.restaurant_rounded,
            color: const Color(0xFF0B0C0E),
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
          color: PosPalette.textSecondary,
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: PosPalette.textMuted,
        fontSize: 13,
        letterSpacing: 0,
        fontWeight: FontWeight.w400,
      ),
      filled: true,
      fillColor: PosPalette.canvas,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: PosPalette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: PosPalette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: PosPalette.orange),
      ),
    );
  }
}
