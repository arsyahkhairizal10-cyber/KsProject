import 'package:shared_preferences/shared_preferences.dart';

/// Konfigurasi environment, endpoint REST API, WebSocket URL, dan sesi
/// autentikasi multi-tenant untuk aplikasi `kds_kitchen_tablet` (WBS 1.3.4 / 1.3.7).
class ApiConfig {
  static const String _prefBaseUrl = 'kds_api_base_url';
  static const String _prefSocketUrl = 'kds_socket_url';
  static const String prefToken = 'token';
  static const String prefTenantId = 'tenant_id';
  static const String prefStoreCode = 'store_code';

  static const String defaultBaseUrl = String.fromEnvironment(
    'KDS_API_BASE_URL',
    defaultValue: 'https://ksproject-production.up.railway.app/api',
  );

  static const String defaultSocketUrl = String.fromEnvironment(
    'KDS_SOCKET_URL',
    defaultValue: 'https://ksproject-production.up.railway.app',
  );

  static bool _isLocalhostUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('://localhost') || lower.contains('://127.0.0.1');
  }

  static String _baseUrl = defaultBaseUrl;
  static String _socketUrl = defaultSocketUrl;
  static String? _authToken;
  static String? _tenantId;
  static String? _storeCode;

  /// Base URL REST API backend Node.js (default cloud Railway HTTPS).
  static String get baseUrl => _baseUrl;

  /// Base URL Socket.IO backend Node.js (default cloud Railway HTTPS).
  static String get socketUrl => _socketUrl;

  /// Token JWT aktif yang tersimpan di perangkat.
  static String? get authToken => _authToken;

  /// ID tenant aktif untuk isolasi multi-tenant (`X-Tenant-ID`).
  static String? get tenantId => _tenantId;

  /// Kode toko aktif yang tertaut (`X-Store-Code`).
  static String? get storeCode => _storeCode;

  /// Nama room Socket.IO khusus KDS per tenant (`tenant_${tenantId}_kds`).
  static String kdsRoomName(String tenantId) {
    final normalized = tenantId.trim();
    return normalized.isEmpty ? 'tenant_default_kds' : 'tenant_${normalized}_kds';
  }

  /// Memuat konfigurasi URL server dan sesi autentikasi tersimpan dari [SharedPreferences].
  static Future<void> loadSavedConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedBase = prefs.getString(_prefBaseUrl)?.trim() ?? '';
      final savedSocket = prefs.getString(_prefSocketUrl)?.trim() ?? '';
      if (savedBase.isNotEmpty &&
          !(_isLocalhostUrl(savedBase) && !_isLocalhostUrl(defaultBaseUrl))) {
        _baseUrl = _trimTrailingSlash(savedBase);
      } else {
        _baseUrl = _trimTrailingSlash(defaultBaseUrl);
        await prefs.setString(_prefBaseUrl, _baseUrl);
      }
      if (savedSocket.isNotEmpty &&
          !(_isLocalhostUrl(savedSocket) &&
              !_isLocalhostUrl(defaultSocketUrl))) {
        _socketUrl = _trimTrailingSlash(savedSocket);
      } else {
        _socketUrl = _trimTrailingSlash(defaultSocketUrl);
        await prefs.setString(_prefSocketUrl, _socketUrl);
      }
      _authToken = prefs.getString(prefToken);
      _tenantId = prefs.getString(prefTenantId);
      _storeCode = prefs.getString(prefStoreCode);
    } catch (_) {
      // Gunakan konfigurasi default jika penyimpanan lokal sementara tidak tersedia.
    }
  }

  /// Menyimpan URL server kustom (misalnya IP LAN server lokal dapur).
  static Future<void> saveServerUrls({
    required String baseUrl,
    required String socketUrl,
  }) async {
    _baseUrl = _trimTrailingSlash(baseUrl.trim());
    _socketUrl = _trimTrailingSlash(socketUrl.trim());
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefBaseUrl, _baseUrl);
      await prefs.setString(_prefSocketUrl, _socketUrl);
    } catch (_) {
      // Abaikan jika penyimpanan sementara tidak tersedia.
    }
  }

  /// Menyimpan `token`, `tenant_id`, dan `store_code` ke [SharedPreferences]
  /// saat aktivasi / login outlet berhasil.
  static Future<void> saveAuthSession({
    required String token,
    required String tenantId,
    required String storeCode,
  }) async {
    _authToken = token;
    _tenantId = tenantId;
    _storeCode = storeCode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefToken, token);
      await prefs.setString(prefTenantId, tenantId);
      await prefs.setString(prefStoreCode, storeCode);
    } catch (_) {
      // Abaikan jika penyimpanan sementara tidak tersedia.
    }
  }

  /// Menghapus token dan identitas tenant dari [SharedPreferences] saat Logout Outlet.
  static Future<void> clearAuthSession() async {
    _authToken = null;
    _tenantId = null;
    _storeCode = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(prefToken);
      await prefs.remove(prefTenantId);
      await prefs.remove(prefStoreCode);
    } catch (_) {
      // Abaikan jika penyimpanan sementara tidak tersedia.
    }
  }

  /// Mengembalikan header HTTP multi-tenant lengkap dengan:
  /// - `Authorization: Bearer <token>`
  /// - `X-Tenant-ID: <tenantId>`
  /// - `X-Store-Code: <storeCode>`
  static Map<String, String> authHeaders({
    String? token,
    String? tenantId,
    String? storeCode,
  }) {
    final effectiveToken = (token ?? _authToken ?? '').trim();
    final effectiveTenant = (tenantId ?? _tenantId ?? '').trim();
    final effectiveStore = (storeCode ?? _storeCode ?? '').trim();
    return <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (effectiveToken.isNotEmpty) 'Authorization': 'Bearer $effectiveToken',
      if (effectiveTenant.isNotEmpty) 'X-Tenant-ID': effectiveTenant,
      if (effectiveStore.isNotEmpty) 'X-Store-Code': effectiveStore,
    };
  }

  static String _trimTrailingSlash(String url) {
    return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }
}
