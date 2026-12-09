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
              defaultValue: 'http://localhost:3000',
            ),
        enableNetwork = enableNetwork ??
            const bool.fromEnvironment(
              'POS_ENABLE_NETWORK',
              defaultValue: false,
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

  Stream<PosOrder> get onOrderCreated => _orderCreatedController.stream;
  Stream<PosOrder> get onOrderStatusUpdated => _orderUpdatedController.stream;
  Stream<Map<String, dynamic>> get onMenuStockChanged =>
      _stockChangedController.stream;

  Map<String, String> _headers(String tenantId, String storeCode) =>
      <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (tenantId.isNotEmpty) 'X-Tenant-ID': tenantId,
        if (storeCode.isNotEmpty) 'X-Store-Code': storeCode,
      };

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
          .setTransports(<String>['websocket'])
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
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }
}
