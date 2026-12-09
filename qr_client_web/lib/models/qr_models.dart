/// Memformat nominal bulat ke format Rupiah Indonesia (cth: `Rp 50.000`).
String formatRupiah(int amount) {
  final isNegative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[i]);
  }
  return '${isNegative ? "-Rp " : "Rp "}${buffer.toString()}';
}

/// Parameter identitas outlet & meja yang diekstrak secara dinamis dari URL
/// (`/order/:storeCode/:tableToken` atau query parameter) secara murni.
class QrRouteParams {
  const QrRouteParams({
    required this.storeCode,
    required this.tableToken,
  });

  final String storeCode;
  final String tableToken;

  bool get isValid =>
      storeCode.trim().isNotEmpty && tableToken.trim().isNotEmpty;

  static QrRouteParams fromRoute(String? rawRoute, {Uri? fallbackUri}) {
    final candidates = <Uri>[];
    if (rawRoute != null && rawRoute.trim().isNotEmpty) {
      final normalized = rawRoute.startsWith('#')
          ? rawRoute.substring(1)
          : rawRoute.trim();
      final parsedRoute = Uri.tryParse(normalized);
      if (parsedRoute != null) {
        candidates.add(parsedRoute);
      }
    }
    if (fallbackUri != null) {
      candidates.add(fallbackUri);
      if (fallbackUri.fragment.trim().isNotEmpty) {
        final frag = fallbackUri.fragment.startsWith('/')
            ? fallbackUri.fragment
            : '/${fallbackUri.fragment}';
        final parsedFrag = Uri.tryParse(frag);
        if (parsedFrag != null) {
          candidates.add(parsedFrag);
        }
      }
    }

    for (final uri in candidates) {
      final segments = uri.pathSegments
          .map((String s) => Uri.decodeComponent(s).trim())
          .where((String s) => s.isNotEmpty)
          .toList();

      // Pola utama: /order/:storeCode/:tableToken
      final orderIdx = segments.indexWhere(
        (String s) => s.toLowerCase() == 'order',
      );
      if (orderIdx != -1 && segments.length > orderIdx + 2) {
        final store = segments[orderIdx + 1];
        final table = segments[orderIdx + 2];
        if (store.isNotEmpty && table.isNotEmpty) {
          return QrRouteParams(storeCode: store, tableToken: table);
        }
      }

      // Query parameter: ?storeCode=...&tableToken=... atau ?store=...&table=...
      final qp = uri.queryParameters;
      final qStore =
          (qp['storeCode'] ?? qp['store_code'] ?? qp['store'] ?? '').trim();
      final qTable =
          (qp['tableToken'] ?? qp['table_token'] ?? qp['table'] ?? '').trim();
      if (qStore.isNotEmpty && qTable.isNotEmpty) {
        return QrRouteParams(storeCode: qStore, tableToken: qTable);
      }
    }

    return const QrRouteParams(storeCode: '', tableToken: '');
  }
}

/// Konteks sesi outlet & meja asli yang dimuat dari backend
/// `GET /api/public/outlet-table/:storeCode/:tableToken`.
class QrTableSession {
  const QrTableSession({
    required this.tenantId,
    required this.storeCode,
    required this.outletName,
    required this.tableToken,
    required this.tableLabel,
    this.tableId = '',
    this.estimatedWaitMinutes = 0,
  });

  final String tenantId;
  final String storeCode;
  final String outletName;
  final String tableId;
  final String tableToken;
  final String tableLabel;
  final int estimatedWaitMinutes;

  String get tableBadge =>
      tableLabel.trim().isEmpty ? 'Dine-In' : '$tableLabel • Dine-In';

  factory QrTableSession.fromJson(
    Map<String, dynamic> json, {
    required String fallbackStoreCode,
    required String fallbackTableToken,
  }) {
    final outletMap = json['outlet'] is Map<String, dynamic>
        ? json['outlet'] as Map<String, dynamic>
        : json;
    final tableMap = json['table'] is Map<String, dynamic>
        ? json['table'] as Map<String, dynamic>
        : json;

    final tenantId = (json['tenant_id'] ??
            json['tenantId'] ??
            outletMap['tenant_id'] ??
            outletMap['tenantId'] ??
            outletMap['id'] ??
            '')
        .toString()
        .trim();
    final storeCode = (outletMap['store_code'] ??
            outletMap['storeCode'] ??
            json['store_code'] ??
            json['storeCode'] ??
            fallbackStoreCode)
        .toString()
        .trim();
    final outletName = (outletMap['outlet_name'] ??
            outletMap['outletName'] ??
            outletMap['cafe_name'] ??
            outletMap['cafeName'] ??
            outletMap['name'] ??
            '')
        .toString()
        .trim();
    final tableId =
        (tableMap['table_id'] ?? tableMap['tableId'] ?? tableMap['id'] ?? '')
            .toString()
            .trim();
    final tableToken = (tableMap['table_token'] ??
            tableMap['tableToken'] ??
            tableMap['token'] ??
            fallbackTableToken)
        .toString()
        .trim();
    final rawTableLabel = (tableMap['table_label'] ??
            tableMap['tableLabel'] ??
            tableMap['table_number'] ??
            tableMap['tableNumber'] ??
            tableMap['name'] ??
            '')
        .toString()
        .trim();
    final tableLabel = _normalizeTableLabel(rawTableLabel);
    final wait = _parseInt(
      json['estimated_wait_minutes'] ??
          json['estimatedWaitMinutes'] ??
          outletMap['estimated_wait_minutes'] ??
          outletMap['estimatedWaitMinutes'],
      fallback: 0,
    );

    return QrTableSession(
      tenantId: tenantId,
      storeCode: storeCode,
      outletName: outletName,
      tableId: tableId,
      tableToken: tableToken,
      tableLabel: tableLabel,
      estimatedWaitMinutes: wait < 0 ? 0 : wait,
    );
  }

  static String _normalizeTableLabel(String raw) {
    if (raw.isEmpty) return '';
    if (RegExp(r'^\d+$').hasMatch(raw)) {
      return 'Meja ${raw.padLeft(2, '0')}';
    }
    return raw;
  }
}

/// Hasil pemuatan katalog menu dari `GET /api/public/menus?tenant_id=...`.
class QrMenuCatalogResult {
  const QrMenuCatalogResult({
    required this.menus,
    required this.categories,
    required this.estimatedWaitMinutes,
  });

  final List<QrMenuItem> menus;
  final List<String> categories;
  final int estimatedWaitMinutes;
}

/// Model item menu pada katalog pelanggan dine-in (tanpa data hardcode).
class QrMenuItem {
  const QrMenuItem({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.prepMinutes,
    required this.category,
    required this.stationName,
    required this.isAvailable,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String description;
  final int price;
  final int prepMinutes;
  final String category;
  final String stationName;
  final bool isAvailable;
  final String? imageUrl;

  String get categoryPrepSubtitle {
    final parts = <String>[];
    if (category.trim().isNotEmpty) {
      parts.add(category.trim());
    }
    if (prepMinutes > 0) {
      parts.add('~$prepMinutes mnt');
    }
    return parts.join(' • ');
  }

  factory QrMenuItem.fromJson(Map<String, dynamic> json) {
    final rawAvail =
        json['isAvailable'] ?? json['is_available'] ?? json['in_stock'] ?? true;
    final rawCategory = json['category_name'] ??
        json['categoryName'] ??
        (json['category'] is Map<String, dynamic>
            ? (json['category'] as Map<String, dynamic>)['name']
            : json['category']) ??
        '';
    final rawStation = json['station_name'] ??
        json['stationName'] ??
        (json['station'] is Map<String, dynamic>
            ? (json['station'] as Map<String, dynamic>)['name']
            : json['station']) ??
        '';

    return QrMenuItem(
      id: (json['id'] ?? json['menuId'] ?? json['menu_id'] ?? '')
          .toString()
          .trim(),
      name: (json['name'] ?? json['menuName'] ?? json['menu_name'] ?? '')
          .toString()
          .trim(),
      description: (json['description'] ?? '').toString().trim(),
      price: _parseInt(json['price'], fallback: 0),
      prepMinutes: _parseInt(
        json['prepMinutes'] ??
            json['prep_minutes'] ??
            json['estimated_prep_minutes'],
        fallback: 0,
      ),
      category: rawCategory.toString().trim(),
      stationName: rawStation.toString().trim(),
      isAvailable: rawAvail is bool
          ? rawAvail
          : rawAvail.toString().toLowerCase() == 'true' ||
              rawAvail.toString() == '1',
      imageUrl: (json['imageUrl'] ?? json['image_url'] ?? json['photo_url'])
          ?.toString()
          .trim(),
    );
  }

  QrMenuItem copyWith({
    String? id,
    String? name,
    String? description,
    int? price,
    int? prepMinutes,
    String? category,
    String? stationName,
    bool? isAvailable,
    String? imageUrl,
  }) {
    return QrMenuItem(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      price: price ?? this.price,
      prepMinutes: prepMinutes ?? this.prepMinutes,
      category: category ?? this.category,
      stationName: stationName ?? this.stationName,
      isAvailable: isAvailable ?? this.isAvailable,
      imageUrl: imageUrl ?? this.imageUrl,
    );
  }
}

/// Satu baris item di dalam keranjang pelanggan beserta catatan khusus.
class QrCartItem {
  const QrCartItem({
    required this.menu,
    required this.quantity,
    this.note = '',
  });

  final QrMenuItem menu;
  final int quantity;
  final String note;

  int get lineTotal => menu.price * quantity;

  bool get hasNote => note.trim().isNotEmpty;

  Map<String, dynamic> toOrderPayload() {
    return <String, dynamic>{
      'menu_id': menu.id,
      'menuId': menu.id,
      'name': menu.name,
      'quantity': quantity,
      'unit_price': menu.price,
      'unitPrice': menu.price,
      'note': note.trim().isEmpty ? null : note.trim(),
    };
  }

  QrCartItem copyWith({
    QrMenuItem? menu,
    int? quantity,
    String? note,
  }) {
    return QrCartItem(
      menu: menu ?? this.menu,
      quantity: quantity ?? this.quantity,
      note: note ?? this.note,
    );
  }
}

/// Metode pembayaran pada gerbang Pay-First.
enum QrPaymentMethod {
  qris,
  cashier;

  String get title {
    switch (this) {
      case QrPaymentMethod.qris:
        return 'Bayar Instan via QRIS';
      case QrPaymentMethod.cashier:
        return 'Bayar di Kasir';
    }
  }

  String get subtitle {
    switch (this) {
      case QrPaymentMethod.qris:
        return 'Pesanan langsung diteruskan ke dapur setelah scan';
      case QrPaymentMethod.cashier:
        return 'Tunjukkan kode pesanan ke kasir untuk konfirmasi';
    }
  }

  String paidBadgeLabel({required bool isPaid}) {
    if (!isPaid) {
      return this == QrPaymentMethod.qris
          ? 'Menunggu Pembayaran QRIS'
          : 'Menunggu Konfirmasi Kasir';
    }
    return this == QrPaymentMethod.qris
        ? 'Pembayaran Lunas (QRIS)'
        : 'Pembayaran Lunas (Kasir)';
  }

  String get apiValue {
    switch (this) {
      case QrPaymentMethod.qris:
        return 'QRIS';
      case QrPaymentMethod.cashier:
        return 'CASHIER';
    }
  }
}

/// 4 Tahapan progres pesanan real-time dari Kasir & KDS Dapur:
/// `Menunggu Pembayaran` -> `Diterima Dapur` -> `Sedang Dimasak` -> `Siap Disajikan`.
enum QrOrderStage {
  awaitingPayment,
  receivedByKitchen,
  cooking,
  ready;

  int get stepIndex {
    switch (this) {
      case QrOrderStage.awaitingPayment:
        return 0;
      case QrOrderStage.receivedByKitchen:
        return 1;
      case QrOrderStage.cooking:
        return 2;
      case QrOrderStage.ready:
        return 3;
    }
  }

  String get shortTitle {
    switch (this) {
      case QrOrderStage.awaitingPayment:
        return 'Menunggu Pembayaran';
      case QrOrderStage.receivedByKitchen:
        return 'Diterima Dapur';
      case QrOrderStage.cooking:
        return 'Sedang Dimasak';
      case QrOrderStage.ready:
        return 'Siap Disajikan';
    }
  }

  static QrOrderStage fromApi(String? rawStatus, {String? paymentStatus}) {
    final normPayment = (paymentStatus ?? '').trim().toUpperCase();
    final normalized = (rawStatus ?? '').trim().toUpperCase();

    switch (normalized) {
      case 'READY':
      case 'COMPLETED':
      case 'DONE':
      case 'SERVED':
        return QrOrderStage.ready;
      case 'COOKING':
      case 'IN_PROGRESS':
      case 'PREPARING':
      case 'PROCESSING':
        return QrOrderStage.cooking;
      case 'QUEUED':
      case 'RECEIVED':
      case 'WAITING':
      case 'ACCEPTED':
      case 'PAID':
        return QrOrderStage.receivedByKitchen;
      case 'PENDING_PAYMENT':
      case 'WAITING_PAYMENT':
      case 'UNPAID':
      case 'AWAITING_PAYMENT':
      case 'PENDING':
        if (normPayment == 'PAID' || normPayment == 'SETTLED') {
          return QrOrderStage.receivedByKitchen;
        }
        return QrOrderStage.awaitingPayment;
      default:
        if (normPayment == 'PAID' || normPayment == 'SETTLED') {
          return QrOrderStage.receivedByKitchen;
        }
        return QrOrderStage.awaitingPayment;
    }
  }
}

/// Data pesanan nyata yang dikembalikan oleh `POST /api/public/orders`.
class QrSubmittedOrder {
  const QrSubmittedOrder({
    required this.orderId,
    required this.orderNumber,
    required this.invoiceNumber,
    required this.customerName,
    required this.session,
    required this.items,
    required this.totalAmount,
    required this.estimatedWaitMinutes,
    required this.stationSummary,
    required this.paymentMethod,
    required this.stage,
    required this.createdAt,
    this.qrisPayload,
    this.qrisImageUrl,
    this.expiresInSeconds = 0,
  });

  final String orderId;
  final String orderNumber;
  final String invoiceNumber;
  final String customerName;
  final QrTableSession session;
  final List<QrCartItem> items;
  final int totalAmount;
  final int estimatedWaitMinutes;
  final String stationSummary;
  final QrPaymentMethod paymentMethod;
  final QrOrderStage stage;
  final DateTime createdAt;
  final String? qrisPayload;
  final String? qrisImageUrl;
  final int expiresInSeconds;

  bool get isPaid => stage != QrOrderStage.awaitingPayment;

  String get displayOrderNumber {
    final trimmed = orderNumber.trim();
    if (trimmed.isEmpty) return orderId;
    return trimmed.startsWith('#') ? trimmed : '#$trimmed';
  }

  int get totalItemCount =>
      items.fold<int>(0, (int sum, QrCartItem item) => sum + item.quantity);

  QrSubmittedOrder copyWith({
    QrOrderStage? stage,
    int? estimatedWaitMinutes,
    String? stationSummary,
    String? qrisPayload,
    String? qrisImageUrl,
  }) {
    return QrSubmittedOrder(
      orderId: orderId,
      orderNumber: orderNumber,
      invoiceNumber: invoiceNumber,
      customerName: customerName,
      session: session,
      items: items,
      totalAmount: totalAmount,
      estimatedWaitMinutes: estimatedWaitMinutes ?? this.estimatedWaitMinutes,
      stationSummary: stationSummary ?? this.stationSummary,
      paymentMethod: paymentMethod,
      stage: stage ?? this.stage,
      createdAt: createdAt,
      qrisPayload: qrisPayload ?? this.qrisPayload,
      qrisImageUrl: qrisImageUrl ?? this.qrisImageUrl,
      expiresInSeconds: expiresInSeconds,
    );
  }
}

int _parseInt(dynamic value, {required int fallback}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
