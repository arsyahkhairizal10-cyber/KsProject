import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../models/pos_models.dart';

class PosApiService {
  PosApiService({
    String? baseUrl,
    bool? enableNetwork,
    http.Client? httpClient,
  })  : baseUrl = baseUrl ??
            const String.fromEnvironment(
              'POS_API_BASE_URL',
              defaultValue: 'https://ksproject-production.up.railway.app',
            ),
        enableNetwork = enableNetwork ??
            const bool.fromEnvironment(
              'POS_ENABLE_NETWORK',
              defaultValue: true,
            ),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  final String baseUrl;
  final bool enableNetwork;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  io.Socket? _socket;
  final ValueNotifier<bool> isConnectedNotifier = ValueNotifier<bool>(false);

  final StreamController<PosOrder> _orderCreatedController =
      StreamController<PosOrder>.broadcast();
  final StreamController<PosOrder> _orderUpdatedController =
      StreamController<PosOrder>.broadcast();
  final StreamController<Map<String, dynamic>> _stockChangedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _stationLoadController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<PosOrder> get onOrderCreated => _orderCreatedController.stream;
  Stream<PosOrder> get onOrderStatusUpdated => _orderUpdatedController.stream;
  Stream<Map<String, dynamic>> get onMenuStockChanged =>
      _stockChangedController.stream;
  Stream<Map<String, dynamic>> get onStationLoadUpdated =>
      _stationLoadController.stream;

  Map<String, String> _headers(String tenantId, String storeCode) =>
      <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (tenantId.isNotEmpty) 'X-Tenant-ID': tenantId,
        if (storeCode.isNotEmpty) 'X-Store-Code': storeCode,
      };

  Future<bool> checkServerHealth() async {
    if (!enableNetwork) return false;
    try {
      final res = await _httpClient
          .get(Uri.parse('$baseUrl/api/health'))
          .timeout(const Duration(seconds: 3));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<PosOutletSession> registerBusiness({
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
    final res = await _httpClient
        .post(
          Uri.parse('$baseUrl/api/auth/register'),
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

    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 200 &&
        res.statusCode < 300 &&
        decoded is Map<String, dynamic>) {
      return PosOutletSession.fromAuthResponse(decoded);
    }
    final msg = decoded is Map<String, dynamic>
        ? (decoded['message'] ?? 'Registrasi bisnis gagal.').toString()
        : 'Registrasi bisnis gagal (${res.statusCode}).';
    throw Exception(msg);
  }

  Future<PosOutletSession> loginBusiness({
    required String email,
    required String password,
  }) async {
    if (!enableNetwork) {
      throw Exception('Koneksi jaringan sedang dinonaktifkan.');
    }
    final res = await _httpClient
        .post(
          Uri.parse('$baseUrl/api/auth/login'),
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

    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 200 &&
        res.statusCode < 300 &&
        decoded is Map<String, dynamic>) {
      return PosOutletSession.fromAuthResponse(decoded);
    }
    final msg = decoded is Map<String, dynamic>
        ? (decoded['message'] ?? 'Login gagal.').toString()
        : 'Login gagal (${res.statusCode}).';
    throw Exception(msg);
  }

  Future<PosOutletSession?> deviceLogin({
    required String storeCodeOrEmail,
    required String pin,
  }) async {
    if (!enableNetwork) return null;
    final res = await _httpClient
        .post(
          Uri.parse('$baseUrl/api/auth/device-login'),
          headers: const <String, String>{
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(<String, dynamic>{
            'storeCodeOrEmail': storeCodeOrEmail.trim(),
            'pin': pin.trim(),
          }),
        )
        .timeout(const Duration(seconds: 6));

    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 200 &&
        res.statusCode < 300 &&
        decoded is Map<String, dynamic>) {
      return PosOutletSession.fromAuthResponse(decoded);
    }
    final msg = decoded is Map<String, dynamic>
        ? (decoded['message'] ?? 'Login PIN gagal.').toString()
        : 'Login PIN gagal (${res.statusCode}).';
    throw Exception(msg);
  }

  Future<PosOutletSession?> fetchTenantProfile(
    String tenantId,
    String storeCode,
  ) async {
    if (!enableNetwork || tenantId.isEmpty) return null;
    try {
      final res = await _httpClient
          .get(
            Uri.parse('$baseUrl/api/tenant/profile'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosOutletSession.fromAuthResponse(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<PosOutletSession?> updateTenantProfile({
    required String tenantId,
    required String storeCode,
    required String outletName,
    required String businessType,
    required String ownerName,
    required String phone,
    required String city,
    required String address,
    String? bankName,
    String? bankAccountNumber,
    String? bankAccountHolder,
    String? qrisMerchantId,
    String? qrisStaticPayload,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return null;
    try {
      final res = await _httpClient
          .patch(
            Uri.parse('$baseUrl/api/tenant/profile'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{
              'outlet_name': outletName.trim(),
              'business_type': businessType.trim(),
              'owner_name': ownerName.trim(),
              'phone': phone.trim(),
              'city': city.trim(),
              'address': address.trim(),
              if (bankName != null) 'bank_name': bankName.trim(),
              if (bankAccountNumber != null)
                'bank_account_number': bankAccountNumber.trim(),
              if (bankAccountHolder != null)
                'bank_account_holder': bankAccountHolder.trim(),
              if (qrisMerchantId != null)
                'qris_merchant_id': qrisMerchantId.trim(),
              if (qrisStaticPayload != null)
                'qris_static_payload': qrisStaticPayload
                    .replaceAll(RegExp(r'[\r\n\t]+'), '')
                    .trim(),
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosOutletSession.fromAuthResponse(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<PosStaffMember>> fetchStaff(
    String tenantId,
    String storeCode,
  ) async {
    if (!enableNetwork || tenantId.isEmpty) return const <PosStaffMember>[];
    try {
      final res = await _httpClient
          .get(
            Uri.parse('$baseUrl/api/staff'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .map(PosStaffMember.fromJson)
              .toList();
        }
      }
    } catch (_) {}
    return const <PosStaffMember>[];
  }

  Future<PosStaffMember?> createStaff({
    required String tenantId,
    required String storeCode,
    required String name,
    required String role,
    required String pinCode,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return null;
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$baseUrl/api/staff'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{
              'tenant_id': tenantId,
              'name': name.trim(),
              'role': role,
              'pin_code': pinCode.trim(),
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosStaffMember.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<bool> deleteStaff({
    required String tenantId,
    required String storeCode,
    required String staffId,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return false;
    try {
      final res = await _httpClient
          .delete(
            Uri.parse('$baseUrl/api/staff/$staffId'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<PosStation?> createStation({
    required String tenantId,
    required String storeCode,
    required String code,
    required String name,
    required int avgPrepMinutes,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return null;
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$baseUrl/api/stations'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{
              'tenant_id': tenantId,
              'code': code.trim().toUpperCase(),
              'name': name.trim(),
              'avg_prep_minutes': avgPrepMinutes,
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosStation.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<bool> deleteStation({
    required String tenantId,
    required String storeCode,
    required String stationId,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return false;
    try {
      final res = await _httpClient
          .delete(
            Uri.parse('$baseUrl/api/stations/$stationId'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteTable({
    required String tenantId,
    required String storeCode,
    required String tableId,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return false;
    try {
      final res = await _httpClient
          .delete(
            Uri.parse('$baseUrl/api/tables/$tableId'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<List<PosTableQr>> fetchTables(
    String tenantId,
    String storeCode,
  ) async {
    if (!enableNetwork || tenantId.isEmpty) return const <PosTableQr>[];
    try {
      final res = await _httpClient
          .get(
            Uri.parse('$baseUrl/api/tables'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .map(PosTableQr.fromJson)
              .toList();
        }
      }
    } catch (_) {}
    return const <PosTableQr>[];
  }

  Future<PosTableQr?> createTable({
    required String tenantId,
    required String storeCode,
    required String tableNumber,
    required int capacity,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return null;
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$baseUrl/api/tables'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{
              'tenant_id': tenantId,
              'store_code': storeCode,
              'table_number': tableNumber,
              'capacity': capacity,
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosTableQr.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<PosMenu?> createMenu({
    required String tenantId,
    required String storeCode,
    required String name,
    required String category,
    required int price,
    required int prepMinutes,
    String? stationId,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return null;
    try {
      final res = await _httpClient
          .post(
            Uri.parse('$baseUrl/api/menus'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{
              'tenant_id': tenantId,
              'name': name,
              'category': category,
              'price': price,
              'prep_minutes': prepMinutes,
              if (stationId != null && stationId.isNotEmpty)
                'station_id': stationId,
              'is_available': true,
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosMenu.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<PosMenu?> updateMenu({
    required String tenantId,
    required String storeCode,
    required String menuId,
    required String name,
    required String category,
    required int price,
    required int prepMinutes,
    String? stationId,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return null;
    try {
      final res = await _httpClient
          .patch(
            Uri.parse('$baseUrl/api/menus/$menuId'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{
              'name': name,
              'category': category,
              'price': price,
              'prep_minutes': prepMinutes,
              if (stationId != null && stationId.isNotEmpty)
                'station_id': stationId,
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosMenu.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<bool> deleteMenu({
    required String tenantId,
    required String storeCode,
    required String menuId,
  }) async {
    if (!enableNetwork || tenantId.isEmpty) return true;
    try {
      final res = await _httpClient
          .delete(
            Uri.parse('$baseUrl/api/menus/$menuId'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<List<PosMenu>> fetchMenus(String tenantId, String storeCode) async {
    if (!enableNetwork || tenantId.isEmpty) return const <PosMenu>[];
    try {
      final res = await _httpClient
          .get(
            Uri.parse('$baseUrl/api/menus'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .map(PosMenu.fromJson)
              .toList();
        }
      }
    } catch (_) {}
    return const <PosMenu>[];
  }

  Future<List<PosStation>> fetchStations(
    String tenantId,
    String storeCode,
  ) async {
    if (!enableNetwork || tenantId.isEmpty) return const <PosStation>[];
    try {
      final res = await _httpClient
          .get(
            Uri.parse('$baseUrl/api/stations'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .map(PosStation.fromJson)
              .toList();
        }
      }
    } catch (_) {}
    return const <PosStation>[];
  }

  Future<List<PosOrder>> fetchOrders(String tenantId, String storeCode) async {
    if (!enableNetwork || tenantId.isEmpty) return const <PosOrder>[];
    try {
      final res = await _httpClient
          .get(
            Uri.parse('$baseUrl/api/orders'),
            headers: _headers(tenantId, storeCode),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .map(PosOrder.fromJson)
              .toList();
        }
      }
    } catch (_) {}
    return const <PosOrder>[];
  }

  Future<PosOrder?> createWalkInOrder({
    required String tenantId,
    required String storeCode,
    required String customerName,
    required String tableLabel,
    required String paymentMethod,
    required List<PosCartItem> items,
  }) async {
    if (!enableNetwork || items.isEmpty) return null;
    try {
      final total = items.fold<int>(0, (s, e) => s + e.lineTotal);
      final res = await _httpClient
          .post(
            Uri.parse('$baseUrl/api/public/orders'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{
              'tenant_id': tenantId,
              'store_code': storeCode,
              'table_label': tableLabel,
              'customer_name': customerName.trim(),
              'payment_method': paymentMethod,
              'order_source': 'POS',
              'total_amount': total,
              'items': items
                  .map(
                    (e) => <String, dynamic>{
                      'menu_id': e.menu.id,
                      'quantity': e.quantity,
                      'note': e.note.trim().isEmpty ? null : e.note.trim(),
                    },
                  )
                  .toList(),
            }),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosOrder.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<PosOrder?> updateOrderStatus({
    required String tenantId,
    required String storeCode,
    required String orderId,
    required String status,
  }) async {
    if (!enableNetwork) return null;
    try {
      final res = await _httpClient
          .patch(
            Uri.parse('$baseUrl/api/orders/$orderId/status'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{'status': status}),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          return PosOrder.fromJson(decoded);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<bool> toggleMenuStock({
    required String tenantId,
    required String storeCode,
    required String menuId,
    required bool isAvailable,
  }) async {
    if (!enableNetwork) return true;
    try {
      final res = await _httpClient
          .patch(
            Uri.parse('$baseUrl/api/menus/$menuId/stock'),
            headers: _headers(tenantId, storeCode),
            body: jsonEncode(<String, dynamic>{'is_available': isAvailable}),
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  void connectRealtime({required String tenantId, required String storeCode}) {
    if (!enableNetwork || tenantId.isEmpty) {
      isConnectedNotifier.value = false;
      return;
    }
    disconnectRealtime();
    final socket = io.io(
      baseUrl,
      io.OptionBuilder()
          .setTransports(<String>['websocket', 'polling'])
          .disableAutoConnect()
          .enableReconnection()
          .setExtraHeaders(_headers(tenantId, storeCode))
          .build(),
    );

    socket.onConnect((_) {
      isConnectedNotifier.value = true;
      socket.emit('join_tenant_room', <String, dynamic>{
        'tenant_id': tenantId,
        'role': 'POS',
      });
    });
    socket.onDisconnect((_) => isConnectedNotifier.value = false);
    socket.onConnectError((_) => isConnectedNotifier.value = false);

    socket.on('order:created', (dynamic payload) {
      if (payload is Map<String, dynamic> && !_orderCreatedController.isClosed) {
        _orderCreatedController.add(PosOrder.fromJson(payload));
      }
    });
    socket.on('order:status_updated', (dynamic payload) {
      if (payload is Map<String, dynamic> && !_orderUpdatedController.isClosed) {
        _orderUpdatedController.add(PosOrder.fromJson(payload));
      }
    });
    socket.on('menu:stock_changed', (dynamic payload) {
      if (payload is Map<String, dynamic> && !_stockChangedController.isClosed) {
        _stockChangedController.add(payload);
      }
    });
    socket.on('station:load_updated', (dynamic payload) {
      if (payload is Map<String, dynamic> && !_stationLoadController.isClosed) {
        _stationLoadController.add(payload);
      }
    });

    _socket = socket;
    socket.connect();
  }

  void disconnectRealtime() {
    _socket?.clearListeners();
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    isConnectedNotifier.value = false;
  }

  void dispose() {
    disconnectRealtime();
    isConnectedNotifier.dispose();
    _orderCreatedController.close();
    _orderUpdatedController.close();
    _stockChangedController.close();
    _stationLoadController.close();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }
}
