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

enum PosNavTab {
  cashier,
  qrVerification,
  menuAndStation,
  tableAndQr,
  dailyReport;

  String get tooltip {
    switch (this) {
      case PosNavTab.cashier:
        return 'POS & Admin';
      case PosNavTab.qrVerification:
        return 'Antrean Verifikasi Bayar QR';
      case PosNavTab.menuAndStation:
        return 'Admin Manajemen Menu & Stasiun';
      case PosNavTab.tableAndQr:
        return 'Manajemen Meja & Generator QR';
      case PosNavTab.dailyReport:
        return 'Laporan Penjualan Harian';
    }
  }
}

class PosStation {
  const PosStation({
    required this.id,
    required this.code,
    required this.name,
    required this.avgPrepMinutes,
  });

  final String id;
  final String code;
  final String name;
  final int avgPrepMinutes;

  factory PosStation.fromJson(Map<String, dynamic> json) {
    return PosStation(
      id: (json['id'] ?? '').toString(),
      code: (json['code'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      avgPrepMinutes: _toInt(json['avg_prep_minutes'] ?? json['avgPrepMinutes']),
    );
  }
}

class PosMenu {
  const PosMenu({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.prepMinutes,
    required this.stationCode,
    required this.stationFullName,
    required this.isAvailable,
  });

  final String id;
  final String name;
  final String category;
  final int price;
  final int prepMinutes;
  final String stationCode;
  final String stationFullName;
  final bool isAvailable;

  String get stationName => stationFullName;

  factory PosMenu.fromJson(Map<String, dynamic> json) {
    final avail = json['is_available'] ?? json['isAvailable'] ?? true;
    final rawStation =
        (json['station_name'] ?? json['stationName'] ?? 'ST-01 Wok').toString();
    final parts = rawStation.split(' ');
    final stCode = parts.isNotEmpty ? parts.first : rawStation;
    return PosMenu(
      id: (json['id'] ?? json['menu_id'] ?? json['menuId'] ?? '').toString(),
      name: (json['name'] ?? json['menuName'] ?? '').toString(),
      category: (json['category'] ?? 'Makanan Utama').toString(),
      price: _toInt(json['price']),
      prepMinutes: _toInt(json['prep_minutes'] ?? json['prepMinutes'], fallback: 8),
      stationCode: stCode,
      stationFullName: rawStation,
      isAvailable:
          avail is bool ? avail : avail.toString().toLowerCase() == 'true',
    );
  }

  PosMenu copyWith({
    String? name,
    String? category,
    int? price,
    int? prepMinutes,
    String? stationCode,
    String? stationFullName,
    bool? isAvailable,
  }) {
    return PosMenu(
      id: id,
      name: name ?? this.name,
      category: category ?? this.category,
      price: price ?? this.price,
      prepMinutes: prepMinutes ?? this.prepMinutes,
      stationCode: stationCode ?? this.stationCode,
      stationFullName: stationFullName ?? this.stationFullName,
      isAvailable: isAvailable ?? this.isAvailable,
    );
  }
}

class PosCartItem {
  const PosCartItem({
    required this.menu,
    required this.quantity,
    this.note = '',
  });

  final PosMenu menu;
  final int quantity;
  final String note;

  int get lineTotal => menu.price * quantity;

  PosCartItem copyWith({int? quantity, String? note}) {
    return PosCartItem(
      menu: menu,
      quantity: quantity ?? this.quantity,
      note: note ?? this.note,
    );
  }
}

class PosTableQr {
  const PosTableQr({
    required this.id,
    required this.tableNumber,
    required this.tableLabel,
    required this.tableToken,
    required this.capacity,
    required this.isOccupied,
  });

  final String id;
  final String tableNumber;
  final String tableLabel;
  final String tableToken;
  final int capacity;
  final bool isOccupied;

  String qrOrderUrl(String storeCode) => '/order/$storeCode/$tableToken';

  PosTableQr copyWith({bool? isOccupied}) {
    return PosTableQr(
      id: id,
      tableNumber: tableNumber,
      tableLabel: tableLabel,
      tableToken: tableToken,
      capacity: capacity,
      isOccupied: isOccupied ?? this.isOccupied,
    );
  }
}

class PosOrderItem {
  const PosOrderItem({
    required this.id,
    required this.menuName,
    required this.quantity,
    required this.lineTotal,
    this.note = '',
  });

  final String id;
  final String menuName;
  final int quantity;
  final int lineTotal;
  final String note;

  factory PosOrderItem.fromJson(Map<String, dynamic> json) {
    return PosOrderItem(
      id: (json['id'] ?? '').toString(),
      menuName: (json['menuName'] ?? json['name'] ?? '').toString(),
      quantity: _toInt(json['quantity'], fallback: 1),
      lineTotal: _toInt(json['line_total'] ?? json['unitPrice']),
      note: (json['note'] ?? '').toString(),
    );
  }
}

class PosOrder {
  const PosOrder({
    required this.id,
    required this.orderNumber,
    required this.customerName,
    required this.tableLabel,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.status,
    required this.totalAmount,
    required this.items,
    required this.createdAt,
    this.elapsedDisplay = '01:45',
  });

  final String id;
  final String orderNumber;
  final String customerName;
  final String tableLabel;
  final String paymentMethod;
  final String paymentStatus;
  final String status;
  final int totalAmount;
  final List<PosOrderItem> items;
  final DateTime createdAt;
  final String elapsedDisplay;

  bool get isPendingVerification =>
      status == 'PENDING_PAYMENT' || paymentStatus == 'UNPAID';

  String get displayOrderCode =>
      orderNumber.startsWith('#') ? orderNumber : '#$orderNumber';

  String get formattedTime {
    final hh = createdAt.hour.toString().padLeft(2, '0');
    final mm = createdAt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  factory PosOrder.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] is List ? json['items'] as List : const [];
    final rawNum = (json['order_number'] ?? json['orderCode'] ?? '').toString();
    return PosOrder(
      id: (json['id'] ?? json['order_id'] ?? '').toString(),
      orderNumber: rawNum.startsWith('#') ? rawNum : '#$rawNum',
      customerName:
          (json['customer_name'] ?? json['customerName'] ?? '').toString(),
      tableLabel:
          (json['table_label'] ?? json['targetTitle'] ?? 'Dine-In').toString(),
      paymentMethod:
          (json['payment_method'] ?? json['paymentMethod'] ?? 'TUNAI')
              .toString(),
      paymentStatus:
          (json['payment_status'] ?? json['paymentStatus'] ?? 'UNPAID')
              .toString(),
      status: (json['status'] ?? 'PENDING_PAYMENT').toString(),
      totalAmount: _toInt(json['total_amount'] ?? json['totalAmount']),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(PosOrderItem.fromJson)
          .toList(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now(),
    );
  }

  PosOrder copyWith({String? status, String? paymentStatus}) {
    return PosOrder(
      id: id,
      orderNumber: orderNumber,
      customerName: customerName,
      tableLabel: tableLabel,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      status: status ?? this.status,
      totalAmount: totalAmount,
      items: items,
      createdAt: createdAt,
      elapsedDisplay: elapsedDisplay,
    );
  }
}

int _toInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
