/// Status pemrosesan tiket dapur pada Kitchen Display System (KDS).
enum KitchenTicketStatus {
  waiting,
  cooking,
  completed,
  cancelled;

  /// Nilai status yang dikirim ke endpoint backend `PATCH /api/kds/orders/:id/status`.
  String get apiValue {
    switch (this) {
      case KitchenTicketStatus.waiting:
        return 'QUEUED';
      case KitchenTicketStatus.cooking:
        return 'COOKING';
      case KitchenTicketStatus.completed:
        return 'COMPLETED';
      case KitchenTicketStatus.cancelled:
        return 'CANCELLED';
    }
  }

  /// Label bahasa Indonesia untuk tampilan KDS.
  String get displayLabel {
    switch (this) {
      case KitchenTicketStatus.waiting:
        return 'MENUNGGU ANTREAN';
      case KitchenTicketStatus.cooking:
        return 'SEDANG DIMASAK';
      case KitchenTicketStatus.completed:
        return 'SELESAI';
      case KitchenTicketStatus.cancelled:
        return 'DIBATALKAN';
    }
  }

  /// Parsing fleksibel dari berbagai kemungkinan format status backend.
  static KitchenTicketStatus fromApi(String? raw) {
    final normalized = (raw ?? '').trim().toUpperCase();
    switch (normalized) {
      case 'COOKING':
      case 'IN_PROGRESS':
      case 'PREPARING':
      case 'PROCESSING':
        return KitchenTicketStatus.cooking;
      case 'READY':
      case 'DONE':
      case 'COMPLETED':
      case 'SERVED':
        return KitchenTicketStatus.completed;
      case 'CANCELLED':
      case 'CANCELED':
      case 'VOID':
        return KitchenTicketStatus.cancelled;
      case 'WAITING':
      case 'PENDING':
      case 'QUEUED':
      default:
        return KitchenTicketStatus.waiting;
    }
  }
}

/// Filter status berbentuk pil pada layar utama KDS.
enum KdsStatusFilter {
  all,
  waiting,
  cooking,
  overdue;

  String get label {
    switch (this) {
      case KdsStatusFilter.all:
        return 'Semua';
      case KdsStatusFilter.waiting:
        return 'Menunggu';
      case KdsStatusFilter.cooking:
        return 'Sedang Dimasak';
      case KdsStatusFilter.overdue:
        return 'Terlambat';
    }
  }
}

/// Opsi dropdown filter stasiun dapur.
class KitchenStationOption {
  const KitchenStationOption({
    required this.code,
    required this.name,
  });

  final String code;
  final String name;

  bool get isAll => code == 'ALL';

  bool get isBarOrDrinkStation {
    if (isAll) return false;
    final combined = '$code $name'.toLowerCase();
    return RegExp(r'\b(bar|minuman|beverage|drink|barista)\b')
        .hasMatch(combined);
  }

  String get fullLabel => isAll ? name : '$code $name';
}

/// Satu baris item makanan di dalam [KitchenTicket].
class KitchenTicketItem {
  const KitchenTicketItem({
    required this.id,
    required this.name,
    required this.quantity,
    this.note,
    this.status = KitchenTicketStatus.waiting,
    this.prepMinutes = 5,
    this.isCompleted = false,
    this.category = '',
    this.stationCode = '',
    this.stationName = '',
  });

  final String id;
  final String name;
  final int quantity;
  final String? note;
  final KitchenTicketStatus status;
  final int prepMinutes;
  final bool isCompleted;
  final String category;
  final String stationCode;
  final String stationName;

  bool get hasNote => note != null && note!.trim().isNotEmpty;

  /// True jika item termasuk kategori Minuman atau Stasiun Bar (tidak masuk KDS Dapur).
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

  factory KitchenTicketItem.fromJson(Map<String, dynamic> json) {
    final parsedStatus = KitchenTicketStatus.fromApi(json['status']?.toString());
    final rawCompleted = json['isCompleted'] ?? json['is_completed'];
    final completed = rawCompleted is bool
        ? rawCompleted
        : (rawCompleted != null
            ? rawCompleted.toString().toLowerCase() == 'true' ||
                rawCompleted.toString() == '1'
            : parsedStatus == KitchenTicketStatus.completed);

    return KitchenTicketItem(
      id: (json['id'] ?? json['orderItemId'] ?? json['order_item_id'] ?? '')
          .toString(),
      name: (json['name'] ?? json['menuName'] ?? json['menu_name'] ?? 'Menu')
          .toString(),
      quantity: _parseInt(json['quantity'] ?? json['qty'], fallback: 1),
      note: (json['note'] ?? json['notes'] ?? json['specialNote'])?.toString(),
      status: parsedStatus,
      prepMinutes: _parseInt(
        json['prepMinutes'] ?? json['prep_minutes'] ?? json['estimatedMinutes'],
        fallback: 5,
      ),
      isCompleted: completed,
      category: (json['menu_category'] ?? json['category'] ?? '').toString(),
      stationCode:
          (json['station_code'] ?? json['stationCode'] ?? '').toString(),
      stationName:
          (json['station_name'] ?? json['stationName'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'quantity': quantity,
      'note': note,
      'status': status.apiValue,
      'prepMinutes': prepMinutes,
      'isCompleted': isCompleted,
      'category': category,
      'stationCode': stationCode,
      'stationName': stationName,
    };
  }

  KitchenTicketItem copyWith({
    String? id,
    String? name,
    int? quantity,
    String? note,
    KitchenTicketStatus? status,
    int? prepMinutes,
    bool? isCompleted,
    String? category,
    String? stationCode,
    String? stationName,
  }) {
    return KitchenTicketItem(
      id: id ?? this.id,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      note: note ?? this.note,
      status: status ?? this.status,
      prepMinutes: prepMinutes ?? this.prepMinutes,
      isCompleted: isCompleted ?? this.isCompleted,
      category: category ?? this.category,
      stationCode: stationCode ?? this.stationCode,
      stationName: stationName ?? this.stationName,
    );
  }
}

/// Model utama tiket pesanan yang tampil pada papan KDS dapur.
class KitchenTicket {
  const KitchenTicket({
    String? id,
    required this.orderCode,
    required this.targetTitle,
    required this.stationCode,
    required this.stationName,
    required this.elapsedSeconds,
    required this.status,
    required this.items,
    this.slaThresholdSeconds = 900,
    this.estimatedMinutes = 8,
  }) : _explicitId = id;

  final String? _explicitId;
  final String orderCode;
  final String targetTitle;
  final String stationCode;
  final String stationName;
  final int elapsedSeconds;
  final KitchenTicketStatus status;
  final List<KitchenTicketItem> items;

  /// ID kanonik pesanan pada database backend (fallback ke [orderCode] tanpa `#`).
  String get id => _explicitId != null && _explicitId.isNotEmpty
      ? _explicitId
      : orderCode.replaceFirst('#', '');

  /// Batas SLA sebelum tiket ditandai `OVERDUE • TERLAMBAT` (default 15 menit = 900 detik).
  final int slaThresholdSeconds;

  /// Estimasi waktu masak tiket dalam menit untuk ringkasan antrean.
  final int estimatedMinutes;

  /// Badge stasiun lengkap (gabungan kode dan nama stasiun).
  String get fullStationBadge => '$stationCode $stationName';

  /// Tiket dianggap terlambat jika belum selesai/dibatalkan dan melewati batas SLA.
  bool get isOverdue =>
      status != KitchenTicketStatus.completed &&
      status != KitchenTicketStatus.cancelled &&
      elapsedSeconds >= slaThresholdSeconds;

  bool get isWaiting => status == KitchenTicketStatus.waiting;

  bool get isCooking => status == KitchenTicketStatus.cooking;

  bool get isCompleted => status == KitchenTicketStatus.completed;

  bool get isCancelled => status == KitchenTicketStatus.cancelled;

  /// Menyaring item Minuman / Stasiun Bar keluar dari tiket KDS Dapur.
  /// Mengembalikan `null` jika tidak ada satu pun item makanan tersisa.
  KitchenTicket? withoutBarDrinkItems() {
    final foodItems =
        items.where((KitchenTicketItem item) => !item.isDrinkOrBar).toList();
    if (foodItems.isEmpty) return null;

    final ticketStationIsBar = RegExp(
      r'\b(bar|minuman|beverage|drink|barista)\b',
    ).hasMatch('$stationCode $stationName'.toLowerCase());
    if (ticketStationIsBar &&
        foodItems.every(
          (i) => i.stationCode.isEmpty && i.stationName.isEmpty,
        )) {
      return null;
    }
    return copyWith(items: foodItems);
  }

  /// Total porsi item pada tiket ini.
  int get totalPortions =>
      items.fold<int>(0, (int sum, KitchenTicketItem item) => sum + item.quantity);

  /// True jika seluruh item pada tiket sudah dicentang selesai oleh koki.
  bool get allItemsCompleted =>
      items.isNotEmpty &&
      items.every((KitchenTicketItem item) => item.isCompleted);

  /// Jumlah baris item yang sudah ditandai selesai.
  int get completedItemsCount =>
      items.where((KitchenTicketItem item) => item.isCompleted).length;

  /// Total porsi yang masih belum selesai pada tiket ini.
  int get remainingPortions => items
      .where((KitchenTicketItem item) => !item.isCompleted)
      .fold<int>(0, (int sum, KitchenTicketItem item) => sum + item.quantity);

  /// Format timer real-time `MM:SS`.
  String get formattedElapsed {
    final safeSeconds = elapsedSeconds < 0 ? 0 : elapsedSeconds;
    final minutes = (safeSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (safeSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  /// Mencocokkan tiket terhadap filter pil aktif.
  bool matchesFilter(KdsStatusFilter filter) {
    if (isCompleted || isCancelled) return false;
    switch (filter) {
      case KdsStatusFilter.all:
        return true;
      case KdsStatusFilter.waiting:
        return isWaiting;
      case KdsStatusFilter.cooking:
        return isCooking;
      case KdsStatusFilter.overdue:
        return isOverdue;
    }
  }

  factory KitchenTicket.fromJson(Map<String, dynamic> json) {
    final rawItemsCandidate =
        json['items'] ?? json['orderItems'] ?? json['order_items'];
    final rawItems = rawItemsCandidate is List<dynamic>
        ? rawItemsCandidate
        : const <dynamic>[];
    final rawCode =
        (json['orderCode'] ?? json['order_code'] ?? '#ORD-0000').toString();
    final formattedCode = rawCode.startsWith('#') ? rawCode : '#$rawCode';
    return KitchenTicket(
      id: (json['id'] ?? json['orderId'] ?? json['order_id'])?.toString(),
      orderCode: formattedCode,
      targetTitle: (json['targetTitle'] ??
              json['target_title'] ??
              json['tableName'] ??
              json['table_label'] ??
              'Meja')
          .toString(),
      stationCode:
          (json['stationCode'] ?? json['station_code'] ?? '').toString(),
      stationName:
          (json['stationName'] ?? json['station_name'] ?? 'Dapur Utama')
              .toString(),
      elapsedSeconds: _parseInt(
        json['elapsedSeconds'] ?? json['elapsed_seconds'],
        fallback: 0,
      ),
      status: KitchenTicketStatus.fromApi(json['status']?.toString()),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(KitchenTicketItem.fromJson)
          .toList(),
      slaThresholdSeconds: _parseInt(
        json['slaThresholdSeconds'] ?? json['sla_threshold_seconds'],
        fallback: 900,
      ),
      estimatedMinutes: _parseInt(
        json['estimatedMinutes'] ?? json['estimated_minutes'],
        fallback: 8,
      ),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'orderCode': orderCode,
      'targetTitle': targetTitle,
      'stationCode': stationCode,
      'stationName': stationName,
      'elapsedSeconds': elapsedSeconds,
      'status': status.apiValue,
      'items': items.map((KitchenTicketItem item) => item.toJson()).toList(),
      'slaThresholdSeconds': slaThresholdSeconds,
      'estimatedMinutes': estimatedMinutes,
    };
  }

  KitchenTicket copyWith({
    String? id,
    String? orderCode,
    String? targetTitle,
    String? stationCode,
    String? stationName,
    int? elapsedSeconds,
    KitchenTicketStatus? status,
    List<KitchenTicketItem>? items,
    int? slaThresholdSeconds,
    int? estimatedMinutes,
  }) {
    return KitchenTicket(
      id: id ?? _explicitId,
      orderCode: orderCode ?? this.orderCode,
      targetTitle: targetTitle ?? this.targetTitle,
      stationCode: stationCode ?? this.stationCode,
      stationName: stationName ?? this.stationName,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      status: status ?? this.status,
      items: items ?? this.items,
      slaThresholdSeconds: slaThresholdSeconds ?? this.slaThresholdSeconds,
      estimatedMinutes: estimatedMinutes ?? this.estimatedMinutes,
    );
  }
}

/// Model ketersediaan stok menu dapur untuk panel kontrol Kepala Koki.
class KitchenMenuStock {
  const KitchenMenuStock({
    required this.menuId,
    required this.menuName,
    required this.stationName,
    required this.isAvailable,
  });

  final String menuId;
  final String menuName;
  final String stationName;
  final bool isAvailable;

  factory KitchenMenuStock.fromJson(Map<String, dynamic> json) {
    final rawAvailable = json['isAvailable'] ?? json['is_available'] ?? true;
    return KitchenMenuStock(
      menuId: (json['menuId'] ?? json['menu_id'] ?? json['id'] ?? '').toString(),
      menuName:
          (json['menuName'] ?? json['menu_name'] ?? json['name'] ?? 'Menu')
              .toString(),
      stationName:
          (json['stationName'] ?? json['station_name'] ?? 'Dapur Utama')
              .toString(),
      isAvailable: rawAvailable is bool
          ? rawAvailable
          : rawAvailable.toString().toLowerCase() == 'true' ||
              rawAvailable.toString() == '1',
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'menuId': menuId,
      'menuName': menuName,
      'stationName': stationName,
      'isAvailable': isAvailable,
    };
  }

  KitchenMenuStock copyWith({
    String? menuId,
    String? menuName,
    String? stationName,
    bool? isAvailable,
  }) {
    return KitchenMenuStock(
      menuId: menuId ?? this.menuId,
      menuName: menuName ?? this.menuName,
      stationName: stationName ?? this.stationName,
      isAvailable: isAvailable ?? this.isAvailable,
    );
  }
}

/// Hasil aktivasi perangkat outlet dari endpoint `POST /api/auth/device-login`.
class OutletActivationResult {
  const OutletActivationResult({
    required this.tenantId,
    required this.storeCode,
    required this.cafeName,
    required this.cafeEmail,
    required this.cafeAddress,
    required this.token,
    required this.stations,
    required this.isServerVerified,
  });

  final String tenantId;
  final String storeCode;
  final String cafeName;
  final String cafeEmail;
  final String cafeAddress;
  final String token;
  final List<KitchenStationOption> stations;
  final bool isServerVerified;
}

int _parseInt(dynamic value, {required int fallback}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}
