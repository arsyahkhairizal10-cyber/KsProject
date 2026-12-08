/// Memformat nominal bulat ke format Rupiah Indonesia (cth: `Rp 38.000`).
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

/// Konteks sesi pemesanan meja dine-in dari URL `/order/:storeCode/:tableToken`.
class QrTableSession {
  const QrTableSession({
    required this.storeCode,
    required this.outletName,
    required this.tableToken,
    required this.tableLabel,
  });

  final String storeCode;
  final String outletName;
  final String tableToken;
  final String tableLabel;

  String get tableBadge => '$tableLabel • Dine-In';

  static const QrTableSession defaultSession = QrTableSession(
    storeCode: 'KS-8821',
    outletName: 'Kopi Senja',
    tableToken: 'meja-08',
    tableLabel: 'Meja 08',
  );

  /// Mengekstrak `storeCode` dan `tableToken` dari rute `/order/:storeCode/:tableToken`
  /// atau parameter query, dengan fallback default ke `Kopi Senja • KS-8821` dan `Meja 08`.
  static QrTableSession fromRoute(String? rawRoute, {Uri? fallbackUri}) {
    Uri? parsed;
    if (rawRoute != null && rawRoute.trim().isNotEmpty) {
      final normalized = rawRoute.startsWith('#')
          ? rawRoute.substring(1)
          : rawRoute.trim();
      parsed = Uri.tryParse(normalized);
    }
    parsed ??= fallbackUri;

    if (parsed != null) {
      final segments = parsed.pathSegments
          .where((String s) => s.trim().isNotEmpty)
          .toList();

      // Pola utama: /order/:storeCode/:tableToken
      if (segments.length >= 3 && segments[0].toLowerCase() == 'order') {
        final store = segments[1].trim();
        final table = segments[2].trim();
        if (store.isNotEmpty && table.isNotEmpty) {
          return _buildSession(storeCode: store, tableToken: table);
        }
      }

      // Dukungan parameter query opsional: ?store=KS-8821&table=meja-08
      final queryStore = parsed.queryParameters['store'];
      final queryTable = parsed.queryParameters['table'];
      if (queryStore != null &&
          queryStore.trim().isNotEmpty &&
          queryTable != null &&
          queryTable.trim().isNotEmpty) {
        return _buildSession(
          storeCode: queryStore.trim(),
          tableToken: queryTable.trim(),
        );
      }
    }

    return defaultSession;
  }

  static QrTableSession _buildSession({
    required String storeCode,
    required String tableToken,
  }) {
    final normalizedStore = storeCode.toUpperCase();
    final outletName = _resolveOutletName(normalizedStore);
    final tableLabel = _formatTableLabel(tableToken);

    return QrTableSession(
      storeCode: normalizedStore,
      outletName: outletName,
      tableToken: tableToken,
      tableLabel: tableLabel,
    );
  }

  static String _resolveOutletName(String storeCode) {
    switch (storeCode) {
      case 'KS-8821':
        return 'Kopi Senja';
      case 'KS-9102':
        return 'Kopi Senja Kemang';
      default:
        if (storeCode.startsWith('KS-')) {
          return 'Kopi Senja ($storeCode)';
        }
        return storeCode
            .split(RegExp(r'[-_]+'))
            .where((String s) => s.isNotEmpty)
            .map(
              (String s) => s.length > 1
                  ? '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}'
                  : s.toUpperCase(),
            )
            .join(' ');
    }
  }

  static String _formatTableLabel(String rawToken) {
    final clean = Uri.decodeComponent(rawToken).trim();
    final digitsMatch = RegExp(r'(\d+)').firstMatch(clean);
    if (digitsMatch != null) {
      final numStr = digitsMatch.group(1)!.padLeft(2, '0');
      return 'Meja $numStr';
    }
    if (clean.toLowerCase().startsWith('meja')) {
      return clean[0].toUpperCase() + clean.substring(1);
    }
    return 'Meja ${clean.toUpperCase()}';
  }
}

/// Kategori tab pada katalog menu pelanggan.
enum QrMenuCategory {
  all,
  mainCourse,
  snack,
  beverage;

  String get label {
    switch (this) {
      case QrMenuCategory.all:
        return 'Semua';
      case QrMenuCategory.mainCourse:
        return 'Makanan Utama';
      case QrMenuCategory.snack:
        return 'Camilan';
      case QrMenuCategory.beverage:
        return 'Minuman';
    }
  }

  static QrMenuCategory fromString(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (normalized.contains('utama') || normalized == 'main' || normalized == 'food') {
      return QrMenuCategory.mainCourse;
    }
    if (normalized.contains('camilan') || normalized == 'snack') {
      return QrMenuCategory.snack;
    }
    if (normalized.contains('minum') || normalized == 'drink' || normalized == 'beverage') {
      return QrMenuCategory.beverage;
    }
    return QrMenuCategory.mainCourse;
  }
}

/// Model item menu pada katalog pelanggan dine-in.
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
    this.iconType = 'rice',
  });

  final String id;
  final String name;
  final String description;
  final int price;
  final int prepMinutes;
  final QrMenuCategory category;
  final String stationName;
  final bool isAvailable;
  final String iconType;

  factory QrMenuItem.fromJson(Map<String, dynamic> json) {
    final rawAvail = json['isAvailable'] ?? json['is_available'] ?? true;
    return QrMenuItem(
      id: (json['id'] ?? json['menuId'] ?? json['menu_id'] ?? '').toString(),
      name: (json['name'] ?? json['menuName'] ?? 'Menu').toString(),
      description: (json['description'] ?? '').toString(),
      price: _parseInt(json['price'], fallback: 25000),
      prepMinutes: _parseInt(
        json['prepMinutes'] ?? json['prep_minutes'],
        fallback: 8,
      ),
      category: QrMenuCategory.fromString(json['category']?.toString()),
      stationName: (json['stationName'] ?? json['station_name'] ?? 'Dapur Utama')
          .toString(),
      isAvailable: rawAvail is bool
          ? rawAvail
          : rawAvail.toString().toLowerCase() == 'true' ||
              rawAvail.toString() == '1',
      iconType: (json['iconType'] ?? 'rice').toString(),
    );
  }

  QrMenuItem copyWith({
    String? id,
    String? name,
    String? description,
    int? price,
    int? prepMinutes,
    QrMenuCategory? category,
    String? stationName,
    bool? isAvailable,
    String? iconType,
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
      iconType: iconType ?? this.iconType,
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
      'menuId': menu.id,
      'name': menu.name,
      'quantity': quantity,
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
        return 'QRIS Instan';
      case QrPaymentMethod.cashier:
        return 'Bayar Tunai di Kasir';
    }
  }

  String get badgeLabel {
    switch (this) {
      case QrPaymentMethod.qris:
        return 'Lunas • QRIS Instan';
      case QrPaymentMethod.cashier:
        return 'Terkonfirmasi • Kasir Tunai';
    }
  }

  String get apiValue {
    switch (this) {
      case QrPaymentMethod.qris:
        return 'QRIS';
      case QrPaymentMethod.cashier:
        return 'CASHIER_CASH';
    }
  }
}

/// Tahapan progres pesanan secara real-time.
enum QrOrderStage {
  received,
  cooking,
  ready;

  int get stepIndex {
    switch (this) {
      case QrOrderStage.received:
        return 0;
      case QrOrderStage.cooking:
        return 1;
      case QrOrderStage.ready:
        return 2;
    }
  }

  String get title {
    switch (this) {
      case QrOrderStage.received:
        return 'Pesanan Diterima';
      case QrOrderStage.cooking:
        return 'Sedang Dimasak di Dapur';
      case QrOrderStage.ready:
        return 'Siap Disajikan';
    }
  }

  String get description {
    switch (this) {
      case QrOrderStage.received:
        return 'Pesanan Anda telah masuk ke antrean stasiun dapur kami.';
      case QrOrderStage.cooking:
        return 'Koki sedang menyiapkan hidangan sesuai catatan pesanan Anda.';
      case QrOrderStage.ready:
        return 'Hidangan telah selesai dimasak dan segera diantar ke meja Anda.';
    }
  }

  static QrOrderStage fromApi(String? raw) {
    final normalized = (raw ?? '').trim().toUpperCase();
    switch (normalized) {
      case 'COOKING':
      case 'IN_PROGRESS':
      case 'PREPARING':
        return QrOrderStage.cooking;
      case 'READY':
      case 'COMPLETED':
      case 'DONE':
      case 'SERVED':
        return QrOrderStage.ready;
      case 'WAITING':
      case 'RECEIVED':
      case 'PENDING':
      default:
        return QrOrderStage.received;
    }
  }
}

/// Data pesanan aktif yang telah melewati gerbang pembayaran.
class QrSubmittedOrder {
  const QrSubmittedOrder({
    required this.orderCode,
    required this.invoiceNumber,
    required this.session,
    required this.items,
    required this.subtotal,
    required this.taxAmount,
    required this.totalAmount,
    required this.estimatedWaitMinutes,
    required this.paymentMethod,
    required this.stage,
    required this.createdAt,
  });

  final String orderCode;
  final String invoiceNumber;
  final QrTableSession session;
  final List<QrCartItem> items;
  final int subtotal;
  final int taxAmount;
  final int totalAmount;
  final int estimatedWaitMinutes;
  final QrPaymentMethod paymentMethod;
  final QrOrderStage stage;
  final DateTime createdAt;

  int get totalItemCount =>
      items.fold<int>(0, (int sum, QrCartItem item) => sum + item.quantity);

  QrSubmittedOrder copyWith({
    QrOrderStage? stage,
    int? estimatedWaitMinutes,
  }) {
    return QrSubmittedOrder(
      orderCode: orderCode,
      invoiceNumber: invoiceNumber,
      session: session,
      items: items,
      subtotal: subtotal,
      taxAmount: taxAmount,
      totalAmount: totalAmount,
      estimatedWaitMinutes: estimatedWaitMinutes ?? this.estimatedWaitMinutes,
      paymentMethod: paymentMethod,
      stage: stage ?? this.stage,
      createdAt: createdAt,
    );
  }
}

int _parseInt(dynamic value, {required int fallback}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
