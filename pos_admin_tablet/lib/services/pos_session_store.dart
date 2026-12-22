import 'package:shared_preferences/shared_preferences.dart';

import '../models/pos_models.dart';

class PosSavedState {
  const PosSavedState({
    required this.baseUrl,
    required this.isPinLocked,
    this.session,
  });

  final String baseUrl;
  final bool isPinLocked;
  final PosOutletSession? session;
}

class PosSessionStore {
  static const String defaultBaseUrl = String.fromEnvironment(
    'POS_API_BASE_URL',
    defaultValue: 'https://ksproject-production.up.railway.app',
  );

  static bool _isLocalhostUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('://localhost') || lower.contains('://127.0.0.1');
  }

  static const String _kTenantId = 'pos_tenant_id';
  static const String _kStoreCode = 'pos_store_code';
  static const String _kOutletName = 'pos_outlet_name';
  static const String _kBusinessType = 'pos_business_type';
  static const String _kOwnerName = 'pos_owner_name';
  static const String _kPhone = 'pos_phone';
  static const String _kCity = 'pos_city';
  static const String _kEmail = 'pos_email';
  static const String _kAddress = 'pos_address';
  static const String _kBankName = 'pos_bank_name';
  static const String _kBankAccountNumber = 'pos_bank_account_number';
  static const String _kBankAccountHolder = 'pos_bank_account_holder';
  static const String _kQrisMerchantId = 'pos_qris_merchant_id';
  static const String _kQrisStaticPayload = 'pos_qris_static_payload';
  static const String _kToken = 'pos_token';
  static const String _kUserName = 'pos_user_name';
  static const String _kUserRole = 'pos_user_role';
  static const String _kBaseUrl = 'pos_api_base_url';
  static const String _kPinLocked = 'pos_pin_locked';

  static Future<PosSavedState> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(_kBaseUrl)?.trim() ?? '';
    final String baseUrl;
    if (savedUrl.isEmpty ||
        (_isLocalhostUrl(savedUrl) && !_isLocalhostUrl(defaultBaseUrl))) {
      baseUrl = defaultBaseUrl;
      await prefs.setString(_kBaseUrl, defaultBaseUrl);
    } else {
      baseUrl = savedUrl;
    }
    final tenantId = prefs.getString(_kTenantId) ?? '';
    final storeCode = prefs.getString(_kStoreCode) ?? '';
    final isLocked = prefs.getBool(_kPinLocked) ?? false;

    if (tenantId.isEmpty || storeCode.isEmpty) {
      return PosSavedState(
        baseUrl: baseUrl,
        isPinLocked: false,
        session: null,
      );
    }

    return PosSavedState(
      baseUrl: baseUrl,
      isPinLocked: isLocked,
      session: PosOutletSession(
        tenantId: tenantId,
        storeCode: storeCode,
        outletName: prefs.getString(_kOutletName) ?? storeCode,
        businessType: prefs.getString(_kBusinessType) ?? 'Restoran',
        ownerName: prefs.getString(_kOwnerName) ?? '',
        phone: prefs.getString(_kPhone) ?? '',
        city: prefs.getString(_kCity) ?? '',
        email: prefs.getString(_kEmail) ?? '',
        address: prefs.getString(_kAddress) ?? '',
        bankName: prefs.getString(_kBankName) ?? '',
        bankAccountNumber: prefs.getString(_kBankAccountNumber) ?? '',
        bankAccountHolder: prefs.getString(_kBankAccountHolder) ?? '',
        qrisMerchantId: prefs.getString(_kQrisMerchantId) ?? '',
        qrisStaticPayload: prefs.getString(_kQrisStaticPayload) ?? '',
        token: prefs.getString(_kToken) ?? '',
        userName: prefs.getString(_kUserName) ?? '',
        userRole: prefs.getString(_kUserRole) ?? 'OWNER',
      ),
    );
  }

  static Future<void> saveSession(
    PosOutletSession session, {
    String? baseUrl,
    bool isPinLocked = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTenantId, session.tenantId);
    await prefs.setString(_kStoreCode, session.storeCode);
    await prefs.setString(_kOutletName, session.outletName);
    await prefs.setString(_kBusinessType, session.businessType);
    await prefs.setString(_kOwnerName, session.ownerName);
    await prefs.setString(_kPhone, session.phone);
    await prefs.setString(_kCity, session.city);
    await prefs.setString(_kEmail, session.email);
    await prefs.setString(_kAddress, session.address);
    await prefs.setString(_kBankName, session.bankName);
    await prefs.setString(_kBankAccountNumber, session.bankAccountNumber);
    await prefs.setString(_kBankAccountHolder, session.bankAccountHolder);
    await prefs.setString(_kQrisMerchantId, session.qrisMerchantId);
    await prefs.setString(_kQrisStaticPayload, session.qrisStaticPayload);
    await prefs.setString(_kToken, session.token);
    await prefs.setString(_kUserName, session.userName);
    await prefs.setString(_kUserRole, session.userRole);
    await prefs.setBool(_kPinLocked, isPinLocked);
    if (baseUrl != null && baseUrl.trim().isNotEmpty) {
      await prefs.setString(_kBaseUrl, baseUrl.trim());
    }
  }

  static Future<void> setPinLocked(bool locked) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPinLocked, locked);
  }

  static Future<void> saveBaseUrl(String baseUrl) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBaseUrl, baseUrl.trim());
  }

  static Future<void> clearCompanySession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kTenantId);
    await prefs.remove(_kStoreCode);
    await prefs.remove(_kOutletName);
    await prefs.remove(_kBusinessType);
    await prefs.remove(_kOwnerName);
    await prefs.remove(_kPhone);
    await prefs.remove(_kCity);
    await prefs.remove(_kEmail);
    await prefs.remove(_kAddress);
    await prefs.remove(_kBankName);
    await prefs.remove(_kBankAccountNumber);
    await prefs.remove(_kBankAccountHolder);
    await prefs.remove(_kQrisMerchantId);
    await prefs.remove(_kQrisStaticPayload);
    await prefs.remove(_kToken);
    await prefs.remove(_kUserName);
    await prefs.remove(_kUserRole);
    await prefs.remove(_kPinLocked);
  }
}
