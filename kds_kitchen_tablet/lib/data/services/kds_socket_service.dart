import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../../core/config/api_config.dart';
import '../../models/kds_models.dart';

/// Payload event `menu:stock_changed` dari WebSocket backend.
class MenuStockChangeEvent {
  const MenuStockChangeEvent({
    required this.menuId,
    required this.isAvailable,
  });

  final String menuId;
  final bool isAvailable;
}

/// Payload event `station:load_updated` dari WebSocket Balancing Engine.
class KdsStationLoadEvent {
  const KdsStationLoadEvent({
    required this.estimatedWaitMinutes,
    required this.activeOrdersCount,
    this.queuedCount = 0,
    this.cookingCount = 0,
  });

  final int estimatedWaitMinutes;
  final int activeOrdersCount;
  final int queuedCount;
  final int cookingCount;
}

/// Servis Real-Time WebSocket (Socket.IO) multi-tenant untuk KDS Dapur (WBS 1.3.4 / 1.3.7).
///
/// - Terhubung ke [ApiConfig.socketUrl] dengan header multi-tenant
///   `X-Tenant-ID`, `X-Store-Code`, dan `Authorization`.
/// - Bergabung ke room khusus KDS per tenant: `tenant_${tenantId}_kds`.
/// - Mendengarkan event `order:new`, `order:status_updated`, dan `menu:stock_changed`.
/// - Mendukung emit `order:status_updated` & `menu:stock_changed` ke server.
/// - Menyediakan callback `onConnectionChanged`, [isConnectedNotifier], dan
///   [connectionStream] untuk indikator `Online` / `Offline` di navbar atas.
class KdsSocketService {
  KdsSocketService({
    bool? enableRealtime,
  }) : enableRealtime = enableRealtime ??
            const bool.fromEnvironment(
              'KDS_ENABLE_NETWORK',
              defaultValue: true,
            );

  final bool enableRealtime;

  io.Socket? _socket;
  String _activeTenantId = '';
  ValueChanged<bool>? _onConnectionChanged;

  final ValueNotifier<bool> isConnectedNotifier = ValueNotifier<bool>(false);

  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();
  final StreamController<KitchenTicket> _orderNewController =
      StreamController<KitchenTicket>.broadcast();
  final StreamController<KitchenTicket> _orderStatusController =
      StreamController<KitchenTicket>.broadcast();
  final StreamController<MenuStockChangeEvent> _menuStockController =
      StreamController<MenuStockChangeEvent>.broadcast();
  final StreamController<KdsStationLoadEvent> _stationLoadController =
      StreamController<KdsStationLoadEvent>.broadcast();

  bool get isConnected => isConnectedNotifier.value;

  Stream<bool> get connectionStream => _connectionController.stream;

  Stream<KitchenTicket> get onOrderNew => _orderNewController.stream;

  Stream<KitchenTicket> get onOrderStatusUpdated =>
      _orderStatusController.stream;

  Stream<MenuStockChangeEvent> get onMenuStockChanged =>
      _menuStockController.stream;

  Stream<KdsStationLoadEvent> get onStationLoadUpdated =>
      _stationLoadController.stream;

  /// Membuka koneksi Socket.IO ke [ApiConfig.socketUrl] dan bergabung ke room
  /// `tenant_${tenantId}_kds`.
  void connect({
    required String tenantId,
    String? storeCode,
    String? token,
    String? socketUrl,
    ValueChanged<bool>? onConnectionChanged,
  }) {
    _activeTenantId = tenantId.trim();
    _onConnectionChanged = onConnectionChanged;

    if (!enableRealtime) {
      _setConnected(false);
      return;
    }

    disconnect();

    final effectiveUrl = socketUrl ?? ApiConfig.socketUrl;
    final effectiveToken = (token ?? ApiConfig.authToken ?? '').trim();
    final effectiveStore = (storeCode ?? ApiConfig.storeCode ?? '').trim();
    final roomName = ApiConfig.kdsRoomName(_activeTenantId);

    final optionBuilder = io.OptionBuilder()
        .setTransports(<String>['websocket', 'polling'])
        .disableAutoConnect()
        .enableReconnection()
        .setReconnectionDelay(2000)
        .setExtraHeaders(
          ApiConfig.authHeaders(
            token: effectiveToken,
            tenantId: _activeTenantId,
            storeCode: effectiveStore,
          ),
        );

    optionBuilder.setAuth(<String, dynamic>{
      if (effectiveToken.isNotEmpty) 'token': effectiveToken,
      if (_activeTenantId.isNotEmpty) 'tenant_id': _activeTenantId,
      if (effectiveStore.isNotEmpty) 'store_code': effectiveStore,
      'room': roomName,
    });

    final socket = io.io(effectiveUrl, optionBuilder.build());

    socket.onConnect((_) {
      _setConnected(true);
      socket.emit('join_tenant_room', <String, dynamic>{
        'room': roomName,
        'tenant_id': _activeTenantId,
        'store_code': effectiveStore,
        'role': 'KDS',
      });
    });

    socket.onDisconnect((_) => _setConnected(false));
    socket.onConnectError((_) => _setConnected(false));
    socket.onError((_) => _setConnected(false));

    socket.on('order:new', (dynamic payload) {
      final ticket = _parseTicketPayload(payload);
      if (ticket != null && !_orderNewController.isClosed) {
        _orderNewController.add(ticket);
      }
    });

    socket.on('order:status_updated', (dynamic payload) {
      final ticket = _parseTicketPayload(payload);
      if (ticket != null && !_orderStatusController.isClosed) {
        _orderStatusController.add(ticket);
      }
    });

    socket.on('menu:stock_changed', (dynamic payload) {
      final event = _parseMenuStockPayload(payload);
      if (event != null && !_menuStockController.isClosed) {
        _menuStockController.add(event);
      }
    });

    socket.on('station:load_updated', (dynamic payload) {
      if (payload is Map<String, dynamic> && !_stationLoadController.isClosed) {
        final wait = payload['estimated_wait_minutes'];
        final active = payload['active_orders_count'];
        final queued = payload['queued_count'];
        final cooking = payload['cooking_count'];
        _stationLoadController.add(
          KdsStationLoadEvent(
            estimatedWaitMinutes:
                wait is num ? wait.toInt() : int.tryParse('$wait') ?? 0,
            activeOrdersCount:
                active is num ? active.toInt() : int.tryParse('$active') ?? 0,
            queuedCount:
                queued is num ? queued.toInt() : int.tryParse('$queued') ?? 0,
            cookingCount: cooking is num
                ? cooking.toInt()
                : int.tryParse('$cooking') ?? 0,
          ),
        );
      }
    });

    _socket = socket;
    socket.connect();
  }

  /// Mengirim event `order:status_updated` ke server Socket.IO saat koki
  /// menekan tombol `MULAI MASAK` atau `SELESAI`.
  void emitOrderStatusUpdated({
    required String orderId,
    required String status,
    String? tenantId,
  }) {
    final socket = _socket;
    if (socket == null || !isConnected) return;
    final effectiveTenant = (tenantId ?? _activeTenantId).trim();
    socket.emit('order:status_updated', <String, dynamic>{
      'room': ApiConfig.kdsRoomName(effectiveTenant),
      'tenant_id': effectiveTenant,
      'orderId': orderId.replaceFirst('#', '').trim(),
      'status': status,
    });
  }

  /// Mengirim event `menu:stock_changed` ke server Socket.IO saat stok diubah.
  void emitMenuStockChanged({
    required String menuId,
    required bool isAvailable,
    String? tenantId,
  }) {
    final socket = _socket;
    if (socket == null || !isConnected) return;
    final effectiveTenant = (tenantId ?? _activeTenantId).trim();
    socket.emit('menu:stock_changed', <String, dynamic>{
      'room': ApiConfig.kdsRoomName(effectiveTenant),
      'tenant_id': effectiveTenant,
      'menuId': menuId,
      'isAvailable': isAvailable,
    });
  }

  void disconnect() {
    final socket = _socket;
    if (socket != null) {
      socket.clearListeners();
      socket.disconnect();
      socket.dispose();
      _socket = null;
    }
    _setConnected(false);
  }

  /// Helper terprogram untuk meneruskan event masuk ke listener UI.
  void handleIncomingOrderNew(KitchenTicket ticket) {
    if (!_orderNewController.isClosed) {
      _orderNewController.add(ticket);
    }
  }

  void handleIncomingOrderStatusUpdated(KitchenTicket ticket) {
    if (!_orderStatusController.isClosed) {
      _orderStatusController.add(ticket);
    }
  }

  void handleIncomingMenuStockChanged(String menuId, bool isAvailable) {
    if (!_menuStockController.isClosed) {
      _menuStockController.add(
        MenuStockChangeEvent(menuId: menuId, isAvailable: isAvailable),
      );
    }
  }

  void setConnectionStatus(bool connected) => _setConnected(connected);

  void _setConnected(bool connected) {
    if (isConnectedNotifier.value != connected) {
      isConnectedNotifier.value = connected;
    }
    _onConnectionChanged?.call(connected);
    if (!_connectionController.isClosed) {
      _connectionController.add(connected);
    }
  }

  KitchenTicket? _parseTicketPayload(dynamic payload) {
    try {
      if (payload is Map<String, dynamic>) {
        final map = payload['data'] is Map<String, dynamic>
            ? payload['data'] as Map<String, dynamic>
            : payload;
        return KitchenTicket.fromJson(map);
      }
    } catch (_) {
      // Abaikan payload rusak agar tidak memicu crash runtime.
    }
    return null;
  }

  MenuStockChangeEvent? _parseMenuStockPayload(dynamic payload) {
    try {
      if (payload is Map<String, dynamic>) {
        final map = payload['data'] is Map<String, dynamic>
            ? payload['data'] as Map<String, dynamic>
            : payload;
        final menuId =
            (map['menuId'] ?? map['menu_id'] ?? map['id'] ?? '').toString();
        if (menuId.isEmpty) return null;
        final rawAvail = map['isAvailable'] ?? map['is_available'] ?? true;
        final isAvail = rawAvail is bool
            ? rawAvail
            : rawAvail.toString().toLowerCase() == 'true' ||
                rawAvail.toString() == '1';
        return MenuStockChangeEvent(menuId: menuId, isAvailable: isAvail);
      }
    } catch (_) {
      // Abaikan payload rusak agar tidak memicu crash runtime.
    }
    return null;
  }

  void dispose() {
    _onConnectionChanged = null;
    disconnect();
    isConnectedNotifier.dispose();
    _connectionController.close();
    _orderNewController.close();
    _orderStatusController.close();
    _menuStockController.close();
    _stationLoadController.close();
  }
}
