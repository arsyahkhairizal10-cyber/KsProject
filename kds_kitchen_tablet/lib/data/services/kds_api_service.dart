import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/config/api_config.dart';
import '../../models/kds_models.dart';

/// Layanan REST API KDS multi-tenant yang terhubung ke backend Node.js + PostgreSQL.
///
/// Kontrak endpoint utama:
/// - `POST /api/auth/device-login`
/// - `GET /api/kds/orders`
/// - `GET /api/kds/stations`
/// - `PATCH /api/kds/orders/:orderId/status`
/// - `PATCH /api/kds/orders/:orderId/items/:itemId`
/// - `GET /api/menus`
/// - `PATCH /api/kds/menus/:menuId/stock`
///
/// Seluruh daftar pesanan, stok menu, dan stasiun dimulai dari list kosong `[]`
/// (tanpa data bawaan/fallback palsu) serta aman terhadap response kosong `[]`,
/// payload `null`, maupun kondisi server `Offline`.
class KdsApiService {
  KdsApiService({
    String? baseUrl,
    bool? enableNetwork,
    http.Client? httpClient,
  })  : _customBaseUrl = baseUrl,
        enableNetwork = enableNetwork ??
            const bool.fromEnvironment(
              'KDS_ENABLE_NETWORK',
              defaultValue: true,
            ),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  final String? _customBaseUrl;
  final bool enableNetwork;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  bool _isServerReachable = false;
  List<KitchenTicket> _localTickets = <KitchenTicket>[];
  List<KitchenMenuStock> _localMenuStocks = <KitchenMenuStock>[];
  List<KitchenStationOption> _stations = <KitchenStationOption>[
    const KitchenStationOption(code: 'ALL', name: 'Semua Stasiun'),
  ];

  static const Duration _requestTimeout = Duration(seconds: 4);

  String get baseUrl => _customBaseUrl ?? ApiConfig.baseUrl;

  bool get isServerReachable => _isServerReachable;

  /// Daftar stasiun dapur yang diterima dari server (diawali `Semua Stasiun`).
  List<KitchenStationOption> get stationOptions =>
      List<KitchenStationOption>.unmodifiable(_stations);

  /// 1a. `POST /api/auth/register`
  /// Registrasi bisnis/perusahaan F&B baru secara lengkap (Multi-Tenant SaaS).
  Future<OutletActivationResult> registerBusiness({
    required String outletName,
    required String businessType,
    required String ownerName,
    required String email,
    required String password,
    required String phone,
    required String city,
    required String address,
    required String pinCode,
    required List<Map<String, dynamic>> stations,
    required int initialTableCount,
  }) async {
    if (!enableNetwork) {
      throw Exception('Koneksi jaringan sedang dinonaktifkan.');
    }
    final uri = Uri.parse('$baseUrl/auth/register');
    final response = await _httpClient
        .post(
          uri,
          headers: const <String, String>{
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(<String, dynamic>{
            'outlet_name': outletName.trim(),
            'business_type': businessType.trim(),
            'owner_name': ownerName.trim(),
            'email': email.trim(),
            'password': password,
            'phone': phone.trim(),
            'city': city.trim(),
            'address': address.trim(),
            'pin_code': pinCode.trim(),
            'stations': stations,
            'initial_table_count': initialTableCount,
          }),
        )
        .timeout(const Duration(seconds: 8));

    final decoded = _safeJsonDecode(response.body);
    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        decoded is Map<String, dynamic>) {
      return _parseAndPersistAuthResponse(decoded, fallbackInput: outletName);
    }

    final msg = decoded is Map<String, dynamic>
        ? (decoded['message'] ?? 'Registrasi bisnis gagal.').toString()
        : 'Registrasi bisnis gagal (${response.statusCode}).';
    throw Exception(msg);
  }

  /// 1b. `POST /api/auth/login`
  /// Login akun bisnis menggunakan Email & Password.
  Future<OutletActivationResult> loginBusiness({
    required String email,
    required String password,
  }) async {
    if (!enableNetwork) {
      throw Exception('Koneksi jaringan sedang dinonaktifkan.');
    }
    final uri = Uri.parse('$baseUrl/auth/login');
    final response = await _httpClient
        .post(
          uri,
          headers: const <String, String>{
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(<String, dynamic>{
            'email': email.trim(),
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 8));

    final decoded = _safeJsonDecode(response.body);
    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        decoded is Map<String, dynamic>) {
      return _parseAndPersistAuthResponse(decoded, fallbackInput: email);
    }

    final msg = decoded is Map<String, dynamic>
        ? (decoded['message'] ?? 'Email bisnis atau password tidak cocok.')
            .toString()
        : 'Login gagal (${response.statusCode}).';
    throw Exception(msg);
  }

  /// 1c. `POST /api/auth/device-login`
  /// Mengautentikasi perangkat KDS dengan Kode Toko/Email & PIN 4 digit staf.
  Future<OutletActivationResult> activateOutlet(
    String storeCodeOrEmail,
    String pin,
  ) async {
    final trimmedInput = storeCodeOrEmail.trim();

    if (enableNetwork) {
      final uri = Uri.parse('$baseUrl/auth/device-login');
      final response = await _httpClient
          .post(
            uri,
            headers: ApiConfig.authHeaders(),
            body: jsonEncode(<String, dynamic>{
              'storeCodeOrEmail': trimmedInput,
              'pin': pin.trim(),
            }),
          )
          .timeout(const Duration(seconds: 6));

      final decoded = _safeJsonDecode(response.body);
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          decoded is Map<String, dynamic>) {
        return _parseAndPersistAuthResponse(
          decoded,
          fallbackInput: trimmedInput,
        );
      }

      final msg = decoded is Map<String, dynamic>
          ? (decoded['message'] ??
                  'Kode toko atau PIN 4 digit tidak valid.')
              .toString()
          : 'Aktivasi gagal (${response.statusCode}).';
      throw Exception(msg);
    }

    // Mode pengujian lokal non-jaringan (unit test offline)
    final cafeName = _resolveCafeName(trimmedInput);
    final storeCode = _resolveStoreCode(trimmedInput);
    final email = _resolveEmail(trimmedInput);
    final tenantId = 'tenant-${storeCode.toLowerCase()}';
    final offlineToken = 'local-session-$storeCode';

    await ApiConfig.saveAuthSession(
      token: offlineToken,
      tenantId: tenantId,
      storeCode: storeCode,
    );

    return OutletActivationResult(
      tenantId: tenantId,
      storeCode: storeCode,
      cafeName: cafeName,
      cafeEmail: email,
      cafeAddress: '',
      token: offlineToken,
      stations: stationOptions,
      isServerVerified: false,
    );
  }

  Future<OutletActivationResult> _parseAndPersistAuthResponse(
    Map<String, dynamic> decoded, {
    required String fallbackInput,
  }) async {
    final data = decoded['data'] is Map<String, dynamic>
        ? decoded['data'] as Map<String, dynamic>
        : decoded;

    final outlet = data['outlet'] is Map<String, dynamic>
        ? data['outlet'] as Map<String, dynamic>
        : data;

    final storeCode = (outlet['store_code'] ??
            outlet['storeCode'] ??
            _resolveStoreCode(fallbackInput))
        .toString();
    final tenantId = (data['tenant_id'] ??
            data['tenantId'] ??
            outlet['tenant_id'] ??
            outlet['id'] ??
            'tenant-${storeCode.toLowerCase()}')
        .toString();
    final cafeName = (outlet['outlet_name'] ??
            outlet['cafe_name'] ??
            outlet['cafeName'] ??
            outlet['name'] ??
            _resolveCafeName(fallbackInput))
        .toString();
    final cafeEmail = (outlet['email'] ??
            outlet['cafeEmail'] ??
            _resolveEmail(fallbackInput))
        .toString();
    final cafeAddress =
        (outlet['address'] ?? outlet['cafeAddress'] ?? '').toString();
    final token = (data['token'] ?? data['accessToken'] ?? '').toString();

    final rawStations = _extractList(data, const <String>['stations']);
    _stations = _parseStationOptions(rawStations);

    _isServerReachable = true;
    await ApiConfig.saveAuthSession(
      token: token,
      tenantId: tenantId,
      storeCode: storeCode,
    );

    return OutletActivationResult(
      tenantId: tenantId,
      storeCode: storeCode,
      cafeName: cafeName,
      cafeEmail: cafeEmail,
      cafeAddress: cafeAddress,
      token: token,
      stations: stationOptions,
      isServerVerified: true,
    );
  }

  /// 2. `GET /api/kds/orders`
  /// Mengambil daftar tiket pesanan aktif dari database PostgreSQL.
  Future<List<KitchenTicket>> fetchActiveOrders(
    String tenantId, {
    String? stationId,
    String? storeCode,
  }) async {
    if (enableNetwork) {
      try {
        final queryParams = <String, String>{};
        if (stationId != null && stationId.isNotEmpty && stationId != 'ALL') {
          queryParams['stationId'] = stationId;
        }
        final uri = Uri.parse('$baseUrl/kds/orders').replace(
          queryParameters: queryParams.isEmpty ? null : queryParams,
        );

        final response = await _httpClient
            .get(
              uri,
              headers: ApiConfig.authHeaders(
                tenantId: tenantId,
                storeCode: storeCode,
              ),
            )
            .timeout(_requestTimeout);

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = _safeJsonDecode(response.body);
          final rawList = _extractList(
            decoded,
            const <String>['data', 'orders'],
          );

          final parsed = rawList
              .whereType<Map<String, dynamic>>()
              .map(KitchenTicket.fromJson)
              .toList();

          _localTickets = parsed;
          _syncStationsFromTickets(parsed);
          _isServerReachable = true;
          return List<KitchenTicket>.unmodifiable(
            _localTickets.where((KitchenTicket t) => !t.isCompleted),
          );
        }
      } catch (_) {
        _isServerReachable = false;
      }
    }

    final filtered = _localTickets.where((KitchenTicket ticket) {
      if (ticket.isCompleted) return false;
      if (stationId != null && stationId.isNotEmpty && stationId != 'ALL') {
        return ticket.stationCode == stationId;
      }
      return true;
    }).toList(growable: false);

    return List<KitchenTicket>.unmodifiable(filtered);
  }

  /// 3. `GET /api/kds/stations`
  /// Mengambil daftar stasiun dapur aktif milik tenant dari backend.
  Future<List<KitchenStationOption>> fetchStations(
    String tenantId, {
    String? storeCode,
  }) async {
    if (enableNetwork) {
      try {
        final uri = Uri.parse('$baseUrl/kds/stations');
        final response = await _httpClient
            .get(
              uri,
              headers: ApiConfig.authHeaders(
                tenantId: tenantId,
                storeCode: storeCode,
              ),
            )
            .timeout(_requestTimeout);

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = _safeJsonDecode(response.body);
          final rawList = _extractList(
            decoded,
            const <String>['data', 'stations'],
          );
          _stations = _parseStationOptions(rawList);
          _isServerReachable = true;
        }
      } catch (_) {
        _isServerReachable = false;
      }
    }

    return stationOptions;
  }

  /// 4. `PATCH /api/kds/orders/$orderId/status`
  /// Memperbarui status pesanan (`QUEUED`, `COOKING`, `COMPLETED`).
  Future<KitchenTicket?> updateOrderStatus(
    String orderId,
    String newStatus, {
    String? tenantId,
    String? storeCode,
  }) async {
    final normalizedId = orderId.replaceFirst('#', '').trim();
    final targetStatus = KitchenTicketStatus.fromApi(newStatus);
    KitchenTicket? updatedTicket;

    final idx = _localTickets.indexWhere(
      (KitchenTicket t) =>
          t.id == normalizedId ||
          t.orderCode.replaceFirst('#', '') == normalizedId,
    );

    if (idx != -1) {
      final current = _localTickets[idx];
      final updatedItems = targetStatus == KitchenTicketStatus.completed
          ? current.items
              .map(
                (KitchenTicketItem item) => item.copyWith(
                  status: KitchenTicketStatus.completed,
                  isCompleted: true,
                ),
              )
              .toList(growable: false)
          : current.items;

      updatedTicket = current.copyWith(
        status: targetStatus,
        items: updatedItems,
      );
      _localTickets[idx] = updatedTicket;
    }

    if (enableNetwork) {
      try {
        final uri = Uri.parse('$baseUrl/kds/orders/$normalizedId/status');
        final response = await _httpClient
            .patch(
              uri,
              headers: ApiConfig.authHeaders(
                tenantId: tenantId,
                storeCode: storeCode,
              ),
              body: jsonEncode(<String, dynamic>{
                'status': targetStatus.apiValue,
              }),
            )
            .timeout(_requestTimeout);

        if (response.statusCode >= 200 && response.statusCode < 300) {
          _isServerReachable = true;
          final decoded = _safeJsonDecode(response.body);
          final map = (decoded is Map<String, dynamic> &&
                  decoded['data'] is Map<String, dynamic>)
              ? decoded['data'] as Map<String, dynamic>
              : (decoded is Map<String, dynamic> ? decoded : null);
          if (map != null && (map['orderCode'] != null || map['id'] != null)) {
            updatedTicket = KitchenTicket.fromJson(map);
            if (idx != -1) {
              _localTickets[idx] = updatedTicket;
            }
          }
        }
      } catch (_) {
        _isServerReachable = false;
      }
    }

    return updatedTicket;
  }

  /// 5. `PATCH /api/kds/orders/$orderId/items/$itemId`
  /// Mencatat status check-off item individual (`isCompleted`) ke backend.
  Future<KitchenTicket?> toggleItemCheckOff(
    String orderId,
    String itemId,
    bool isCompleted, {
    String? tenantId,
    String? storeCode,
  }) async {
    final normalizedId = orderId.replaceFirst('#', '').trim();
    KitchenTicket? updatedTicket;

    final idx = _localTickets.indexWhere(
      (KitchenTicket t) =>
          t.id == normalizedId ||
          t.orderCode.replaceFirst('#', '') == normalizedId,
    );

    if (idx != -1) {
      final current = _localTickets[idx];
      final updatedItems = current.items.map((KitchenTicketItem item) {
        if (item.id != itemId) return item;
        return item.copyWith(
          isCompleted: isCompleted,
          status: isCompleted
              ? KitchenTicketStatus.completed
              : KitchenTicketStatus.cooking,
        );
      }).toList(growable: false);

      final nextStatus = isCompleted && current.isWaiting
          ? KitchenTicketStatus.cooking
          : current.status;

      updatedTicket = current.copyWith(
        status: nextStatus,
        items: updatedItems,
      );
      _localTickets[idx] = updatedTicket;
    }

    if (enableNetwork) {
      try {
        final uri =
            Uri.parse('$baseUrl/kds/orders/$normalizedId/items/$itemId');
        final response = await _httpClient
            .patch(
              uri,
              headers: ApiConfig.authHeaders(
                tenantId: tenantId,
                storeCode: storeCode,
              ),
              body: jsonEncode(<String, dynamic>{
                'isCompleted': isCompleted,
                'is_completed': isCompleted,
              }),
            )
            .timeout(_requestTimeout);

        if (response.statusCode >= 200 && response.statusCode < 300) {
          _isServerReachable = true;
        }
      } catch (_) {
        _isServerReachable = false;
      }
    }

    return updatedTicket;
  }

  /// 6. `GET /api/menus`
  /// Mengambil daftar menu & status stok outlet untuk halaman Kendali Stok Menu.
  Future<List<KitchenMenuStock>> fetchMenus(
    String tenantId, {
    String? storeCode,
  }) async {
    if (enableNetwork) {
      try {
        final uri = Uri.parse('$baseUrl/menus');
        final response = await _httpClient
            .get(
              uri,
              headers: ApiConfig.authHeaders(
                tenantId: tenantId,
                storeCode: storeCode,
              ),
            )
            .timeout(_requestTimeout);

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = _safeJsonDecode(response.body);
          final rawList = _extractList(
            decoded,
            const <String>['data', 'menus'],
          );

          _localMenuStocks = rawList
              .whereType<Map<String, dynamic>>()
              .map(KitchenMenuStock.fromJson)
              .toList();
          _isServerReachable = true;
        }
      } catch (_) {
        _isServerReachable = false;
      }
    }

    return List<KitchenMenuStock>.unmodifiable(_localMenuStocks);
  }

  /// Alias kompatibilitas untuk [fetchMenus].
  Future<List<KitchenMenuStock>> fetchMenuStock(
    String tenantId, {
    String? storeCode,
  }) {
    return fetchMenus(tenantId, storeCode: storeCode);
  }

  /// 7. `PATCH /api/kds/menus/$menuId/stock`
  /// Mengubah status ketersediaan menu (`Tersedia` / `Habis`) oleh Kepala Koki.
  Future<KitchenMenuStock> toggleMenuStock(
    String menuId,
    bool isAvailable, {
    String? tenantId,
    String? storeCode,
  }) async {
    KitchenMenuStock? updatedMenu;
    final idx =
        _localMenuStocks.indexWhere((KitchenMenuStock m) => m.menuId == menuId);

    if (idx != -1) {
      updatedMenu = _localMenuStocks[idx].copyWith(isAvailable: isAvailable);
      _localMenuStocks[idx] = updatedMenu;
    }

    if (enableNetwork) {
      try {
        final uri = Uri.parse('$baseUrl/kds/menus/$menuId/stock');
        final response = await _httpClient
            .patch(
              uri,
              headers: ApiConfig.authHeaders(
                tenantId: tenantId,
                storeCode: storeCode,
              ),
              body: jsonEncode(<String, dynamic>{
                'isAvailable': isAvailable,
                'is_available': isAvailable,
              }),
            )
            .timeout(_requestTimeout);

        if (response.statusCode >= 200 && response.statusCode < 300) {
          _isServerReachable = true;
        }
      } catch (_) {
        _isServerReachable = false;
      }
    }

    return updatedMenu ??
        KitchenMenuStock(
          menuId: menuId,
          menuName: menuId,
          stationName: 'Dapur',
          isAvailable: isAvailable,
        );
  }

  /// Alias kompatibilitas untuk [toggleMenuStock].
  Future<KitchenMenuStock> updateMenuStock(
    String menuId,
    bool isAvailable, {
    String? tenantId,
    String? storeCode,
  }) {
    return toggleMenuStock(
      menuId,
      isAvailable,
      tenantId: tenantId,
      storeCode: storeCode,
    );
  }

  /// Sinkronisasi tiket masuk dari WebSocket ke cache lokal.
  void upsertCachedTicket(KitchenTicket ticket) {
    final idx = _localTickets.indexWhere(
      (KitchenTicket t) => t.id == ticket.id || t.orderCode == ticket.orderCode,
    );
    if (idx != -1) {
      _localTickets[idx] = ticket;
    } else {
      _localTickets.insert(0, ticket);
    }
    _syncStationsFromTickets(<KitchenTicket>[ticket]);
  }

  void _syncStationsFromTickets(List<KitchenTicket> tickets) {
    final existingCodes =
        _stations.map((KitchenStationOption s) => s.code).toSet();
    final updated = List<KitchenStationOption>.from(_stations);
    for (final ticket in tickets) {
      final code = ticket.stationCode.trim();
      if (code.isNotEmpty && code != 'ALL' && !existingCodes.contains(code)) {
        existingCodes.add(code);
        updated.add(
          KitchenStationOption(
            code: code,
            name: ticket.stationName.trim().isEmpty
                ? code
                : ticket.stationName.trim(),
          ),
        );
      }
    }
    _stations = updated;
  }

  List<KitchenStationOption> _parseStationOptions(List<dynamic> rawStations) {
    final seen = <String>{'ALL'};
    final result = <KitchenStationOption>[
      const KitchenStationOption(code: 'ALL', name: 'Semua Stasiun'),
    ];
    for (final item in rawStations) {
      if (item is! Map<String, dynamic>) continue;
      final code = (item['code'] ?? item['stationCode'] ?? item['id'] ?? '')
          .toString()
          .trim();
      final name = (item['name'] ?? item['stationName'] ?? code)
          .toString()
          .trim();
      if (code.isEmpty || seen.contains(code)) continue;
      seen.add(code);
      result.add(KitchenStationOption(code: code, name: name));
    }
    return result;
  }

  /// Dekode JSON defensif agar body kosong/non-JSON tidak melempar exception.
  dynamic _safeJsonDecode(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    try {
      return jsonDecode(trimmed);
    } catch (_) {
      return null;
    }
  }

  /// Ekstraksi list defensif agar response `[]`, `null`, atau map bersarang
  /// tidak pernah menyebabkan `TypeError: elements is not iterable`.
  List<dynamic> _extractList(dynamic decoded, List<String> keys) {
    if (decoded is List<dynamic>) return decoded;
    if (decoded is Map<String, dynamic>) {
      for (final key in keys) {
        final candidate = decoded[key];
        if (candidate is List<dynamic>) return candidate;
        if (candidate is Map<String, dynamic>) {
          for (final nestedKey in keys) {
            final nested = candidate[nestedKey];
            if (nested is List<dynamic>) return nested;
          }
        }
      }
    }
    return const <dynamic>[];
  }

  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  String _resolveCafeName(String rawInput) {
    if (rawInput.contains('@')) {
      final localPart = rawInput.split('@').first;
      final words = localPart
          .split(RegExp(r'[._\-]+'))
          .where((String w) => w.isNotEmpty)
          .map(
            (String w) => w.length > 1
                ? '${w[0].toUpperCase()}${w.substring(1)}'
                : w.toUpperCase(),
          )
          .toList();
      if (words.isNotEmpty) return words.join(' ');
    }
    return rawInput.toUpperCase();
  }

  String _resolveStoreCode(String rawInput) {
    if (!rawInput.contains('@')) {
      return rawInput.toUpperCase();
    }
    final hash = (rawInput.hashCode.abs() % 9000) + 1000;
    return 'KS-$hash';
  }

  String _resolveEmail(String rawInput) {
    return rawInput.contains('@') ? rawInput.toLowerCase() : '';
  }
}
