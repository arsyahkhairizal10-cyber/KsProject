import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../models/qr_models.dart';

/// Exception bersih ketika permintaan API gagal atau server belum dapat dihubungi.
class QrOrderException implements Exception {
  const QrOrderException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Event perubahan ketersediaan stok menu dari Socket.IO (`menu:stock_changed`).
class QrMenuStockEvent {
  const QrMenuStockEvent({
    required this.menuId,
    required this.isAvailable,
  });

  final String menuId;
  final bool isAvailable;
}

/// Event perubahan status pesanan dari Socket.IO (`order:status_updated`).
class QrOrderStatusEvent {
  const QrOrderStatusEvent({
    required this.orderId,
    required this.orderNumber,
    required this.stage,
    this.estimatedWaitMinutes,
  });

  final String orderId;
  final String orderNumber;
  final QrOrderStage stage;
  final int? estimatedWaitMinutes;
}

/// Layanan komunikasi REST API & Socket.IO murni production-ready untuk
/// Web QR Client (`qr_client_web` — WBS 1.3.5).
///
/// Kontrak endpoint Node.js + PostgreSQL:
/// - `GET /api/public/outlet-table/:storeCode/:tableToken`
/// - `GET /api/public/menus?tenant_id=...`
/// - `POST /api/public/orders`
/// - `GET /api/public/orders/:orderId`
///
/// Kontrak Socket.IO:
/// - Room pesanan: `tenant_${tenantId}_order_${orderId}`
/// - Event masuk: `order:status_updated` dan `menu:stock_changed`
class QrOrderService {
  QrOrderService({
    String? baseUrl,
    bool? enableNetwork,
    bool? enableRealtime,
    http.Client? httpClient,
  })  : baseUrl = _trimTrailingSlash(
          baseUrl ??
              const String.fromEnvironment(
                'QR_API_BASE_URL',
                defaultValue: 'http://localhost:3000',
              ),
        ),
        enableNetwork = enableNetwork ??
            const bool.fromEnvironment(
              'QR_ENABLE_NETWORK',
              defaultValue: true,
            ),
        enableRealtime = enableRealtime ??
            const bool.fromEnvironment(
              'QR_ENABLE_REALTIME',
              defaultValue: true,
            ),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null;

  final String baseUrl;
  final bool enableNetwork;
  final bool enableRealtime;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  io.Socket? _socket;
  String _activeTenantId = '';
  final Set<String> _joinedRooms = <String>{};

  List<QrMenuItem> _catalog = <QrMenuItem>[];
  int _kitchenBaseWaitMinutes = 0;

  final StreamController<QrMenuStockEvent> _menuStockController =
      StreamController<QrMenuStockEvent>.broadcast();
  final StreamController<QrOrderStatusEvent> _orderStatusController =
      StreamController<QrOrderStatusEvent>.broadcast();

  static const Duration _timeout = Duration(seconds: 6);

  int get kitchenBaseWaitMinutes => _kitchenBaseWaitMinutes;

  Stream<QrMenuStockEvent> get onMenuStockChanged =>
      _menuStockController.stream;

  Stream<QrOrderStatusEvent> get onOrderStatusUpdated =>
      _orderStatusController.stream;

  /// Nama room Socket.IO khusus pelacakan satu pesanan:
  /// `tenant_${tenantId}_order_${orderId}`.
  static String orderRoomName(String tenantId, String orderId) {
    return 'tenant_${tenantId.trim()}_order_${orderId.trim()}';
  }

  Map<String, String> _buildHeaders({
    String? tenantId,
    String? storeCode,
  }) {
    final tId = (tenantId ?? _activeTenantId).trim();
    final sCode = (storeCode ?? '').trim();
    return <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (tId.isNotEmpty) 'X-Tenant-ID': tId,
      if (sCode.isNotEmpty) 'X-Store-Code': sCode,
    };
  }

  /// 1. `GET /api/public/outlet-table/:storeCode/:tableToken`
  /// Memvalidasi QR meja dan memuat nama outlet asli, nomor meja asli, serta `tenant_id`.
  /// Mengembalikan `null` jika QR tidak valid / tidak ditemukan / server offline.
  Future<QrTableSession?> fetchOutletTable({
    required String storeCode,
    required String tableToken,
  }) async {
    final cleanStore = storeCode.trim();
    final cleanTable = tableToken.trim();
    if (cleanStore.isEmpty || cleanTable.isEmpty || !enableNetwork) {
      return null;
    }

    try {
      final encodedStore = Uri.encodeComponent(cleanStore);
      final encodedTable = Uri.encodeComponent(cleanTable);
      final uri = Uri.parse(
        '$baseUrl/api/public/outlet-table/$encodedStore/$encodedTable',
      );
      final response = await _httpClient
          .get(uri, headers: _buildHeaders(storeCode: cleanStore))
          .timeout(_timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = _safeJsonDecode(response.body);
        final map = _extractObject(decoded);
        if (map == null) return null;

        final session = QrTableSession.fromJson(
          map,
          fallbackStoreCode: cleanStore,
          fallbackTableToken: cleanTable,
        );
        if (session.tenantId.isEmpty ||
            session.outletName.isEmpty ||
            session.tableLabel.isEmpty) {
          return null;
        }
        _activeTenantId = session.tenantId;
        _kitchenBaseWaitMinutes = session.estimatedWaitMinutes;
        return session;
      }
    } catch (_) {
      // Kembalikan null agar UI menampilkan state error/validasi secara bersih.
    }
    return null;
  }

  /// 2. `GET /api/public/menus?tenant_id=...`
  /// Mengambil daftar menu, kategori, dan estimasi waktu tunggu dapur murni dari API.
  /// Selalu mengembalikan `[]` jika kosong atau gagal.
  Future<QrMenuCatalogResult> fetchMenus({
    required String tenantId,
    String? storeCode,
  }) async {
    _catalog = <QrMenuItem>[];
    var waitMinutes = _kitchenBaseWaitMinutes;
    final parsedCategories = <String>[];

    if (enableNetwork && tenantId.trim().isNotEmpty) {
      try {
        final uri = Uri.parse('$baseUrl/api/public/menus').replace(
          queryParameters: <String, String>{
            'tenant_id': tenantId.trim(),
            if (storeCode != null && storeCode.trim().isNotEmpty)
              'store_code': storeCode.trim(),
          },
        );
        final response = await _httpClient
            .get(
              uri,
              headers: _buildHeaders(
                tenantId: tenantId,
                storeCode: storeCode,
              ),
            )
            .timeout(_timeout);

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = _safeJsonDecode(response.body);

          if (decoded is Map<String, dynamic>) {
            final container = decoded['data'] is Map<String, dynamic>
                ? decoded['data'] as Map<String, dynamic>
                : decoded;
            final rawWait = container['estimated_wait_minutes'] ??
                container['estimatedWaitMinutes'];
            if (rawWait is num) {
              waitMinutes = rawWait.toInt() < 0 ? 0 : rawWait.toInt();
              _kitchenBaseWaitMinutes = waitMinutes;
            }

            final rawCats = container['categories'];
            if (rawCats is List) {
              for (final entry in rawCats) {
                final name = entry is Map<String, dynamic>
                    ? (entry['name'] ?? entry['label'] ?? '').toString().trim()
                    : entry.toString().trim();
                if (name.isNotEmpty && !parsedCategories.contains(name)) {
                  parsedCategories.add(name);
                }
              }
            }
          }

          final rawMenus = _extractList(
            decoded,
            const <String>['menus', 'data', 'items'],
          );
          _catalog = rawMenus
              .whereType<Map<String, dynamic>>()
              .map(QrMenuItem.fromJson)
              .where((QrMenuItem m) => m.id.isNotEmpty && m.name.isNotEmpty)
              .toList();

          for (final item in _catalog) {
            final cat = item.category.trim();
            if (cat.isNotEmpty && !parsedCategories.contains(cat)) {
              parsedCategories.add(cat);
            }
          }
        }
      } catch (_) {
        _catalog = <QrMenuItem>[];
      }
    }

    return QrMenuCatalogResult(
      menus: List<QrMenuItem>.unmodifiable(_catalog),
      categories: List<String>.unmodifiable(parsedCategories),
      estimatedWaitMinutes: waitMinutes,
    );
  }

  /// Menghitung estimasi waktu penyajian berdasarkan data dapur & durasi item di keranjang.
  int calculateOrderWaitMinutes(List<QrCartItem> cartItems) {
    var maxItemPrep = 0;
    for (final entry in cartItems) {
      if (entry.menu.prepMinutes > maxItemPrep) {
        maxItemPrep = entry.menu.prepMinutes;
      }
    }
    if (_kitchenBaseWaitMinutes <= 0) return maxItemPrep;
    return maxItemPrep > _kitchenBaseWaitMinutes
        ? maxItemPrep
        : _kitchenBaseWaitMinutes;
  }

  /// Merangkum daftar stasiun dapur dari item yang dipilih di keranjang.
  String summarizeStations(List<QrCartItem> cartItems) {
    final stations = <String>[];
    for (final entry in cartItems) {
      final st = entry.menu.stationName.trim();
      if (st.isNotEmpty && !stations.contains(st)) {
        stations.add(st);
      }
    }
    if (stations.isEmpty) return '';
    if (stations.length == 1) return stations.first;
    if (stations.length == 2) return '${stations[0]} & ${stations[1]}';
    return '${stations.sublist(0, stations.length - 1).join(', ')} & ${stations.last}';
  }

  /// 3. `POST /api/public/orders`
  /// Mengirim pesanan nyata ke backend (tanpa pajak PB1/PPN) untuk mendapatkan
  /// `order_id`, `order_number`, estimasi Balancing Engine, serta payload QRIS / kode tagihan kasir.
  Future<QrSubmittedOrder> createOrder({
    required QrTableSession session,
    required String customerName,
    required List<QrCartItem> items,
    required QrPaymentMethod paymentMethod,
  }) async {
    final trimmedName = customerName.trim();
    if (trimmedName.isEmpty) {
      throw const QrOrderException('Nama pemesan wajib diisi.');
    }
    if (items.isEmpty) {
      throw const QrOrderException('Keranjang pesanan masih kosong.');
    }
    if (!enableNetwork) {
      throw const QrOrderException(
        'Layanan server tidak aktif. Silakan coba beberapa saat lagi.',
      );
    }

    final totalAmount = items.fold<int>(
      0,
      (int sum, QrCartItem item) => sum + item.lineTotal,
    );

    http.Response response;
    try {
      final uri = Uri.parse('$baseUrl/api/public/orders');
      response = await _httpClient
          .post(
            uri,
            headers: _buildHeaders(
              tenantId: session.tenantId,
              storeCode: session.storeCode,
            ),
            body: jsonEncode(<String, dynamic>{
              'tenant_id': session.tenantId,
              'store_code': session.storeCode,
              'table_id': session.tableId.isEmpty ? null : session.tableId,
              'table_token': session.tableToken,
              'table_label': session.tableLabel,
              'customer_name': trimmedName,
              'payment_method': paymentMethod.apiValue,
              'total_amount': totalAmount,
              'items': items
                  .map((QrCartItem item) => item.toOrderPayload())
                  .toList(),
            }),
          )
          .timeout(_timeout);
    } catch (_) {
      throw const QrOrderException(
        'Gagal terhubung ke server pesanan. Periksa koneksi jaringan Anda.',
      );
    }

    final decoded = _safeJsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final errMsg = decoded is Map<String, dynamic>
          ? (decoded['message'] ?? decoded['error'])?.toString()
          : null;
      throw QrOrderException(
        (errMsg != null && errMsg.trim().isNotEmpty)
            ? errMsg.trim()
            : 'Pesanan gagal dibuat (HTTP ${response.statusCode}).',
      );
    }

    final data = _extractObject(decoded);
    if (data == null) {
      throw const QrOrderException('Respons server pesanan tidak valid.');
    }

    final orderMap = data['order'] is Map<String, dynamic>
        ? data['order'] as Map<String, dynamic>
        : data;
    final paymentMap = data['payment'] is Map<String, dynamic>
        ? data['payment'] as Map<String, dynamic>
        : orderMap;

    final orderId = (orderMap['order_id'] ??
            orderMap['orderId'] ??
            orderMap['id'] ??
            '')
        .toString()
        .trim();
    final orderNumber = (orderMap['order_number'] ??
            orderMap['orderNumber'] ??
            orderMap['order_code'] ??
            orderMap['orderCode'] ??
            orderId)
        .toString()
        .trim();

    if (orderId.isEmpty && orderNumber.isEmpty) {
      throw const QrOrderException('Server tidak mengembalikan ID pesanan.');
    }

    final invoiceNumber = (paymentMap['invoice_number'] ??
            paymentMap['invoiceNumber'] ??
            paymentMap['payment_code'] ??
            paymentMap['paymentCode'] ??
            orderNumber)
        .toString()
        .trim();

    final serverTotal = _tryParseInt(
      orderMap['total_amount'] ?? orderMap['totalAmount'],
    );
    final serverWait = _tryParseInt(
      orderMap['estimated_wait_minutes'] ??
          orderMap['estimatedWaitMinutes'] ??
          data['estimated_wait_minutes'] ??
          data['estimatedWaitMinutes'],
    );

    final rawStations = orderMap['station_summary'] ??
        orderMap['stationSummary'] ??
        data['station_summary'];
    final stationSummary =
        (rawStations != null && rawStations.toString().trim().isNotEmpty)
            ? rawStations.toString().trim()
            : summarizeStations(items);

    final qrisPayload = (paymentMap['qris_payload'] ??
            paymentMap['qrisPayload'] ??
            paymentMap['qr_string'] ??
            paymentMap['qrString'])
        ?.toString()
        .trim();
    final qrisImageUrl = (paymentMap['qris_image_url'] ??
            paymentMap['qrisImageUrl'] ??
            paymentMap['qr_url'])
        ?.toString()
        .trim();
    final expiresIn = _tryParseInt(
          paymentMap['expires_in_seconds'] ?? paymentMap['expiresInSeconds'],
        ) ??
        0;

    final stage = QrOrderStage.fromApi(
      (orderMap['status'] ?? orderMap['order_status'])?.toString(),
      paymentStatus:
          (paymentMap['payment_status'] ?? orderMap['payment_status'])
              ?.toString(),
    );

    return QrSubmittedOrder(
      orderId: orderId.isEmpty ? orderNumber : orderId,
      orderNumber: orderNumber.isEmpty ? orderId : orderNumber,
      invoiceNumber: invoiceNumber,
      customerName: trimmedName,
      session: session,
      items: List<QrCartItem>.unmodifiable(items),
      totalAmount: serverTotal ?? totalAmount,
      estimatedWaitMinutes: serverWait ?? calculateOrderWaitMinutes(items),
      stationSummary: stationSummary,
      paymentMethod: paymentMethod,
      stage: stage,
      createdAt: DateTime.now(),
      qrisPayload:
          (qrisPayload != null && qrisPayload.isNotEmpty) ? qrisPayload : null,
      qrisImageUrl: (qrisImageUrl != null && qrisImageUrl.isNotEmpty)
          ? qrisImageUrl
          : null,
      expiresInSeconds: expiresIn < 0 ? 0 : expiresIn,
    );
  }

  /// 4. `GET /api/public/orders/:orderId`
  /// Mengecek status pembayaran & progres pesanan terbaru secara langsung ke server.
  Future<QrSubmittedOrder> refreshOrderStatus(QrSubmittedOrder current) async {
    if (!enableNetwork) return current;

    try {
      final encodedId = Uri.encodeComponent(current.orderId);
      final uri = Uri.parse('$baseUrl/api/public/orders/$encodedId').replace(
        queryParameters: <String, String>{
          'tenant_id': current.session.tenantId,
        },
      );
      final response = await _httpClient
          .get(
            uri,
            headers: _buildHeaders(
              tenantId: current.session.tenantId,
              storeCode: current.session.storeCode,
            ),
          )
          .timeout(_timeout);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = _safeJsonDecode(response.body);
        final data = _extractObject(decoded);
        if (data != null) {
          final orderMap = data['order'] is Map<String, dynamic>
              ? data['order'] as Map<String, dynamic>
              : data;
          final nextStage = QrOrderStage.fromApi(
            (orderMap['status'] ?? orderMap['order_status'])?.toString(),
            paymentStatus:
                (orderMap['payment_status'] ?? data['payment_status'])
                    ?.toString(),
          );
          final nextWait = _tryParseInt(
            orderMap['estimated_wait_minutes'] ??
                orderMap['estimatedWaitMinutes'],
          );
          final nextStations =
              (orderMap['station_summary'] ?? orderMap['stationSummary'])
                  ?.toString()
                  .trim();

          return current.copyWith(
            stage: nextStage,
            estimatedWaitMinutes: nextWait ?? current.estimatedWaitMinutes,
            stationSummary:
                (nextStations != null && nextStations.isNotEmpty)
                    ? nextStations
                    : current.stationSummary,
          );
        }
      }
    } catch (_) {
      // Kembalikan state terakhir apabila jaringan sementara tidak merespons.
    }
    return current;
  }

  /// Membuka koneksi Socket.IO untuk sinkronisasi stok menu (`menu:stock_changed`)
  /// dan perubahan status pesanan (`order:status_updated`).
  void connectRealtime({
    required String tenantId,
    String? storeCode,
  }) {
    _activeTenantId = tenantId.trim();
    if (!enableNetwork || !enableRealtime || _activeTenantId.isEmpty) return;

    if (_socket != null) return;

    final socket = io.io(
      baseUrl,
      io.OptionBuilder()
          .setTransports(<String>['websocket'])
          .disableAutoConnect()
          .enableReconnection()
          .setReconnectionDelay(2000)
          .setExtraHeaders(
            _buildHeaders(tenantId: _activeTenantId, storeCode: storeCode),
          )
          .setQuery(<String, dynamic>{
            'tenant_id': _activeTenantId,
            if (storeCode != null && storeCode.trim().isNotEmpty)
              'store_code': storeCode.trim(),
          })
          .build(),
    );

    socket.onConnect((_) {
      socket.emit('join_tenant_room', <String, dynamic>{
        'tenant_id': _activeTenantId,
        'role': 'QR_CLIENT',
      });
      for (final room in _joinedRooms) {
        socket.emit('join_room', <String, dynamic>{
          'room': room,
          'tenant_id': _activeTenantId,
        });
      }
    });

    void onStockPayload(dynamic payload) {
      final map = _extractObject(payload);
      if (map == null) return;
      final menuId =
          (map['menuId'] ?? map['menu_id'] ?? map['id'] ?? '').toString().trim();
      if (menuId.isEmpty) return;
      final rawAvail = map['isAvailable'] ?? map['is_available'] ?? true;
      final isAvail = rawAvail is bool
          ? rawAvail
          : rawAvail.toString().toLowerCase() == 'true' ||
              rawAvail.toString() == '1';
      handleIncomingMenuStockChanged(menuId, isAvail);
    }

    socket.on('menu:stock_changed', onStockPayload);
    socket.on('kitchen:menu_stock_updated', onStockPayload);

    socket.on('order:status_updated', (dynamic payload) {
      final map = _extractObject(payload);
      if (map == null) return;
      final orderId =
          (map['order_id'] ?? map['orderId'] ?? map['id'] ?? '').toString().trim();
      final orderNumber = (map['order_number'] ??
              map['orderNumber'] ??
              map['order_code'] ??
              map['orderCode'] ??
              orderId)
          .toString()
          .trim();
      if (orderId.isEmpty && orderNumber.isEmpty) return;
      final stage = QrOrderStage.fromApi(
        (map['status'] ?? map['order_status'])?.toString(),
        paymentStatus: map['payment_status']?.toString(),
      );
      final wait = _tryParseInt(
        map['estimated_wait_minutes'] ?? map['estimatedWaitMinutes'],
      );
      handleIncomingOrderStatusUpdated(
        QrOrderStatusEvent(
          orderId: orderId,
          orderNumber: orderNumber,
          stage: stage,
          estimatedWaitMinutes: wait,
        ),
      );
    });

    _socket = socket;
    socket.connect();
  }

  /// Bergabung ke room Socket.IO spesifik pesanan: `tenant_${tenantId}_order_${orderId}`.
  void joinOrderRoom({
    required String tenantId,
    required String orderId,
  }) {
    final cleanTenant = tenantId.trim();
    final cleanOrder = orderId.trim();
    if (cleanTenant.isEmpty || cleanOrder.isEmpty) return;

    final room = orderRoomName(cleanTenant, cleanOrder);
    _joinedRooms.add(room);

    connectRealtime(tenantId: cleanTenant);
    final socket = _socket;
    if (socket != null && socket.connected) {
      socket.emit('join_room', <String, dynamic>{
        'room': room,
        'tenant_id': cleanTenant,
        'order_id': cleanOrder,
      });
    }
  }

  /// Helper terprogram untuk menyalurkan perubahan stok menu ke stream UI.
  void handleIncomingMenuStockChanged(String menuId, bool isAvailable) {
    _catalog = _catalog
        .map(
          (QrMenuItem item) =>
              item.id == menuId ? item.copyWith(isAvailable: isAvailable) : item,
        )
        .toList(growable: false);
    if (!_menuStockController.isClosed) {
      _menuStockController.add(
        QrMenuStockEvent(menuId: menuId, isAvailable: isAvailable),
      );
    }
  }

  /// Helper terprogram untuk menyalurkan perubahan status pesanan ke stream UI.
  void handleIncomingOrderStatusUpdated(QrOrderStatusEvent event) {
    if (!_orderStatusController.isClosed) {
      _orderStatusController.add(event);
    }
  }

  void disconnectRealtime() {
    _joinedRooms.clear();
    final socket = _socket;
    if (socket != null) {
      socket.clearListeners();
      socket.disconnect();
      socket.dispose();
      _socket = null;
    }
  }

  void dispose() {
    disconnectRealtime();
    _menuStockController.close();
    _orderStatusController.close();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  dynamic _safeJsonDecode(String body) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    try {
      return jsonDecode(trimmed);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _extractObject(dynamic decoded) {
    if (decoded is Map<String, dynamic>) {
      if (decoded['data'] is Map<String, dynamic>) {
        return decoded['data'] as Map<String, dynamic>;
      }
      return decoded;
    }
    return null;
  }

  /// Ekstraksi list defensif (`is List ? ... : []`) agar tidak pernah terjadi
  /// runtime error `TypeError: elements is not iterable`.
  List<dynamic> _extractList(dynamic decoded, List<String> keys) {
    if (decoded is List) return List<dynamic>.from(decoded);
    if (decoded is Map<String, dynamic>) {
      for (final key in keys) {
        final candidate = decoded[key];
        if (candidate is List) return List<dynamic>.from(candidate);
        if (candidate is Map<String, dynamic>) {
          for (final nestedKey in keys) {
            final nested = candidate[nestedKey];
            if (nested is List) return List<dynamic>.from(nested);
          }
        }
      }
    }
    return const <dynamic>[];
  }

  int? _tryParseInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String _trimTrailingSlash(String url) {
    final trimmed = url.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
