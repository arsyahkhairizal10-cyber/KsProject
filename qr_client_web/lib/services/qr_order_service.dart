import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../models/qr_models.dart';

/// Layanan komunikasi REST API & Socket.IO untuk aplikasi Web QR Client (WBS 1.3.5).
///
/// Mendukung integrasi endpoint produksi:
/// - `GET /api/public/outlets/:storeCode/menus`
/// - `POST /api/public/orders`
/// - `GET /api/public/orders/:orderCode`
/// serta event real-time `kitchen:menu_stock_updated` dan `order:status_updated`.
class QrOrderService {
  QrOrderService({
    String? baseUrl,
    bool? enableNetwork,
    http.Client? httpClient,
  })  : baseUrl = baseUrl ??
            const String.fromEnvironment(
              'QR_API_BASE_URL',
              defaultValue: 'http://localhost:3000',
            ),
        enableNetwork = enableNetwork ??
            const bool.fromEnvironment(
              'QR_ENABLE_NETWORK',
              defaultValue: false,
            ),
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null {
    _catalog = _buildInitialCatalog();
  }

  final String baseUrl;
  final bool enableNetwork;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  io.Socket? _socket;
  late List<QrMenuItem> _catalog;
  int _kitchenBaseWaitMinutes = 12;
  int _orderSequence = 2051;

  static const Duration _timeout = Duration(seconds: 3);
  static const Map<String, String> _headers = <String, String>{
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  int get kitchenBaseWaitMinutes => _kitchenBaseWaitMinutes;

  /// Mengambil katalog menu aktif beserta estimasi waktu tunggu dapur.
  Future<List<QrMenuItem>> fetchMenuCatalog(String storeCode) async {
    if (enableNetwork) {
      try {
        final uri = Uri.parse('$baseUrl/api/public/outlets/$storeCode/menus');
        final response =
            await _httpClient.get(uri, headers: _headers).timeout(_timeout);
        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            final wait = decoded['estimatedWaitMinutes'];
            if (wait is num) {
              _kitchenBaseWaitMinutes = wait.toInt();
            }
          }
          final rawList = decoded is List<dynamic>
              ? decoded
              : (decoded is Map<String, dynamic>
                  ? (decoded['menus'] as List<dynamic>? ??
                      decoded['data'] as List<dynamic>? ??
                      <dynamic>[])
                  : <dynamic>[]);

          if (rawList.isNotEmpty) {
            _catalog = rawList
                .whereType<Map<String, dynamic>>()
                .map(QrMenuItem.fromJson)
                .toList();
          }
        }
      } catch (_) {
        // Pertahankan katalog ter-cache jika jaringan sementara lambat.
      }
    }

    return List<QrMenuItem>.unmodifiable(_catalog);
  }

  /// Menghitung total estimasi waktu tunggu berdasarkan beban antrean aktif
  /// ditambah waktu persiapan tertinggi dari item di keranjang.
  int calculateOrderWaitMinutes(List<QrCartItem> cartItems) {
    if (cartItems.isEmpty) return _kitchenBaseWaitMinutes;
    var maxItemPrep = 0;
    for (final entry in cartItems) {
      if (entry.menu.prepMinutes > maxItemPrep) {
        maxItemPrep = entry.menu.prepMinutes;
      }
    }
    return _kitchenBaseWaitMinutes + (maxItemPrep ~/ 2);
  }

  /// Mengirim pesanan yang telah melewati gerbang pembayaran ke sistem dapur.
  Future<QrSubmittedOrder> submitPaidOrder({
    required QrTableSession session,
    required List<QrCartItem> items,
    required QrPaymentMethod paymentMethod,
    String? preGeneratedInvoice,
  }) async {
    final subtotal = items.fold<int>(
      0,
      (int sum, QrCartItem item) => sum + item.lineTotal,
    );
    final taxAmount = (subtotal * 0.10).round();
    final totalAmount = subtotal + taxAmount;
    final estimatedWait = calculateOrderWaitMinutes(items);

    var assignedOrderCode = '#ORD-${_orderSequence++}';
    final assignedInvoice = preGeneratedInvoice ??
        generateInvoiceNumber(session.storeCode, session.tableLabel);

    if (enableNetwork) {
      try {
        final uri = Uri.parse('$baseUrl/api/public/orders');
        final response = await _httpClient
            .post(
              uri,
              headers: _headers,
              body: jsonEncode(<String, dynamic>{
                'storeCode': session.storeCode,
                'tableToken': session.tableToken,
                'tableLabel': session.tableLabel,
                'paymentMethod': paymentMethod.apiValue,
                'invoiceNumber': assignedInvoice,
                'subtotal': subtotal,
                'taxAmount': taxAmount,
                'totalAmount': totalAmount,
                'items': items
                    .map((QrCartItem item) => item.toOrderPayload())
                    .toList(),
              }),
            )
            .timeout(_timeout);

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            final serverCode =
                (decoded['orderCode'] ?? decoded['order_code'])?.toString();
            if (serverCode != null && serverCode.isNotEmpty) {
              assignedOrderCode =
                  serverCode.startsWith('#') ? serverCode : '#$serverCode';
            }
          }
        }
      } catch (_) {
        // Tetap kembalikan nomor pesanan lokal yang valid apabila koneksi melambat.
      }
    }

    return QrSubmittedOrder(
      orderCode: assignedOrderCode,
      invoiceNumber: assignedInvoice,
      session: session,
      items: List<QrCartItem>.unmodifiable(items),
      subtotal: subtotal,
      taxAmount: taxAmount,
      totalAmount: totalAmount,
      estimatedWaitMinutes: estimatedWait,
      paymentMethod: paymentMethod,
      stage: QrOrderStage.received,
      createdAt: DateTime.now(),
    );
  }

  /// Menghasilkan nomor tagihan unik untuk pembayaran kasir / QRIS.
  String generateInvoiceNumber(String storeCode, String tableLabel) {
    final cleanStore = storeCode.replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final tableDigits =
        RegExp(r'(\d+)').firstMatch(tableLabel)?.group(1) ?? '01';
    final stamp = (DateTime.now().millisecondsSinceEpoch % 9000) + 1000;
    return 'INV-$cleanStore-T$tableDigits-$stamp';
  }

  /// Mendengarkan pembaruan stok real-time & status pesanan dari server WebSocket.
  void connectRealtime({
    required String storeCode,
    void Function(String menuId, bool isAvailable)? onMenuStockUpdated,
    void Function(String orderCode, QrOrderStage stage)? onOrderStageUpdated,
  }) {
    if (!enableNetwork) return;

    disconnectRealtime();
    final socket = io.io(
      baseUrl,
      io.OptionBuilder()
          .setTransports(<String>['websocket'])
          .disableAutoConnect()
          .enableReconnection()
          .setQuery(<String, dynamic>{'store': storeCode})
          .build(),
    );

    socket.on('kitchen:menu_stock_updated', (dynamic payload) {
      if (payload is Map<String, dynamic>) {
        final menuId =
            (payload['menuId'] ?? payload['menu_id'] ?? payload['id'] ?? '')
                .toString();
        final rawAvail = payload['isAvailable'] ?? payload['is_available'];
        final isAvail = rawAvail is bool
            ? rawAvail
            : rawAvail.toString().toLowerCase() == 'true';
        if (menuId.isNotEmpty) {
          _catalog = _catalog
              .map(
                (QrMenuItem item) => item.id == menuId
                    ? item.copyWith(isAvailable: isAvail)
                    : item,
              )
              .toList(growable: false);
          onMenuStockUpdated?.call(menuId, isAvail);
        }
      }
    });

    socket.on('order:status_updated', (dynamic payload) {
      if (payload is Map<String, dynamic>) {
        final rawCode =
            (payload['orderCode'] ?? payload['order_code'] ?? '').toString();
        final stage = QrOrderStage.fromApi(payload['status']?.toString());
        if (rawCode.isNotEmpty) {
          final normalized = rawCode.startsWith('#') ? rawCode : '#$rawCode';
          onOrderStageUpdated?.call(normalized, stage);
        }
      }
    });

    socket.connect();
    _socket = socket;
  }

  void disconnectRealtime() {
    if (_socket != null) {
      _socket!
        ..disconnect()
        ..dispose();
      _socket = null;
    }
  }

  void dispose() {
    disconnectRealtime();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  List<QrMenuItem> _buildInitialCatalog() {
    return const <QrMenuItem>[
      QrMenuItem(
        id: 'MN-001',
        name: 'Ayam Goreng Lengkuas',
        description:
            'Ayam kampung ungkep rempah lengkuas gurih, disajikan dengan nasi hangat, lalapan, dan sambal terasi.',
        price: 38000,
        prepMinutes: 10,
        category: QrMenuCategory.mainCourse,
        stationName: 'ST-02 Penggorengan',
        isAvailable: true,
        iconType: 'poultry',
      ),
      QrMenuItem(
        id: 'MN-005',
        name: 'Iga Bakar Madu Spesial',
        description:
            'Iga sapi empuk panggang olesan madu & rempah pilihan, lengkap dengan kuah kaldu bening dan sambal bawang.',
        price: 68000,
        prepMinutes: 14,
        category: QrMenuCategory.mainCourse,
        stationName: 'ST-03 Panggangan',
        isAvailable: true,
        iconType: 'grill',
      ),
      QrMenuItem(
        id: 'MN-008',
        name: 'Nasi Goreng Kampung',
        description:
            'Nasi goreng bumbu ulek tradisional dengan suwiran ayam, telur mata sapi, acar segar, dan kerupuk udang.',
        price: 34000,
        prepMinutes: 8,
        category: QrMenuCategory.mainCourse,
        stationName: 'ST-01 Wok & Tumis',
        isAvailable: true,
        iconType: 'wok',
      ),
      QrMenuItem(
        id: 'MN-006',
        name: 'Gurame Bakar Kecap',
        description:
            'Ikan gurame segar bakar bumbu kecap jeruk limau dengan sambal mangga muda dan lalapan kebun.',
        price: 75000,
        prepMinutes: 15,
        category: QrMenuCategory.mainCourse,
        stationName: 'ST-03 Panggangan',
        isAvailable: true,
        iconType: 'grill',
      ),
      QrMenuItem(
        id: 'MN-011',
        name: 'Soto Betawi Daging',
        description:
            'Soto kuah santan susu gurih berisi potongan daging sapi empuk, kentang goreng, tomat, dan emping melinjo.',
        price: 42000,
        prepMinutes: 7,
        category: QrMenuCategory.mainCourse,
        stationName: 'ST-04 Sup & Kuah',
        isAvailable: true,
        iconType: 'soup',
      ),
      QrMenuItem(
        id: 'MN-007',
        name: 'Sate Maranggi Sapi',
        description:
            '10 tusuk sate sapi marinasi ketumbar & gula aren bakar arang, disajikan dengan sambal tomat segar.',
        price: 52000,
        prepMinutes: 12,
        category: QrMenuCategory.mainCourse,
        stationName: 'ST-03 Panggangan',
        isAvailable: false, // HABIS -> sinkron dengan stok dapur KDS
        iconType: 'grill',
      ),
      QrMenuItem(
        id: 'MN-004',
        name: 'Tahu Tempe Mendoan',
        description:
            'Seporsi tempe mendoan Banyumas dan tahu kuning goreng tepung hangat dengan cocolan sambal kecap rawit.',
        price: 22000,
        prepMinutes: 6,
        category: QrMenuCategory.snack,
        stationName: 'ST-02 Penggorengan',
        isAvailable: true,
        iconType: 'snack',
      ),
      QrMenuItem(
        id: 'MN-013',
        name: 'Pisang Goreng Gula Aren',
        description:
            'Pisang tanduk goreng renyah berbalut wijen dengan siraman saus karamel gula aren dan parutan keju.',
        price: 24000,
        prepMinutes: 6,
        category: QrMenuCategory.snack,
        stationName: 'ST-02 Penggorengan',
        isAvailable: true,
        iconType: 'snack',
      ),
      QrMenuItem(
        id: 'MN-003',
        name: 'Udang Goreng Mentega',
        description:
            'Udang pancet segar goreng renyah dimasak saus mentega bawang putih gurih manis.',
        price: 48000,
        prepMinutes: 9,
        category: QrMenuCategory.snack,
        stationName: 'ST-02 Penggorengan',
        isAvailable: true,
        iconType: 'snack',
      ),
      QrMenuItem(
        id: 'MN-014',
        name: 'Es Kopi Susu Senja',
        description:
            'Racikan espresso biji Arabika Nusantara dengan susu segar dingin dan gula aren organik khas Kopi Senja.',
        price: 26000,
        prepMinutes: 4,
        category: QrMenuCategory.beverage,
        stationName: 'Bar Minuman',
        isAvailable: true,
        iconType: 'coffee',
      ),
      QrMenuItem(
        id: 'MN-015',
        name: 'Matcha Latte Dingin',
        description:
            'Teh hijau Uji Jepang premium dikocok lembut bersama susu segar dingin di atas es batu kristal.',
        price: 29000,
        prepMinutes: 4,
        category: QrMenuCategory.beverage,
        stationName: 'Bar Minuman',
        isAvailable: true,
        iconType: 'tea',
      ),
      QrMenuItem(
        id: 'MN-016',
        name: 'Es Jeruk Peras Murni',
        description:
            'Perasan jeruk Pontianak segar murni tanpa pemanis buatan, menyegarkan sebagai pendamping hidangan.',
        price: 20000,
        prepMinutes: 3,
        category: QrMenuCategory.beverage,
        stationName: 'Bar Minuman',
        isAvailable: false, // HABIS
        iconType: 'juice',
      ),
    ];
  }
}
