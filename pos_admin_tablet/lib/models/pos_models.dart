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
        return 'Pesanan Masuk & Aktif';
      case PosNavTab.menuAndStation:
        return 'Admin Manajemen Menu & Stasiun';
      case PosNavTab.tableAndQr:
        return 'Manajemen Meja & Generator QR';
      case PosNavTab.dailyReport:
        return 'Laporan Penjualan Harian';
    }
  }
}

class PosOutletSession {
  const PosOutletSession({
    required this.tenantId,
    required this.storeCode,
    required this.outletName,
    this.businessType = 'Restoran',
    this.ownerName = '',
    this.phone = '',
    this.city = '',
    this.email = '',
    this.address = '',
    this.bankName = '',
    this.bankAccountNumber = '',
    this.bankAccountHolder = '',
    this.qrisMerchantId = '',
    this.qrisStaticPayload = '',
    this.token = '',
    this.userName = '',
    this.userRole = 'OWNER',
  });

  final String tenantId;
  final String storeCode;
  final String outletName;
  final String businessType;
  final String ownerName;
  final String phone;
  final String city;
  final String email;
  final String address;
  final String bankName;
  final String bankAccountNumber;
  final String bankAccountHolder;
  final String qrisMerchantId;
  final String qrisStaticPayload;
  final String token;
  final String userName;
  final String userRole;

  bool get hasStaticQris => qrisStaticPayload.trim().startsWith('000201');

  bool get hasBankAccount =>
      hasStaticQris ||
      (bankName.trim().isNotEmpty && bankAccountNumber.trim().isNotEmpty);

  String get bankDisplaySummary {
    if (bankName.trim().isNotEmpty && bankAccountNumber.trim().isNotEmpty) {
      final holder = bankAccountHolder.trim().isEmpty
          ? outletName
          : bankAccountHolder.trim();
      return '$bankName • $bankAccountNumber a.n. $holder';
    }
    if (hasStaticQris) return 'QRIS Resmi $outletName';
    return 'QRIS resmi toko belum diatur';
  }

  factory PosOutletSession.fromAuthResponse(Map<String, dynamic> decoded) {
    final outlet = decoded['outlet'] is Map<String, dynamic>
        ? decoded['outlet'] as Map<String, dynamic>
        : decoded;
    final user = decoded['user'] is Map<String, dynamic>
        ? decoded['user'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return PosOutletSession(
      tenantId:
          (decoded['tenant_id'] ?? outlet['tenant_id'] ?? outlet['id'] ?? '')
              .toString(),
      storeCode: (outlet['store_code'] ?? '').toString(),
      outletName:
          (outlet['outlet_name'] ?? outlet['cafe_name'] ?? 'Outlet').toString(),
      businessType: (outlet['business_type'] ?? 'Restoran').toString(),
      ownerName: (outlet['owner_name'] ?? '').toString(),
      phone: (outlet['phone'] ?? '').toString(),
      city: (outlet['city'] ?? '').toString(),
      email: (outlet['email'] ?? '').toString(),
      address: (outlet['address'] ?? '').toString(),
      bankName: (outlet['bank_name'] ?? '').toString(),
      bankAccountNumber: (outlet['bank_account_number'] ?? '').toString(),
      bankAccountHolder: (outlet['bank_account_holder'] ?? '').toString(),
      qrisMerchantId: (outlet['qris_merchant_id'] ?? '').toString(),
      qrisStaticPayload: (outlet['qris_static_payload'] ?? '').toString(),
      token: (decoded['token'] ?? '').toString(),
      userName: (user['name'] ?? outlet['owner_name'] ?? '').toString(),
      userRole: (user['role'] ?? 'OWNER').toString(),
    );
  }

  PosOutletSession copyWith({
    String? outletName,
    String? businessType,
    String? ownerName,
    String? phone,
    String? city,
    String? email,
    String? address,
    String? bankName,
    String? bankAccountNumber,
    String? bankAccountHolder,
    String? qrisMerchantId,
    String? qrisStaticPayload,
    String? token,
    String? userName,
    String? userRole,
  }) {
    return PosOutletSession(
      tenantId: tenantId,
      storeCode: storeCode,
      outletName: outletName ?? this.outletName,
      businessType: businessType ?? this.businessType,
      ownerName: ownerName ?? this.ownerName,
      phone: phone ?? this.phone,
      city: city ?? this.city,
      email: email ?? this.email,
      address: address ?? this.address,
      bankName: bankName ?? this.bankName,
      bankAccountNumber: bankAccountNumber ?? this.bankAccountNumber,
      bankAccountHolder: bankAccountHolder ?? this.bankAccountHolder,
      qrisMerchantId: qrisMerchantId ?? this.qrisMerchantId,
      qrisStaticPayload: qrisStaticPayload ?? this.qrisStaticPayload,
      token: token ?? this.token,
      userName: userName ?? this.userName,
      userRole: userRole ?? this.userRole,
    );
  }
}

class PosStaffMember {
  const PosStaffMember({
    required this.id,
    required this.name,
    required this.role,
    required this.pinCode,
    this.email = '',
  });

  final String id;
  final String name;
  final String role;
  final String pinCode;
  final String email;

  String get roleLabel {
    switch (role.toUpperCase()) {
      case 'OWNER':
        return 'Pemilik (Owner)';
      case 'CASHIER':
        return 'Kasir POS';
      case 'HEAD_CHEF':
        return 'Kepala Koki';
      case 'CHEF':
        return 'Koki Dapur';
      default:
        return role;
    }
  }

  factory PosStaffMember.fromJson(Map<String, dynamic> json) {
    return PosStaffMember(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      role: (json['role'] ?? 'CASHIER').toString(),
      pinCode: (json['pin_code'] ?? json['pinCode'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
    );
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
    this.stationId,
  });

  final String id;
  final String name;
  final String category;
  final int price;
  final int prepMinutes;
  final String stationCode;
  final String stationFullName;
  final bool isAvailable;
  final String? stationId;

  String get stationName => stationFullName;

  /// Menandakan apakah menu ini termasuk kategori Minuman / Stasiun Bar
  /// (ditangani langsung di kasir/barista, tidak dikirim ke layar KDS Dapur).
  bool get isDrinkOrBar {
    final cat = category.toLowerCase();
    final st = '$stationCode $stationFullName'.toLowerCase();
    final catMatch = RegExp(
      r'\b(minuman|drink|beverage|kopi|coffee|tea|teh|jus|juice|bar)\b',
    ).hasMatch(cat);
    final stMatch = RegExp(
      r'\b(bar|minuman|beverage|drink|barista)\b',
    ).hasMatch(st);
    return catMatch || stMatch;
  }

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
      stationId: json['station_id']?.toString(),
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
    String? stationId,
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
      stationId: stationId ?? this.stationId,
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

  factory PosTableQr.fromJson(Map<String, dynamic> json) {
    final occ = json['is_occupied'] ?? json['isOccupied'] ?? false;
    return PosTableQr(
      id: (json['id'] ?? '').toString(),
      tableNumber:
          (json['table_number'] ?? json['tableNumber'] ?? '').toString(),
      tableLabel:
          (json['table_label'] ?? json['tableLabel'] ?? 'Meja').toString(),
      tableToken:
          (json['table_token'] ?? json['tableToken'] ?? '').toString(),
      capacity: _toInt(json['capacity'], fallback: 4),
      isOccupied: occ is bool ? occ : occ.toString().toLowerCase() == 'true',
    );
  }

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
    this.category = '',
    this.stationCode = '',
    this.stationName = '',
  });

  final String id;
  final String menuName;
  final int quantity;
  final int lineTotal;
  final String note;
  final String category;
  final String stationCode;
  final String stationName;

  bool get isDrinkOrBar {
    final cat = category.toLowerCase();
    final st = '$stationCode $stationName'.toLowerCase();
    if (RegExp(
      r'\b(minuman|drink|beverage|kopi|coffee|tea|teh|jus|juice|bar)\b',
    ).hasMatch(cat)) {
      return true;
    }
    return RegExp(r'\b(bar|minuman|beverage|drink|barista)\b').hasMatch(st);
  }

  factory PosOrderItem.fromJson(Map<String, dynamic> json) {
    final qty = _toInt(json['quantity'], fallback: 1);
    final unit = _toInt(json['unit_price'] ?? json['unitPrice']);
    final lineTotal = _toInt(
      json['line_total'] ?? json['lineTotal'],
      fallback: unit * qty,
    );
    return PosOrderItem(
      id: (json['id'] ?? '').toString(),
      menuName: (json['menuName'] ?? json['menu_name'] ?? json['name'] ?? '')
          .toString(),
      quantity: qty,
      lineTotal: lineTotal > 0 ? lineTotal : unit * qty,
      note: (json['note'] ?? '').toString(),
      category: (json['menu_category'] ?? json['category'] ?? '').toString(),
      stationCode:
          (json['station_code'] ?? json['stationCode'] ?? '').toString(),
      stationName:
          (json['station_name'] ?? json['stationName'] ?? '').toString(),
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
    this.updatedAt,
    this.estimatedWaitMinutes = 0,
    this.elapsedDisplay = '00:00',
    this.orderSource = 'QR',
    this.isBarOnly = false,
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
  final DateTime? updatedAt;
  final int estimatedWaitMinutes;
  final String elapsedDisplay;
  final String orderSource;
  final bool isBarOnly;

  bool get isCancelled =>
      status.toUpperCase() == 'CANCELLED' ||
      paymentStatus.toUpperCase() == 'CANCELLED';

  bool get isQris => paymentMethod.toUpperCase() == 'QRIS';

  /// Hanya pesanan **Bayar Tunai di Kasir** yang menunggu verifikasi manual kasir.
  /// Pembayaran QRIS langsung masuk ke rekening toko & diverifikasi otomatis.
  bool get isPendingVerification =>
      !isCancelled &&
      !isQris &&
      (status.toUpperCase() == 'PENDING_PAYMENT' ||
          paymentStatus.toUpperCase() == 'UNPAID');

  bool get isCompleted => status.toUpperCase() == 'COMPLETED';

  /// Pesanan sudah lunas, tetapi masih diproses di Dapur (KDS) atau Area Bar
  /// sehingga HARUS tampil di Pusat Pesanan Aktif POS (BELUM masuk Laporan Penjualan).
  bool get isActiveInProgress =>
      !isCancelled &&
      !isPendingVerification &&
      !isUnpaidQris &&
      !isCompleted;

  /// Hanya pesanan yang benar-benar SELESAI (COMPLETED) atau DIBATALKAN (CANCELLED)
  /// yang masuk ke Laporan Penjualan Harian.
  bool get isFinalizedForReport => isCompleted || isCancelled;

  bool get hasBarItems =>
      isBarOnly || items.any((PosOrderItem it) => it.isDrinkOrBar);

  bool get isUnpaidQris =>
      !isCancelled &&
      isQris &&
      (status.toUpperCase() == 'PENDING_PAYMENT' ||
          paymentStatus.toUpperCase() == 'UNPAID');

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
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()),
      estimatedWaitMinutes: _toInt(
        json['estimated_wait_minutes'] ?? json['estimatedWaitMinutes'],
      ),
      orderSource:
          (json['order_source'] ?? json['orderSource'] ?? 'QR').toString(),
      isBarOnly:
          (json['is_bar_only'] ?? json['isBarOnly']) == true,
    );
  }

  PosOrder copyWith({
    String? status,
    String? paymentStatus,
    List<PosOrderItem>? items,
    String? orderSource,
    bool? isBarOnly,
  }) {
    return PosOrder(
      id: id,
      orderNumber: orderNumber,
      customerName: customerName,
      tableLabel: tableLabel,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      status: status ?? this.status,
      totalAmount: totalAmount,
      items: items ?? this.items,
      createdAt: createdAt,
      updatedAt: updatedAt,
      estimatedWaitMinutes: estimatedWaitMinutes,
      elapsedDisplay: elapsedDisplay,
      orderSource: orderSource ?? this.orderSource,
      isBarOnly: isBarOnly ?? this.isBarOnly,
    );
  }
}

int _toInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
