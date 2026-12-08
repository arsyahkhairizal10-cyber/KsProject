import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/kds_models.dart';
import '../services/kds_api_service.dart';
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
    await ApiConfig.clearAuthSession();
  }
}

/// Layar autentikasi perangkat KDS Dapur dengan 1 kartu terpusat (*flat & crisp*,
/// palet Orange `#F97316`, Black `#0B0C0E`, Grey `#181A1F` / `#2A2D35`, tanpa glow).
class KdsLoginScreen extends StatefulWidget {
  const KdsLoginScreen({
    super.key,
    this.apiService,
  });

  final KdsApiService? apiService;

  @override
  State<KdsLoginScreen> createState() => _KdsLoginScreenState();
}

class _KdsLoginScreenState extends State<KdsLoginScreen> {
  static const Color _primaryOrange = Color(0xFFF97316);

  final GlobalKey<FormState> _activationFormKey = GlobalKey<FormState>();
  final GlobalKey<FormState> _registerFormKey = GlobalKey<FormState>();

  final TextEditingController _storeController = TextEditingController();
  final TextEditingController _pinController = TextEditingController();

  final TextEditingController _newCafeNameController = TextEditingController();
  final TextEditingController _newEmailController = TextEditingController();
  final TextEditingController _newAddressController = TextEditingController();
  final TextEditingController _newPinController = TextEditingController();

  late final List<KitchenStationOption> _stationOptions;

  bool _isLoadingBinding = true;
  bool _isRegisterMode = false;
  bool _obscurePin = true;
  bool _isSubmitting = false;

  String _selectedStationCode = 'ALL';

  String? _boundTenantId;
  String? _boundStoreCode;
  String? _boundCafeName;
  String _boundCafeEmail = '';
  String _boundCafeAddress = '';
  String _boundDefaultStation = 'ALL';
  String _boundChefPin = '';

  late final KdsApiService _apiService;
  late final bool _ownsApiService;

  String _enteredQuickPin = '';
  String? _quickPinError;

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
    _stationOptions = _apiService.stationOptions;
    _loadSavedDeviceBinding();
  }

  @override
  void dispose() {
    if (_ownsApiService) {
      _apiService.dispose();
    }
    _storeController.dispose();
    _pinController.dispose();
    _newCafeNameController.dispose();
    _newEmailController.dispose();
    _newAddressController.dispose();
    _newPinController.dispose();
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

  Future<void> _saveBindingAndEnter({
    required String tenantId,
    required String token,
    required String storeCode,
    required String cafeName,
    required String cafeEmail,
    required String cafeAddress,
    required String defaultStation,
    required String chefPin,
  }) async {
    await ApiConfig.saveAuthSession(
      token: token,
      tenantId: tenantId,
      storeCode: storeCode,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(KdsDeviceBindingKeys.cafeName, cafeName);
    await prefs.setString(KdsDeviceBindingKeys.cafeEmail, cafeEmail);
    await prefs.setString(KdsDeviceBindingKeys.cafeAddress, cafeAddress);
    await prefs.setString(KdsDeviceBindingKeys.defaultStation, defaultStation);
    await prefs.setString(KdsDeviceBindingKeys.chefPin, chefPin);

    if (!mounted) return;
    await _navigateToBoard(
      tenantId: tenantId,
      cafeName: cafeName,
      storeCode: storeCode,
      cafeEmail: cafeEmail,
      cafeAddress: cafeAddress,
      stationCode: defaultStation,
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

  Future<void> _handleActivateOutlet() async {
    if (_isSubmitting) return;
    final form = _activationFormKey.currentState;
    if (form == null || !form.validate()) return;

    setState(() {
      _isSubmitting = true;
    });

    final rawStore = _storeController.text.trim();
    final pin = _pinController.text.trim();

    final activation = await _apiService.activateOutlet(rawStore, pin);

    await _saveBindingAndEnter(
      tenantId: activation.tenantId,
      token: activation.token,
      storeCode: activation.storeCode,
      cafeName: activation.cafeName,
      cafeEmail: activation.cafeEmail,
      cafeAddress: activation.cafeAddress,
      defaultStation: _selectedStationCode,
      chefPin: pin,
    );
  }

  Future<void> _handleRegisterNewOutlet() async {
    if (_isSubmitting) return;
    final form = _registerFormKey.currentState;
    if (form == null || !form.validate()) return;

    setState(() {
      _isSubmitting = true;
    });

    final cafeName = _newCafeNameController.text.trim();
    final email = _newEmailController.text.trim().toLowerCase();
    final address = _newAddressController.text.trim();
    final pin = _newPinController.text.trim();
    final codeNum = ((cafeName.hashCode ^ email.hashCode).abs() % 9000) + 1000;
    final storeCode = 'KS-$codeNum';
    final tenantId = 'tenant-${storeCode.toLowerCase()}';
    final token = 'kds-session-${storeCode.toLowerCase()}';

    await _saveBindingAndEnter(
      tenantId: tenantId,
      token: token,
      storeCode: storeCode,
      cafeName: cafeName,
      cafeEmail: email,
      cafeAddress: address,
      defaultStation: _selectedStationCode,
      chefPin: pin,
    );
  }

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

  void _handleKeypadClear() {
    if (_isSubmitting) return;
    setState(() {
      _enteredQuickPin = '';
      _quickPinError = null;
    });
  }

  Future<void> _verifyQuickPin(String pin) async {
    final isValid = _boundChefPin.length == 4 && pin == _boundChefPin;
    if (!isValid) {
      setState(() {
        _enteredQuickPin = '';
        _quickPinError = 'PIN tidak valid. Silakan periksa kembali dan coba lagi.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
      _quickPinError = null;
    });

    final boundCode = _boundStoreCode ?? '';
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (_isLoadingBinding) {
      return Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: const Center(
          child: CircularProgressIndicator(color: _primaryOrange),
        ),
      );
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: _isDeviceBound ? 420 : 460,
              ),
              child: Container(
                padding: const EdgeInsets.fromLTRB(26, 24, 26, 24),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: colorScheme.outline, width: 1.0),
                ),
                child: _isDeviceBound
                    ? _buildCenteredPinContent(context)
                    : (_isRegisterMode
                        ? _buildRegisterOutletContent(context)
                        : _buildFirstTimeActivationContent(context)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactLogo(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: _primaryOrange,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(
            Icons.soup_kitchen_rounded,
            color: Colors.white,
            size: 20,
          ),
        ),
        const SizedBox(width: 9),
        const Text(
          'KITCHEN SYNCH',
          style: TextStyle(
            color: _primaryOrange,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // MODE PIN 4 DIGIT (FLAT ORANGE, BLACK & GREY — SINGLE CENTERED CARD)
  // ===========================================================================

  Widget _buildCenteredPinContent(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final textPrimary = colorScheme.onSurface;
    final textSecondary = colorScheme.onSurfaceVariant;
    final hasError = _quickPinError != null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Center(child: _buildCompactLogo(context)),
        const SizedBox(height: 16),
        Text(
          'Masukkan PIN 4 Digit Koki',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: textPrimary,
            fontSize: 19.5,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: colorScheme.outline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.storefront_rounded,
                  size: 14,
                  color: _primaryOrange,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    _boundCafeName ?? '-',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),

        // 4 Kotak Indikator Titik PIN (flat, border tegas #F97316 tanpa glow)
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List<Widget>.generate(4, (int index) {
            final filled = index < _enteredQuickPin.length;
            final isCurrent = index == _enteredQuickPin.length;
            return Container(
              width: 54,
              height: 54,
              margin: const EdgeInsets.symmetric(horizontal: 7),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: hasError
                      ? const Color(0xFFB91C1C)
                      : (filled || isCurrent
                          ? _primaryOrange
                          : colorScheme.outline),
                  width: filled || isCurrent || hasError ? 1.8 : 1.0,
                ),
              ),
              alignment: Alignment.center,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: filled ? 13 : 7,
                height: filled ? 13 : 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: filled
                      ? _primaryOrange
                      : (isDark
                          ? const Color(0xFF4B5563)
                          : const Color(0xFFD1D5DB)),
                ),
              ),
            );
          }),
        ),

        SizedBox(
          height: 26,
          child: Center(
            child: hasError
                ? Text(
                    _quickPinError!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFFCA5A5),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),

        // Keypad Angka Layar Sentuh (1-9, C, 0, Backspace)
        _buildKeypadRow(context, <String>['1', '2', '3']),
        const SizedBox(height: 10),
        _buildKeypadRow(context, <String>['4', '5', '6']),
        const SizedBox(height: 10),
        _buildKeypadRow(context, <String>['7', '8', '9']),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _KeypadActionButton(
                label: 'C',
                tooltip: 'Hapus semua',
                onTap: _handleKeypadClear,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _KeypadDigitButton(
                digit: '0',
                onTap: () => _handleKeypadDigit('0'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _KeypadActionButton(
                icon: Icons.backspace_outlined,
                tooltip: 'Hapus 1 digit',
                onTap: _handleKeypadBackspace,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKeypadRow(BuildContext context, List<String> digits) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _KeypadDigitButton(
            digit: digits[0],
            onTap: () => _handleKeypadDigit(digits[0]),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _KeypadDigitButton(
            digit: digits[1],
            onTap: () => _handleKeypadDigit(digits[1]),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _KeypadDigitButton(
            digit: digits[2],
            onTap: () => _handleKeypadDigit(digits[2]),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // MODE AKTIVASI AWAL (SINGLE CENTERED CARD)
  // ===========================================================================

  Widget _buildFirstTimeActivationContent(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textPrimary = colorScheme.onSurface;
    final textSecondary = colorScheme.onSurfaceVariant;

    return Form(
      key: _activationFormKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(child: _buildCompactLogo(context)),
          const SizedBox(height: 14),
          Text(
            'Aktivasi Perangkat KDS',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tautkan tablet ke outlet kafe Anda untuk mulai menerima tiket dapur.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 20),

          const _FieldLabel(text: 'Kode Toko / Email Kafe'),
          const SizedBox(height: 6),
          TextFormField(
            controller: _storeController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(
              context,
              hintText: 'Masukkan Kode Toko atau Email Outlet',
              prefixIcon: Icons.storefront_outlined,
            ),
            validator: (String? value) {
              final text = (value ?? '').trim();
              if (text.isEmpty) {
                return 'Kode toko atau email kafe wajib diisi.';
              }
              if (text.length < 4) {
                return 'Kode toko atau email outlet minimal 4 karakter.';
              }
              return null;
            },
          ),
          const SizedBox(height: 13),

          const _FieldLabel(text: 'Buat / Masukkan PIN 4 Digit Koki'),
          const SizedBox(height: 6),
          TextFormField(
            controller: _pinController,
            obscureText: _obscurePin,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            maxLength: 4,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            onFieldSubmitted: (_) => _handleActivateOutlet(),
            decoration: _inputDecoration(
              context,
              hintText: 'Masukkan 4 digit PIN',
              prefixIcon: Icons.lock_outline_rounded,
              suffixIcon: IconButton(
                tooltip: _obscurePin ? 'Tampilkan PIN' : 'Sembunyikan PIN',
                onPressed: () {
                  setState(() {
                    _obscurePin = !_obscurePin;
                  });
                },
                icon: Icon(
                  _obscurePin
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 19,
                  color: textSecondary,
                ),
              ),
            ).copyWith(counterText: ''),
            validator: (String? value) {
              final pin = (value ?? '').trim();
              if (pin.isEmpty) {
                return 'PIN 4 digit koki wajib diisi.';
              }
              if (pin.length != 4) {
                return 'PIN koki harus tepat 4 digit angka.';
              }
              return null;
            },
          ),
          const SizedBox(height: 13),

          const _FieldLabel(text: 'Stasiun Dapur'),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            initialValue: _selectedStationCode,
            decoration: _inputDecoration(
              context,
              hintText: 'Pilih stasiun dapur',
              prefixIcon: Icons.restaurant_menu_rounded,
            ),
            dropdownColor: colorScheme.surface,
            borderRadius: BorderRadius.circular(10),
            style: TextStyle(
              color: textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
            items: _stationOptions
                .map(
                  (KitchenStationOption option) => DropdownMenuItem<String>(
                    value: option.code,
                    child: Text(option.fullLabel),
                  ),
                )
                .toList(),
            onChanged: (String? value) {
              if (value == null) return;
              setState(() {
                _selectedStationCode = value;
              });
            },
          ),
          const SizedBox(height: 20),

          SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _handleActivateOutlet,
              style: ElevatedButton.styleFrom(
                backgroundColor: _primaryOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : const Icon(Icons.link_rounded, size: 19),
              label: const Text('Hubungkan & Simpan Perangkat'),
            ),
          ),
          const SizedBox(height: 10),

          SizedBox(
            height: 42,
            child: OutlinedButton.icon(
              onPressed: _isSubmitting
                  ? null
                  : () {
                      setState(() {
                        _isRegisterMode = true;
                      });
                    },
              style: OutlinedButton.styleFrom(
                foregroundColor: textPrimary,
                backgroundColor: colorScheme.surfaceContainerHighest,
                side: BorderSide(color: colorScheme.outline, width: 1.0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                textStyle: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(
                Icons.add_business_outlined,
                size: 18,
                color: _primaryOrange,
              ),
              label: const Text('Buat Akun Outlet Baru'),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // MODE BUAT AKUN OUTLET BARU
  // ===========================================================================

  Widget _buildRegisterOutletContent(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textPrimary = colorScheme.onSurface;
    final textSecondary = colorScheme.onSurfaceVariant;

    return Form(
      key: _registerFormKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(child: _buildCompactLogo(context)),
          const SizedBox(height: 12),
          Text(
            'Buat Akun Outlet Baru',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textPrimary,
              fontSize: 19.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Daftarkan outlet baru dan tautkan langsung ke tablet KDS ini.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 16),

          const _FieldLabel(text: 'Nama Kafe / Usaha'),
          const SizedBox(height: 5),
          TextFormField(
            controller: _newCafeNameController,
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(
              context,
              hintText: 'Masukkan nama kafe atau usaha',
              prefixIcon: Icons.store_mall_directory_outlined,
            ),
            validator: (String? value) {
              if ((value ?? '').trim().length < 3) {
                return 'Nama kafe minimal 3 karakter.';
              }
              return null;
            },
          ),
          const SizedBox(height: 11),

          const _FieldLabel(text: 'Email Terdaftar Outlet'),
          const SizedBox(height: 5),
          TextFormField(
            controller: _newEmailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(
              context,
              hintText: 'Masukkan email resmi outlet',
              prefixIcon: Icons.email_outlined,
            ),
            validator: (String? value) {
              final email = (value ?? '').trim();
              if (email.isEmpty || !email.contains('@')) {
                return 'Masukkan alamat email outlet yang valid.';
              }
              return null;
            },
          ),
          const SizedBox(height: 11),

          const _FieldLabel(text: 'Alamat Outlet'),
          const SizedBox(height: 5),
          TextFormField(
            controller: _newAddressController,
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(
              context,
              hintText: 'Masukkan alamat lengkap outlet',
              prefixIcon: Icons.location_on_outlined,
            ),
          ),
          const SizedBox(height: 11),

          const _FieldLabel(text: 'Buat PIN 4 Digit Koki'),
          const SizedBox(height: 5),
          TextFormField(
            controller: _newPinController,
            obscureText: _obscurePin,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            maxLength: 4,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            onFieldSubmitted: (_) => _handleRegisterNewOutlet(),
            decoration: _inputDecoration(
              context,
              hintText: 'Masukkan 4 digit PIN',
              prefixIcon: Icons.lock_outline_rounded,
            ).copyWith(counterText: ''),
            validator: (String? value) {
              if ((value ?? '').trim().length != 4) {
                return 'PIN koki harus tepat 4 digit angka.';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),

          SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _handleRegisterNewOutlet,
              style: ElevatedButton.styleFrom(
                backgroundColor: _primaryOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              icon: const Icon(Icons.check_circle_outline_rounded, size: 19),
              label: const Text('Daftarkan & Masuk ke KDS'),
            ),
          ),
          const SizedBox(height: 8),

          Center(
            child: TextButton(
              onPressed: _isSubmitting
                  ? null
                  : () {
                      setState(() {
                        _isRegisterMode = false;
                      });
                    },
              child: Text(
                'Kembali ke Login Outlet',
                style: TextStyle(
                  color: textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(
    BuildContext context, {
    required String hintText,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(
        color: isDark ? const Color(0xFF6B7280) : const Color(0xFF9CA3AF),
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      prefixIcon: Icon(
        prefixIcon,
        size: 18,
        color: colorScheme.onSurfaceVariant,
      ),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: colorScheme.surfaceContainerHighest,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(color: colorScheme.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(color: colorScheme.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: _primaryOrange, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: Color(0xFFB91C1C), width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: const BorderSide(color: Color(0xFFB91C1C), width: 1.5),
      ),
    );
  }
}

class _KeypadDigitButton extends StatelessWidget {
  const _KeypadDigitButton({
    required this.digit,
    required this.onTap,
  });

  final String digit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        splashColor: const Color(0x26F97316),
        highlightColor: const Color(0x14F97316),
        child: Container(
          height: 54,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colorScheme.outline),
          ),
          alignment: Alignment.center,
          child: Text(
            digit,
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _KeypadActionButton extends StatelessWidget {
  const _KeypadActionButton({
    this.label,
    this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final String? label;
  final IconData? icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: isDark ? const Color(0xFF272A32) : const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: colorScheme.outline),
            ),
            alignment: Alignment.center,
            child: icon != null
                ? Icon(icon, size: 22, color: colorScheme.onSurface)
                : Text(
                    label ?? '',
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}
