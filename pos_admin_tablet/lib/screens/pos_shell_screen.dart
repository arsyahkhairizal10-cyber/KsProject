import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/pos_models.dart';
import '../services/pos_api_service.dart';
import '../services/pos_session_store.dart';
import '../services/pos_sound_service.dart';
import '../theme/pos_theme.dart';
import '../utils/qris_generator.dart';
import '../widgets/pos_icon_rail.dart';
import '../widgets/pos_qr_box.dart';
import '../widgets/slide_to_confirm.dart';
import 'pos_auth_screen.dart';
import 'pos_business_settings_screen.dart';

/// Aplikasi lengkap **KITCHEN SYNCH — Cloud POS & Admin** (5 Layar + Backoffice).
///
/// Tata letak `Row` (`flex-direction: row`), latar `#0B0C0E`, Icon Rail kiri `72px`,
/// multi-tenant SaaS terhubung penuh ke `backend/` REST API & Socket.IO real-time.
class PosShellScreen extends StatefulWidget {
  const PosShellScreen({
    super.key,
    this.apiService,
    this.session,
    this.tenantId = '',
    this.storeCode = '',
    this.outletName = 'Outlet',
  });

  final PosApiService? apiService;
  final PosOutletSession? session;
  final String tenantId;
  final String storeCode;
  final String outletName;

  @override
  State<PosShellScreen> createState() => _PosShellScreenState();
}

class _PosShellScreenState extends State<PosShellScreen> {
  late final PosApiService _api;
  late final bool _ownsApi;
  late PosOutletSession _session;

  String get _tenantId => _session.tenantId;
  String get _storeCode => _session.storeCode;
  String get _outletName => _session.outletName;

  StreamSubscription<PosOrder>? _orderCreatedSub;
  StreamSubscription<PosOrder>? _orderUpdatedSub;
  StreamSubscription<Map<String, dynamic>>? _stockSub;
  StreamSubscription<Map<String, dynamic>>? _stationLoadSub;

  int _kitchenWaitMinutes = 0;
  int _activeKitchenOrders = 0;

  PosNavTab _activeTab = PosNavTab.cashier;

  // === State Layar 1: POS & Admin ===
  final TextEditingController _posSearchCtrl = TextEditingController();
  String _posSearchQuery = '';
  String _posCategory = 'Semua';
  bool _isDineIn = true;
  String? _selectedTableOption;
  String _paymentMethod = 'TUNAI'; // TUNAI | QRIS
  bool _isSubmittingPos = false;
  bool _isInitialLoading = false;

  // === State Layar 3: Admin Manajemen Menu & Stasiun ===
  final TextEditingController _adminSearchCtrl = TextEditingController();
  String _adminSearchQuery = '';
  String _adminStationFilter = 'Semua Stasiun';

  // === State Layar 4: Manajemen Meja & QR ===
  String _qrClientBaseUrl = 'https://kitchen-synch-qr-hazel.vercel.app';

  // === State Layar 5: Laporan Penjualan Harian ===
  DateTime _selectedReportDate = DateTime.now();

  List<PosMenu> _menus = <PosMenu>[];
  final Map<String, PosCartItem> _cart = <String, PosCartItem>{};
  List<PosOrder> _pendingQrOrders = <PosOrder>[];
  List<PosOrder> _activeOrders = <PosOrder>[];
  List<PosTableQr> _tables = <PosTableQr>[];
  List<PosStation> _stations = <PosStation>[];
  List<PosOrder> _completedOrders = <PosOrder>[];

  final PosSoundService _soundService = const PosSoundService();
  PosOrder? _incomingOrderAlert;
  bool _soundEnabled = true;

  static const List<String> _posCategories = <String>[
    'Semua',
    'Makanan Utama',
    'Minuman',
    'Camilan',
  ];

  List<String> get _adminStationFilters => <String>[
        'Semua Stasiun',
        ..._stations.map((s) => '${s.code} ${s.name}'.trim()),
      ];

  List<String> get _tableDropdownOptions => _tables
      .map((t) => '${t.tableLabel} • Kapasitas ${t.capacity} Orang')
      .toList();

  @override
  void initState() {
    super.initState();
    _ownsApi = widget.apiService == null;
    _api = widget.apiService ?? PosApiService();
    _session = widget.session ??
        PosOutletSession(
          tenantId: widget.tenantId,
          storeCode: widget.storeCode,
          outletName: widget.outletName,
        );

    _orderCreatedSub = _api.onOrderCreated.listen((PosOrder order) {
      if (!mounted) return;
      if (order.isUnpaidQris) return;
      _upsertOrderIntoBuckets(order, alertIfNew: true);
    });

    _orderUpdatedSub = _api.onOrderStatusUpdated.listen((PosOrder order) {
      if (!mounted) return;
      if (order.isUnpaidQris) return;
      final isFreshQrisPaid = order.isQris &&
          order.orderSource.toUpperCase() == 'QR' &&
          order.isActiveInProgress &&
          !_activeOrders.any((o) => o.id == order.id) &&
          !_completedOrders.any((o) => o.id == order.id);
      _upsertOrderIntoBuckets(order, alertIfNew: isFreshQrisPaid);
    });

    _stockSub = _api.onMenuStockChanged.listen((Map<String, dynamic> ev) {
      if (!mounted) return;
      final menuId = (ev['menuId'] ?? ev['menu_id'] ?? '').toString();
      final isAvail = ev['isAvailable'] ?? ev['is_available'] ?? true;
      setState(() {
        _menus = _menus
            .map(
              (m) => m.id == menuId
                  ? m.copyWith(isAvailable: isAvail == true)
                  : m,
            )
            .toList();
      });
    });

    _stationLoadSub =
        _api.onStationLoadUpdated.listen((Map<String, dynamic> ev) {
      if (!mounted) return;
      final wait = ev['estimated_wait_minutes'];
      final active = ev['active_orders_count'];
      setState(() {
        _kitchenWaitMinutes =
            wait is num ? wait.toInt() : int.tryParse('$wait') ?? 0;
        _activeKitchenOrders =
            active is num ? active.toInt() : int.tryParse('$active') ?? 0;
      });
    });

    _syncFromBackendIfEnabled();
  }

  Future<void> _syncFromBackendIfEnabled() async {
    if (!_api.enableNetwork || _tenantId.isEmpty) return;
    setState(() => _isInitialLoading = true);
    _api.connectRealtime(
      tenantId: _tenantId,
      storeCode: _storeCode,
    );
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      _api.fetchMenus(_tenantId, _storeCode),
      _api.fetchOrders(_tenantId, _storeCode),
      _api.fetchStations(_tenantId, _storeCode),
      _api.fetchTables(_tenantId, _storeCode),
    ]);
    if (!mounted) return;
    final remoteMenus = results[0] as List<PosMenu>;
    final remoteOrders = results[1] as List<PosOrder>;
    final remoteStations = results[2] as List<PosStation>;
    final remoteTables = results[3] as List<PosTableQr>;
    setState(() {
      _menus = remoteMenus;
      _pendingQrOrders =
          remoteOrders.where((o) => o.isPendingVerification).toList();
      _activeOrders =
          remoteOrders.where((o) => o.isActiveInProgress).toList();
      _completedOrders =
          remoteOrders.where((o) => o.isFinalizedForReport).toList();
      _stations = remoteStations;
      _tables = remoteTables;
      if (_tables.isNotEmpty && _selectedTableOption == null) {
        _selectedTableOption = _tableDropdownOptions.first;
      }
      _isInitialLoading = false;
    });
  }

  /// Menempatkan order ke bucket yang tepat secara konsisten:
  /// 1. `_pendingQrOrders`: QR Tunai belum dibayar (butuh verifikasi kasir)
  /// 2. `_activeOrders`: Sudah lunas (termasuk QRIS Lunas Otomatis & Walk-In Makanan)
  ///    yang masih diproses di Dapur / Bar (BELUM masuk Laporan Penjualan!)
  /// 3. `_completedOrders`: Hanya order yang sudah SELESAI (COMPLETED) atau DIBATALKAN (CANCELLED).
  void _upsertOrderIntoBuckets(PosOrder order, {bool alertIfNew = false}) {
    if (!mounted || order.isUnpaidQris) return;

    final wasKnownPending = _pendingQrOrders.any((o) => o.id == order.id);
    final wasKnownActive = _activeOrders.any((o) => o.id == order.id);

    setState(() {
      _pendingQrOrders =
          _pendingQrOrders.where((o) => o.id != order.id).toList();
      _activeOrders = _activeOrders.where((o) => o.id != order.id).toList();
      _completedOrders =
          _completedOrders.where((o) => o.id != order.id).toList();

      if (order.isPendingVerification) {
        _pendingQrOrders = <PosOrder>[order, ..._pendingQrOrders];
        if (alertIfNew && !wasKnownPending) {
          _incomingOrderAlert = order;
        }
      } else if (order.isActiveInProgress) {
        _activeOrders = <PosOrder>[order, ..._activeOrders];
        if (alertIfNew && !wasKnownActive) {
          _incomingOrderAlert = order;
        }
      } else if (order.isFinalizedForReport) {
        _completedOrders = <PosOrder>[order, ..._completedOrders];
        if (_incomingOrderAlert?.id == order.id) {
          _incomingOrderAlert = null;
        }
      }
    });

    if (alertIfNew &&
        ((order.isPendingVerification && !wasKnownPending) ||
            (order.isActiveInProgress && !wasKnownActive))) {
      if (_soundEnabled) {
        _soundService.playIncomingOrderChime();
      }
    }
  }

  bool _isTableOccupiedLive(PosTableQr tb) {
    final labelLower = tb.tableLabel.toLowerCase();
    final hasLive = <PosOrder>[..._pendingQrOrders, ..._activeOrders].any(
      (o) => o.tableLabel.toLowerCase().contains(labelLower),
    );
    return hasLive || tb.isOccupied;
  }

  @override
  void dispose() {
    _orderCreatedSub?.cancel();
    _orderUpdatedSub?.cancel();
    _stockSub?.cancel();
    _stationLoadSub?.cancel();
    _posSearchCtrl.dispose();
    _adminSearchCtrl.dispose();
    if (_ownsApi) {
      _api.dispose();
    }
    super.dispose();
  }

  int get _cartTotal =>
      _cart.values.fold<int>(0, (sum, item) => sum + item.lineTotal);

  void _showFeedback(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(88, 0, 24, 16),
          backgroundColor: PosPalette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: PosPalette.orange),
          ),
          content: Text(
            msg,
            style: const TextStyle(
              color: PosPalette.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
  }

  void _addToCart(PosMenu menu) {
    if (!menu.isAvailable) return;
    setState(() {
      final existing = _cart[menu.id];
      _cart[menu.id] = PosCartItem(
        menu: menu,
        quantity: (existing?.quantity ?? 0) + 1,
        note: existing?.note ?? '',
      );
    });
  }

  void _updateCartQty(String menuId, int nextQty) {
    final existing = _cart[menuId];
    if (existing == null) return;
    setState(() {
      if (nextQty <= 0) {
        _cart.remove(menuId);
      } else {
        _cart[menuId] = existing.copyWith(quantity: nextQty);
      }
    });
  }

  Future<void> _editCartNote(PosCartItem item) async {
    final ctrl = TextEditingController(text: item.note);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: Text(
          'Catatan • ${item.menu.name}',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Contoh: Pedas sedang, less sugar...',
            filled: true,
            fillColor: PosPalette.canvas,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: PosPalette.border),
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
            ),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result == null || !mounted) return;
    setState(() {
      _cart[item.menu.id] = item.copyWith(note: result);
    });
  }

  Future<void> _processCheckoutAndSendToKitchen() async {
    if (_cart.isEmpty || _isSubmittingPos) return;

    final total = _cartTotal;
    final items = _cart.values.toList();
    final isCash = _paymentMethod == 'TUNAI';
    final hasKitchenFood = items.any((item) => !item.menu.isDrinkOrBar);
    final dynamicQrisPayload = QrisPayloadGenerator.generateDynamicQris(
      storeCode: _storeCode.isEmpty ? 'KS-OUTLET' : _storeCode,
      outletName: _outletName,
      amount: total,
      city: _session.city.isEmpty ? 'JAKARTA' : _session.city,
      bankName: _session.bankName,
      bankAccountNumber: _session.bankAccountNumber,
      bankAccountHolder: _session.bankAccountHolder,
      qrisMerchantId: _session.qrisMerchantId,
      qrisStaticPayload: _session.qrisStaticPayload,
    );
    final staticQrisCheck =
        QrisPayloadGenerator.inspectStaticQris(_session.qrisStaticPayload);

    final customerCtrl = TextEditingController();
    final cashPaidCtrl = TextEditingController(text: '$total');

    final checkoutConfirm = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final paidAmount = int.tryParse(cashPaidCtrl.text.trim()) ?? 0;
          final change = (paidAmount - total).clamp(0, 999999999);
          final cashEnough = !isCash || paidAmount >= total;

          return AlertDialog(
            backgroundColor: PosPalette.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: PosPalette.border),
            ),
            title: Text(
              isCash
                  ? 'Pembayaran Tunai (Cash)'
                  : 'Pembayaran QRIS Dinamis',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            content: SizedBox(
              width: 430,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: PosPalette.canvas,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: PosPalette.border),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          const Text(
                            'Total Tagihan',
                            style: TextStyle(
                              color: PosPalette.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            formatRupiah(total),
                            style: const TextStyle(
                              color: PosPalette.orange,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!hasKitchenFood) ...<Widget>[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: PosPalette.elevated,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: PosPalette.border),
                        ),
                        child: const Row(
                          children: <Widget>[
                            Icon(
                              Icons.local_cafe_rounded,
                              size: 16,
                              color: PosPalette.orange,
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Pesanan minuman / bar ditangani langsung di Kasir & Barista (tidak dikirim ke layar KDS Dapur).',
                                style: TextStyle(
                                  color: PosPalette.textSecondary,
                                  fontSize: 11.5,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (!isCash) ...<Widget>[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: PosPalette.canvas,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: PosPalette.orangeBorder),
                        ),
                        child: Column(
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: PosPalette.orangeSoftBg,
                                borderRadius: BorderRadius.circular(6),
                                border:
                                    Border.all(color: PosPalette.orangeBorder),
                              ),
                              child: const Text(
                                'QRIS OTOMATIS • NOMINAL TERKUNCI',
                                style: TextStyle(
                                  color: PosPalette.orange,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            PosQrBox(
                              key: const ValueKey<String>(
                                'pos_dynamic_qris_box',
                              ),
                              payload: dynamicQrisPayload,
                              size: 204,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _outletName,
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            if (staticQrisCheck.isValid) ...<Widget>[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: PosPalette.greenBg,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: PosPalette.greenBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const Icon(
                                      Icons.verified_rounded,
                                      size: 13,
                                      color: PosPalette.green,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'QRIS Resmi: ${staticQrisCheck.merchantName.isNotEmpty ? staticQrisCheck.merchantName : _session.bankDisplaySummary}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: PosPalette.green,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...<Widget>[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: PosPalette.orangeSoftBg,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: PosPalette.orangeBorder,
                                  ),
                                ),
                                child: const Text(
                                  'Tempel String QRIS Statis resmi toko di Pengaturan POS → Profil Bisnis agar QRIS ini valid dipindai di m-Banking / e-Wallet.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: PosPalette.orange,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            Text(
                              'Pindai menggunakan e-Wallet atau m-Banking. Nominal ${formatRupiah(total)} otomatis masuk ke rekening toko.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: PosPalette.textSecondary,
                                fontSize: 11.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: customerCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nama Pelanggan (Opsional)',
                        hintText: 'Contoh: Budi / Walk-In',
                      ),
                    ),
                    if (isCash) ...<Widget>[
                      const SizedBox(height: 12),
                      TextField(
                        controller: cashPaidCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setDialogState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Uang Diterima (Rp)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <int>{total, 50000, 100000, 200000}
                            .map((nominal) {
                          return ActionChip(
                            label: Text(
                              nominal == total
                                  ? 'Uang Pas'
                                  : formatRupiah(nominal),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            backgroundColor: PosPalette.elevated,
                            side: const BorderSide(color: PosPalette.border),
                            onPressed: () {
                              cashPaidCtrl.text = '$nominal';
                              setDialogState(() {});
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          const Text(
                            'Kembalian',
                            style: TextStyle(
                              color: PosPalette.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            cashEnough
                                ? formatRupiah(change)
                                : 'Uang kurang ${formatRupiah(total - paidAmount)}',
                            style: TextStyle(
                              color: cashEnough
                                  ? PosPalette.green
                                  : PosPalette.redText,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    SlideToConfirm(
                      key: const ValueKey<String>('pos_confirm_checkout_btn'),
                      enabled: cashEnough,
                      label: isCash
                          ? (hasKitchenFood
                              ? 'Geser Bayar & Kirim Dapur'
                              : 'Geser Bayar & Selesai (Bar)')
                          : (hasKitchenFood
                              ? 'Geser Konfirmasi QRIS Lunas'
                              : 'Geser QRIS Lunas (Bar)'),
                      confirmedLabel: 'Pembayaran Dikonfirmasi',
                      onConfirmed: () => Navigator.of(ctx).pop(<String, dynamic>{
                        'customerName': customerCtrl.text.trim().isEmpty
                            ? 'Pelanggan Kasir'
                            : customerCtrl.text.trim(),
                        'paidAmount': isCash ? paidAmount : total,
                        'change': isCash ? change : 0,
                      }),
                    ),
                  ],
                ),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Batal'),
              ),
            ],
          );
        },
      ),
    );
    customerCtrl.dispose();
    cashPaidCtrl.dispose();

    if (checkoutConfirm == null || !mounted) return;

    setState(() => _isSubmittingPos = true);

    final selectedTable = _selectedTableOption;
    final tableShort = _isDineIn
        ? (selectedTable != null && selectedTable.isNotEmpty
            ? 'Dine-In • ${selectedTable.split(' • ').first}'
            : 'Dine-In')
        : 'Takeaway';
    final customerName =
        (checkoutConfirm['customerName'] ?? 'Pelanggan Kasir').toString();
    final paidAmount = (checkoutConfirm['paidAmount'] as int?) ?? total;
    final changeAmount = (checkoutConfirm['change'] as int?) ?? 0;

    final created = await _api.createWalkInOrder(
      tenantId: _tenantId,
      storeCode: _storeCode,
      customerName: customerName,
      tableLabel: tableShort,
      paymentMethod: _paymentMethod == 'QRIS' ? 'QRIS' : 'CASHIER',
      items: items,
    );

    if (!mounted) return;
    if (created == null) {
      setState(() => _isSubmittingPos = false);
      _showFeedback('Gagal mengirim pesanan. Periksa koneksi server backend.');
      return;
    }

    // Tandai lunas -> QUEUED agar item makanan langsung masuk KDS Dapur.
    // Jika pesanan hanya berisi minuman/stasiun bar, backend otomatis menandai COMPLETED
    // tanpa mengirim tiket ke KDS Dapur.
    final updated = await _api.updateOrderStatus(
      tenantId: _tenantId,
      storeCode: _storeCode,
      orderId: created.id,
      status: 'QUEUED',
    );

    if (!mounted) return;
    final fallbackItems = items
        .map(
          (e) => PosOrderItem(
            id: e.menu.id,
            menuName: e.menu.name,
            quantity: e.quantity,
            lineTotal: e.lineTotal,
            note: e.note,
            category: e.menu.category,
            stationCode: e.menu.stationCode,
            stationName: e.menu.stationFullName,
          ),
        )
        .toList();
    final basePaidOrder = updated ??
        created.copyWith(
          status: hasKitchenFood ? 'QUEUED' : 'COMPLETED',
          paymentStatus: 'PAID',
          orderSource: 'POS',
          isBarOnly: !hasKitchenFood,
        );
    final paidOrder = basePaidOrder.items.isEmpty
        ? basePaidOrder.copyWith(items: fallbackItems)
        : basePaidOrder;

    _upsertOrderIntoBuckets(paidOrder);
    setState(() {
      _cart.clear();
      _isSubmittingPos = false;
    });

    await _showDigitalReceiptDialog(
      order: paidOrder,
      items: items,
      paidAmount: paidAmount,
      changeAmount: changeAmount,
    );
  }

  Future<void> _showDigitalReceiptDialog({
    required PosOrder order,
    required List<PosCartItem> items,
    required int paidAmount,
    required int changeAmount,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: PosPalette.border),
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Icon(
                Icons.check_circle_rounded,
                color: PosPalette.green,
                size: 40,
              ),
              const SizedBox(height: 8),
              Text(
                _outletName,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PosPalette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (_session.address.isNotEmpty)
                Text(
                  _session.address,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: PosPalette.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                '${order.displayOrderCode} • ${order.tableLabel}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PosPalette.orange,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              const Divider(color: PosPalette.divider, height: 1),
              const SizedBox(height: 10),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '${item.quantity}x ${item.menu.name}',
                          style: const TextStyle(
                            color: PosPalette.textPrimary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      Text(
                        formatRupiah(item.lineTotal),
                        style: const TextStyle(
                          color: PosPalette.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              const Divider(color: PosPalette.divider, height: 1),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  const Text(
                    'Total Pembayaran',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  Text(
                    formatRupiah(order.totalAmount),
                    style: const TextStyle(
                      color: PosPalette.textPrimary,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'Dibayar ($_paymentMethod)',
                    style: const TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    formatRupiah(paidAmount),
                    style: const TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              if (changeAmount > 0) ...<Widget>[
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    const Text(
                      'Kembalian',
                      style: TextStyle(
                        color: PosPalette.green,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      formatRupiah(changeAmount),
                      style: const TextStyle(
                        color: PosPalette.green,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: PosPalette.orange,
                  foregroundColor: const Color(0xFF0B0C0E),
                ),
                child: const Text(
                  'Transaksi Baru',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmQrOrder(PosOrder order) async {
    final updated = await _api.updateOrderStatus(
      tenantId: _tenantId,
      storeCode: _storeCode,
      orderId: order.id,
      status: 'QUEUED',
    );
    if (!mounted) return;
    final resolved = updated != null
        ? (updated.items.isEmpty && order.items.isNotEmpty
            ? updated.copyWith(items: order.items)
            : updated)
        : order.copyWith(
            status: order.isBarOnly ? 'COOKING' : 'QUEUED',
            paymentStatus: 'PAID',
          );
    _upsertOrderIntoBuckets(resolved);
    _showFeedback(
      resolved.isBarOnly
          ? '${order.displayOrderCode} (${order.tableLabel}) lunas — masuk Pesanan Aktif (Siapkan di Bar).'
          : '${order.displayOrderCode} (${order.tableLabel}) lunas — masuk Pesanan Aktif & diteruskan ke KDS Dapur.',
    );
  }

  Future<void> _markActiveOrderCompleted(PosOrder order) async {
    final updated = await _api.updateOrderStatus(
      tenantId: _tenantId,
      storeCode: _storeCode,
      orderId: order.id,
      status: 'COMPLETED',
    );
    if (!mounted) return;
    if (_api.enableNetwork && updated == null) {
      _showFeedback(
        'Gagal menandai ${order.displayOrderCode} selesai. Periksa koneksi server.',
      );
      return;
    }
    final completed = updated != null
        ? (updated.items.isEmpty && order.items.isNotEmpty
            ? updated.copyWith(items: order.items)
            : updated)
        : order.copyWith(status: 'COMPLETED', paymentStatus: 'PAID');
    _upsertOrderIntoBuckets(completed);
    _showFeedback(
      '${order.displayOrderCode} selesai disajikan & resmi masuk Laporan Penjualan Harian.',
    );
  }

  Future<void> _toggleMenuStock(PosMenu menu, bool nextAvail) async {
    setState(() {
      _menus = _menus
          .map((m) => m.id == menu.id ? m.copyWith(isAvailable: nextAvail) : m)
          .toList();
      if (!nextAvail) {
        _cart.remove(menu.id);
      }
    });
    await _api.toggleMenuStock(
      tenantId: _tenantId,
      storeCode: _storeCode,
      menuId: menu.id,
      isAvailable: nextAvail,
    );
  }

  Future<void> _openAddOrEditMenuDialog({PosMenu? editing}) async {
    final nameCtrl = TextEditingController(text: editing?.name ?? '');
    final priceCtrl = TextEditingController(
      text: editing != null ? '${editing.price}' : '',
    );
    final prepCtrl = TextEditingController(
      text: editing != null ? '${editing.prepMinutes}' : '8',
    );
    var category = editing?.category ?? 'Makanan Utama';
    final stationOptions = _stations.isNotEmpty
        ? _stations.map((s) => '${s.code} ${s.name}'.trim()).toList()
        : <String>['Dapur Utama'];
    var stationFull = editing != null && stationOptions.contains(editing.stationFullName)
        ? editing.stationFullName
        : stationOptions.first;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: PosPalette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: PosPalette.border),
          ),
          title: Text(
            editing == null ? 'Tambah Menu Baru' : 'Edit Menu',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Menu'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Harga (Rp)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: prepCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Estimasi Waktu Masak (menit)',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  dropdownColor: PosPalette.surface,
                  decoration: const InputDecoration(labelText: 'Kategori'),
                  items: const <String>['Makanan Utama', 'Minuman', 'Camilan']
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => category = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: stationFull,
                  dropdownColor: PosPalette.surface,
                  decoration:
                      const InputDecoration(labelText: 'Stasiun KDS Tujuan'),
                  items: stationOptions
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => stationFull = v);
                  },
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: PosPalette.orange,
                foregroundColor: const Color(0xFF0B0C0E),
              ),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && nameCtrl.text.trim().isNotEmpty && mounted) {
      final price = int.tryParse(priceCtrl.text.trim()) ?? 0;
      final prep = int.tryParse(prepCtrl.text.trim()) ?? 8;
      final matchedStation = _stations.cast<PosStation?>().firstWhere(
            (s) => s != null && '${s.code} ${s.name}'.trim() == stationFull,
            orElse: () => null,
          );
      if (editing == null) {
        final created = await _api.createMenu(
          tenantId: _tenantId,
          storeCode: _storeCode,
          name: nameCtrl.text.trim(),
          category: category,
          price: price,
          prepMinutes: prep,
          stationId: matchedStation?.id,
        );
        if (created != null && mounted) {
          setState(() => _menus = <PosMenu>[..._menus, created]);
          _showFeedback('Menu "${created.name}" berhasil ditambahkan.');
        } else if (mounted) {
          _showFeedback('Gagal menambahkan menu ke server.');
        }
      } else {
        final updated = await _api.updateMenu(
          tenantId: _tenantId,
          storeCode: _storeCode,
          menuId: editing.id,
          name: nameCtrl.text.trim(),
          category: category,
          price: price,
          prepMinutes: prep,
          stationId: matchedStation?.id,
        );
        if (updated != null && mounted) {
          setState(() {
            _menus = _menus
                .map((m) => m.id == editing.id ? updated : m)
                .toList();
          });
          _showFeedback('Menu "${updated.name}" berhasil diperbarui.');
        } else if (mounted) {
          _showFeedback('Gagal memperbarui menu di server.');
        }
      }
    }
    nameCtrl.dispose();
    priceCtrl.dispose();
    prepCtrl.dispose();
  }

  Future<void> _addTable() async {
    final numCtrl = TextEditingController(
      text: (_tables.length + 1).toString().padLeft(2, '0'),
    );
    final capCtrl = TextEditingController(text: '4');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: const Text(
          'Tambah Meja & QR Code Baru',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: numCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nomor Meja (mis. 05 / VIP-1)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: capCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Kapasitas Kursi (Orang)',
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
            ),
            child: const Text('Buat Meja & QR'),
          ),
        ],
      ),
    );

    if (ok == true && numCtrl.text.trim().isNotEmpty && mounted) {
      final created = await _api.createTable(
        tenantId: _tenantId,
        storeCode: _storeCode,
        tableNumber: numCtrl.text.trim(),
        capacity: int.tryParse(capCtrl.text.trim()) ?? 4,
      );
      if (!mounted) return;
      if (created != null) {
        setState(() {
          _tables = <PosTableQr>[..._tables, created];
          _selectedTableOption ??= _tableDropdownOptions.first;
        });
        _showFeedback('${created.tableLabel} beserta QR Code berhasil ditambahkan.');
      } else {
        _showFeedback('Gagal menambah meja ke server.');
      }
    }
    numCtrl.dispose();
    capCtrl.dispose();
  }

  Future<void> _logoutCompanyAccount() async {
    await PosSessionStore.clearCompanySession();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PosAuthScreen(
          initialBaseUrl: _api.baseUrl,
          apiService: widget.apiService,
        ),
      ),
    );
  }

  void _openBusinessSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PosBusinessSettingsScreen(
          api: _api,
          session: _session,
          stations: _stations,
          onSessionUpdated: (updated) {
            if (!mounted) return;
            setState(() => _session = updated);
          },
          onStationsUpdated: (nextStations) {
            if (!mounted) return;
            setState(() => _stations = nextStations);
          },
          onRequestCompanyLogout: _logoutCompanyAccount,
        ),
      ),
    );
  }

  Widget _buildIncomingOrderAlertBanner() {
    final alert = _incomingOrderAlert;
    if (alert == null) return const SizedBox.shrink();
    final isCashPending = alert.isPendingVerification;
    final itemsPreview = alert.items
        .map((e) => '${e.quantity}x ${e.menuName}')
        .take(3)
        .join(', ');

    return Container(
      key: const ValueKey<String>('pos_incoming_order_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: isCashPending ? PosPalette.orangeSoftBg : PosPalette.greenBg,
        border: Border(
          bottom: BorderSide(
            color:
                isCashPending ? PosPalette.orange : PosPalette.greenBorder,
            width: 1.2,
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isCashPending
                ? Icons.notifications_active_rounded
                : Icons.check_circle_rounded,
            size: 19,
            color: isCashPending ? PosPalette.orange : PosPalette.green,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  isCashPending
                      ? 'Pesanan QR Bayar Tunai Baru • ${alert.displayOrderCode} (${alert.tableLabel})'
                      : (alert.isBarOnly
                          ? 'Pesanan QRIS Minuman Lunas Otomatis • ${alert.displayOrderCode} (${alert.tableLabel}) — Siapkan di Bar!'
                          : 'Pesanan QRIS Lunas Otomatis • ${alert.displayOrderCode} (${alert.tableLabel}) — Masuk Dapur${alert.hasBarItems ? " & Ada Minuman Bar!" : ""}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        isCashPending ? PosPalette.orange : PosPalette.green,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (itemsPreview.isNotEmpty)
                  Text(
                    '$itemsPreview • ${formatRupiah(alert.totalAmount)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            height: 32,
            child: ElevatedButton(
              onPressed: () {
                setState(() {
                  _activeTab = PosNavTab.qrVerification;
                  _incomingOrderAlert = null;
                });
              },
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isCashPending ? PosPalette.orange : PosPalette.green,
                foregroundColor: const Color(0xFF0B0C0E),
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text(
                'Lihat Pesanan →',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Tutup notifikasi',
            onPressed: () => setState(() => _incomingOrderAlert = null),
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: PosPalette.textSecondary,
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PosPalette.canvas,
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            PosIconRail(
              activeTab: _activeTab,
              onSelectTab: (tab) => setState(() => _activeTab = tab),
              pendingQrCount: _pendingQrOrders.length + _activeOrders.length,
              onTapSettings: _openBusinessSettings,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildIncomingOrderAlertBanner(),
                  Expanded(child: _buildActiveScreen()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveScreen() {
    switch (_activeTab) {
      case PosNavTab.cashier:
        return _buildCashierPosScreen();
      case PosNavTab.qrVerification:
        return _buildQrVerificationScreen();
      case PosNavTab.menuAndStation:
        return _buildMenuStationAdminScreen();
      case PosNavTab.tableAndQr:
        return _buildTableQrGeneratorScreen();
      case PosNavTab.dailyReport:
        return _buildDailyReportScreen();
    }
  }

  // ===========================================================================
  // LAYAR 1: KITCHEN SYNCH — POS & Admin (Kasir)
  // ===========================================================================
  Widget _buildCashierPosScreen() {
    final q = _posSearchQuery.trim().toLowerCase();
    final filtered = _menus.where((m) {
      if (_posCategory != 'Semua' && m.category != _posCategory) return false;
      if (q.isNotEmpty &&
          !m.name.toLowerCase().contains(q) &&
          !m.stationCode.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Area Tengah: Outlet Pill + Search + Category Pills + 3-Col Menu Grid
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Top Row: Outlet status pill + Search box
                Row(
                  children: <Widget>[
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: PosPalette.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: PosPalette.border),
                      ),
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _api.isConnectedNotifier,
                        builder: (_, connected, __) => Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: connected
                                    ? PosPalette.green
                                    : PosPalette.textSecondary,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _activeKitchenOrders > 0
                                  ? '$_outletName • $_storeCode • Dapur ~$_kitchenWaitMinutes mnt'
                                  : '$_outletName • $_storeCode',
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: SizedBox(
                        height: 40,
                        child: TextField(
                          controller: _posSearchCtrl,
                          onChanged: (v) => setState(() => _posSearchQuery = v),
                          style: const TextStyle(
                            color: PosPalette.textPrimary,
                            fontSize: 13,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Cari menu atau kode...',
                            hintStyle: const TextStyle(
                              color: PosPalette.textSecondary,
                              fontSize: 13,
                            ),
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: PosPalette.textSecondary,
                            ),
                            filled: true,
                            fillColor: PosPalette.surface,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  const BorderSide(color: PosPalette.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  const BorderSide(color: PosPalette.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  const BorderSide(color: PosPalette.orange),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Category Chips Row
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _posCategories.map((cat) {
                      final active = cat == _posCategory;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Material(
                          color:
                              active ? PosPalette.orange : PosPalette.surface,
                          borderRadius: BorderRadius.circular(20),
                          child: InkWell(
                            onTap: () => setState(() => _posCategory = cat),
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: active
                                      ? PosPalette.orange
                                      : PosPalette.border,
                                ),
                              ),
                              child: Text(
                                cat,
                                style: TextStyle(
                                  color: active
                                      ? const Color(0xFF0B0C0E)
                                      : PosPalette.textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 16),

                // 3-Column Menu Grid
                Expanded(
                  child: _isInitialLoading
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: PosPalette.orange,
                          ),
                        )
                      : filtered.isEmpty
                          ? Center(
                              child: Container(
                                padding: const EdgeInsets.all(28),
                                decoration: BoxDecoration(
                                  color: PosPalette.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: PosPalette.border),
                                ),
                                child: const Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      Icons.restaurant_menu_rounded,
                                      size: 36,
                                      color: PosPalette.textSecondary,
                                    ),
                                    SizedBox(height: 10),
                                    Text(
                                      'Menu Belum Tersedia',
                                      style: TextStyle(
                                        color: PosPalette.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Tambahkan menu dari tab Manajemen Menu atau periksa koneksi server.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: PosPalette.textSecondary,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : GridView.builder(
                              itemCount: filtered.length,
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 300,
                                crossAxisSpacing: 14,
                                mainAxisSpacing: 14,
                                mainAxisExtent: 158,
                              ),
                              itemBuilder: (context, idx) {
                                final m = filtered[idx];
                                return _PosMenuGridCard(
                                  menu: m,
                                  onAdd: () => _addToCart(m),
                                );
                              },
                            ),
                ),
              ],
            ),
          ),
        ),

        // Panel Kanan: Pesanan Baru (370px)
        Container(
          width: 370,
          decoration: const BoxDecoration(
            color: PosPalette.panelBg,
            border: Border(left: BorderSide(color: PosPalette.border)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header: Pesanan Baru + Dine-In / Takeaway Toggle
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      'Pesanan Baru',
                      style: TextStyle(
                        color: PosPalette.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: PosPalette.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: PosPalette.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        _SegmentChip(
                          label: 'Dine-In',
                          selected: _isDineIn,
                          onTap: () => setState(() => _isDineIn = true),
                        ),
                        _SegmentChip(
                          label: 'Takeaway',
                          selected: !_isDineIn,
                          onTap: () => setState(() => _isDineIn = false),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Dropdown Meja
              if (_isDineIn) ...<Widget>[
                Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: PosPalette.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: PosPalette.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _tableDropdownOptions.contains(_selectedTableOption)
                          ? _selectedTableOption
                          : null,
                      hint: const Text(
                        'Pilih meja dine-in...',
                        style: TextStyle(
                          color: PosPalette.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                      isExpanded: true,
                      dropdownColor: PosPalette.surface,
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: PosPalette.textSecondary,
                      ),
                      style: const TextStyle(
                        color: PosPalette.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      items: _tableDropdownOptions
                          .map(
                            (t) => DropdownMenuItem<String>(
                              value: t,
                              child: Text(t),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _selectedTableOption = v);
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Cart Item List
              Expanded(
                child: _cart.isEmpty
                    ? const Center(
                        child: Text(
                          'Pilih menu di sebelah kiri untuk membuat pesanan.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: PosPalette.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _cart.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, idx) {
                          final item = _cart.values.elementAt(idx);
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: PosPalette.surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: PosPalette.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        '${item.quantity}× ${item.menu.name}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: PosPalette.textPrimary,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      formatRupiah(item.lineTotal),
                                      style: const TextStyle(
                                        color: PosPalette.textPrimary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 9),
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: InkWell(
                                          onTap: () => _editCartNote(item),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: PosPalette.elevated,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              border: Border.all(
                                                color: PosPalette.border,
                                              ),
                                            ),
                                            child: Text(
                                              item.note.isEmpty
                                                  ? '+ Catatan'
                                                  : item.note,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: PosPalette.textSecondary,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: PosPalette.elevated,
                                        borderRadius: BorderRadius.circular(7),
                                        border: Border.all(
                                          color: PosPalette.border,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          InkWell(
                                            onTap: () => _updateCartQty(
                                              item.menu.id,
                                              item.quantity - 1,
                                            ),
                                            child: const SizedBox(
                                              width: 26,
                                              height: 26,
                                              child: Icon(
                                                Icons.remove_rounded,
                                                size: 14,
                                                color: PosPalette.textSecondary,
                                              ),
                                            ),
                                          ),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              minWidth: 20,
                                            ),
                                            child: Text(
                                              '${item.quantity}',
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                color: PosPalette.textPrimary,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          InkWell(
                                            onTap: () => _updateCartQty(
                                              item.menu.id,
                                              item.quantity + 1,
                                            ),
                                            child: const SizedBox(
                                              width: 26,
                                              height: 26,
                                              child: Icon(
                                                Icons.add_rounded,
                                                size: 14,
                                                color: PosPalette.textPrimary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),

              const SizedBox(height: 12),
              const Divider(color: PosPalette.divider, height: 1),
              const SizedBox(height: 14),

              // Total Tagihan
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      'Total Tagihan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: PosPalette.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    formatRupiah(_cartTotal),
                    key: const ValueKey<String>('pos_cart_total'),
                    style: const TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Payment Method Toggle: Tunai (Cash) | QRIS Instan
              Row(
                children: <Widget>[
                  Expanded(
                    child: _PaymentMethodToggle(
                      label: 'Tunai (Cash)',
                      selected: _paymentMethod == 'TUNAI',
                      onTap: () => setState(() => _paymentMethod = 'TUNAI'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PaymentMethodToggle(
                      label: 'QRIS Instan',
                      selected: _paymentMethod == 'QRIS',
                      onTap: () => setState(() => _paymentMethod = 'QRIS'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Primary Orange Checkout Button
              SizedBox(
                height: 46,
                child: ElevatedButton(
                  key: const ValueKey<String>('pos_checkout_button'),
                  onPressed: _cart.isEmpty || _isSubmittingPos
                      ? null
                      : _processCheckoutAndSendToKitchen,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PosPalette.orange,
                    foregroundColor: const Color(0xFF0B0C0E),
                    elevation: 0,
                    shadowColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: const Text('Proses Pembayaran & Kirim ke Dapur'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // LAYAR 2: KITCHEN SYNCH — Pesanan Masuk & Aktif (Tunai QR & QRIS Lunas Aktif)
  // ===========================================================================
  Widget _buildQrVerificationScreen() {
    final totalLive = _pendingQrOrders.length + _activeOrders.length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Pesanan Masuk & Aktif (Self-Order & Dapur/Bar)',
                      style: TextStyle(
                        color: PosPalette.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Pantau pesanan QR Bayar Tunai & pesanan QRIS Lunas Otomatis yang sedang diproses di Dapur/Bar sebelum masuk Laporan Penjualan.',
                      style: TextStyle(
                        color: PosPalette.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: _soundEnabled
                    ? 'Suara Notifikasi Aktif (Klik untuk bisukan)'
                    : 'Suara Notifikasi Bisu (Klik untuk aktifkan)',
                onPressed: () =>
                    setState(() => _soundEnabled = !_soundEnabled),
                icon: Icon(
                  _soundEnabled
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_off_outlined,
                  size: 20,
                  color: _soundEnabled
                      ? PosPalette.orange
                      : PosPalette.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                decoration: BoxDecoration(
                  color: PosPalette.orangeSoftBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: PosPalette.orange),
                ),
                child: Text(
                  '${_pendingQrOrders.length} Menunggu Konfirmasi',
                  style: const TextStyle(
                    color: PosPalette.orange,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                decoration: BoxDecoration(
                  color: PosPalette.greenBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: PosPalette.greenBorder),
                ),
                child: Text(
                  '${_activeOrders.length} Sedang Diproses',
                  style: const TextStyle(
                    color: PosPalette.green,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(color: PosPalette.divider, height: 1),
          const SizedBox(height: 20),

          if (totalLive == 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(42),
              decoration: BoxDecoration(
                color: PosPalette.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: PosPalette.border),
              ),
              child: const Column(
                children: <Widget>[
                  Icon(
                    Icons.check_circle_outline_rounded,
                    color: PosPalette.green,
                    size: 36,
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Belum Ada Pesanan Aktif',
                    style: TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Pesanan QR Meja (Tunai maupun QRIS Lunas Otomatis) dan pesanan dapur aktif akan muncul di sini secara real-time.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),

          // BAGIAN 1: Menunggu Konfirmasi Pembayaran Tunai di Kasir
          if (_pendingQrOrders.isNotEmpty) ...<Widget>[
            const Text(
              'MENUNGGU PEMBAYARAN TUNAI DI KASIR',
              style: TextStyle(
                color: PosPalette.orange,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: _pendingQrOrders.map((order) {
                return SizedBox(
                  width: 356,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      decoration: BoxDecoration(
                        color: PosPalette.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: PosPalette.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            color: PosPalette.orange,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                const Text(
                                  'MENUNGGU BAYAR TUNAI',
                                  style: TextStyle(
                                    color: Color(0xFF0B0C0E),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                Text(
                                  order.formattedTime,
                                  style: const TextStyle(
                                    color: Color(0xFF0B0C0E),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: PosPalette.divider),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  order.displayOrderCode,
                                  style: const TextStyle(
                                    color: PosPalette.textPrimary,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${order.tableLabel} • Pemesan: ${order.customerName}',
                                  style: const TextStyle(
                                    color: PosPalette.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            constraints: const BoxConstraints(minHeight: 84),
                            padding: const EdgeInsets.all(14),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: PosPalette.divider),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: order.items
                                  .map(
                                    (it) => Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Row(
                                        children: <Widget>[
                                          Expanded(
                                            child: Text(
                                              '${it.quantity}x ${it.menuName}',
                                              style: const TextStyle(
                                                color: PosPalette.textPrimary,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          _ItemDivisionTag(item: it),
                                        ],
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: <Widget>[
                                    const Text(
                                      'Total Tagihan',
                                      style: TextStyle(
                                        color: PosPalette.textSecondary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      formatRupiah(order.totalAmount),
                                      style: const TextStyle(
                                        color: PosPalette.textPrimary,
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                SlideToConfirm(
                                  key: ValueKey<String>(
                                    'verify_order_${order.id}',
                                  ),
                                  height: 46,
                                  label: 'Geser Konfirmasi Lunas',
                                  confirmedLabel: 'Lunas & Diproses',
                                  onConfirmed: () => _confirmQrOrder(order),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 26),
          ],

          // BAGIAN 2: Pesanan Lunas (Termasuk QRIS Lunas Otomatis) yang Sedang Diproses di Dapur / Bar
          if (_activeOrders.isNotEmpty) ...<Widget>[
            const Text(
              'PESANAN LUNAS & SEDANG DIPROSES (BELUM MASUK LAPORAN PENJUALAN)',
              style: TextStyle(
                color: PosPalette.green,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Pesanan otomatis berpindah ke Laporan Penjualan Harian setelah selesai dimasak di KDS Dapur atau ditandai selesai disajikan.',
              style: TextStyle(
                color: PosPalette.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: _activeOrders.map((order) {
                final isCooking = order.status.toUpperCase() == 'COOKING';
                final stageText = order.isBarOnly
                    ? 'DISIAPKAN DI BAR'
                    : (isCooking ? 'DIMASAK DI DAPUR' : 'ANTREAN DAPUR');
                return SizedBox(
                  width: 368,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      key: ValueKey<String>('active_order_card_${order.id}'),
                      decoration: BoxDecoration(
                        color: PosPalette.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: order.isQris
                              ? PosPalette.greenBorder
                              : PosPalette.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            color: order.isQris
                                ? PosPalette.greenBg
                                : PosPalette.elevated,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                Text(
                                  order.isQris
                                      ? 'LUNAS QRIS OTOMATIS'
                                      : 'LUNAS TUNAI',
                                  style: TextStyle(
                                    color: order.isQris
                                        ? PosPalette.green
                                        : PosPalette.textPrimary,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: order.isBarOnly
                                        ? PosPalette.orangeSoftBg
                                        : PosPalette.canvas,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: order.isBarOnly
                                          ? PosPalette.orangeBorder
                                          : PosPalette.border,
                                    ),
                                  ),
                                  child: Text(
                                    stageText,
                                    style: TextStyle(
                                      color: order.isBarOnly
                                          ? PosPalette.orange
                                          : PosPalette.textPrimary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: PosPalette.divider),
                              ),
                            ),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        order.displayOrderCode,
                                        style: const TextStyle(
                                          color: PosPalette.textPrimary,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${order.tableLabel} • ${order.customerName} • ${order.formattedTime}',
                                        style: const TextStyle(
                                          color: PosPalette.textSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  formatRupiah(order.totalAmount),
                                  style: const TextStyle(
                                    color: PosPalette.orange,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            constraints: const BoxConstraints(minHeight: 78),
                            padding: const EdgeInsets.all(14),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: PosPalette.divider),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                for (final it in order.items)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 7),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Row(
                                          children: <Widget>[
                                            Expanded(
                                              child: Text(
                                                '${it.quantity}x ${it.menuName}',
                                                style: const TextStyle(
                                                  color: PosPalette.textPrimary,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            _ItemDivisionTag(item: it),
                                          ],
                                        ),
                                        if (it.note.trim().isNotEmpty)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 2),
                                            child: Text(
                                              'Catatan: ${it.note}',
                                              style: const TextStyle(
                                                color: PosPalette.orange,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: <Widget>[
                                OutlinedButton(
                                  onPressed: () => _openOrderDetailDialog(order),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: PosPalette.redText,
                                    side: const BorderSide(
                                      color: PosPalette.redBorder,
                                    ),
                                    backgroundColor: PosPalette.redBg,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  child: const Text(
                                    'Detail / Batal',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    key: ValueKey<String>(
                                      'complete_active_order_${order.id}',
                                    ),
                                    onPressed: () =>
                                        _markActiveOrderCompleted(order),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: PosPalette.elevated,
                                      foregroundColor: PosPalette.green,
                                      elevation: 0,
                                      side: const BorderSide(
                                        color: PosPalette.greenBorder,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 10,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.done_all_rounded,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'Selesai & Masuk Laporan',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // LAYAR 3: KITCHEN SYNCH — Admin Manajemen Menu & Stasiun
  // ===========================================================================
  Widget _buildMenuStationAdminScreen() {
    final q = _adminSearchQuery.trim().toLowerCase();
    final filtered = _menus.where((m) {
      if (_adminStationFilter != 'Semua Stasiun') {
        final codePrefix = _adminStationFilter.split(' ').first;
        if (!m.stationFullName.startsWith(codePrefix)) return false;
      }
      if (q.isNotEmpty && !m.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'Manajemen Menu & Routing Stasiun KDS',
                  style: TextStyle(
                    color: PosPalette.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              SizedBox(
                height: 38,
                child: ElevatedButton(
                  onPressed: () => _openAddOrEditMenuDialog(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PosPalette.orange,
                    foregroundColor: const Color(0xFF0B0C0E),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: const Text('+ Tambah Menu Baru'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Station Chips + Search Input
          Row(
            children: <Widget>[
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _adminStationFilters.map((st) {
                      final selected = st == _adminStationFilter;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Material(
                          color: selected
                              ? PosPalette.orange
                              : PosPalette.surface,
                          borderRadius: BorderRadius.circular(20),
                          child: InkWell(
                            onTap: () =>
                                setState(() => _adminStationFilter = st),
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: selected
                                      ? PosPalette.orange
                                      : PosPalette.border,
                                ),
                              ),
                              child: Text(
                                st,
                                style: TextStyle(
                                  color: selected
                                      ? const Color(0xFF0B0C0E)
                                      : PosPalette.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 260,
                height: 36,
                child: TextField(
                  controller: _adminSearchCtrl,
                  onChanged: (v) => setState(() => _adminSearchQuery = v),
                  style: const TextStyle(
                    color: PosPalette.textPrimary,
                    fontSize: 12.5,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Cari nama menu...',
                    hintStyle: const TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 12.5,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      size: 16,
                      color: PosPalette.textSecondary,
                    ),
                    filled: true,
                    fillColor: PosPalette.surface,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: PosPalette.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: PosPalette.border),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Full-Width Data Table Card
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              decoration: BoxDecoration(
                color: PosPalette.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: PosPalette.border),
              ),
              child: Column(
                children: <Widget>[
                  // Table Header
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    color: PosPalette.elevated,
                    child: const Row(
                      children: <Widget>[
                        Expanded(
                          flex: 3,
                          child: _TableHead('NAMA MENU'),
                        ),
                        Expanded(
                          flex: 2,
                          child: _TableHead('KATEGORI'),
                        ),
                        Expanded(
                          flex: 2,
                          child: _TableHead('STASIUN KDS TUJUAN'),
                        ),
                        Expanded(
                          flex: 2,
                          child: _TableHead('ESTIMASI WAKTU MASAK'),
                        ),
                        Expanded(
                          flex: 2,
                          child: _TableHead('HARGA'),
                        ),
                        Expanded(
                          flex: 2,
                          child: _TableHead('STATUS STOK'),
                        ),
                        SizedBox(
                          width: 140,
                          child: _TableHead('AKSI', alignRight: true),
                        ),
                      ],
                    ),
                  ),

                  // Table Rows
                  for (var i = 0; i < filtered.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: i == 0
                                ? PosPalette.border
                                : PosPalette.divider,
                          ),
                        ),
                      ),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            flex: 3,
                            child: Text(
                              filtered[i].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              filtered[i].category,
                              style: const TextStyle(
                                color: PosPalette.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: PosPalette.elevated,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: PosPalette.border),
                                ),
                                child: Text(
                                  filtered[i].stationFullName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: PosPalette.textPrimary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              '${filtered[i].prepMinutes} mnt',
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              formatRupiah(filtered[i].price),
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: filtered[i].isAvailable
                                      ? PosPalette.greenBg
                                      : PosPalette.redSolid,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: filtered[i].isAvailable
                                        ? PosPalette.greenBorder
                                        : PosPalette.redSolid,
                                  ),
                                ),
                                child: Text(
                                  filtered[i].isAvailable
                                      ? 'Tersedia'
                                      : 'Habis',
                                  style: TextStyle(
                                    color: filtered[i].isAvailable
                                        ? PosPalette.green
                                        : Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 140,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: <Widget>[
                                Transform.scale(
                                  scale: 0.78,
                                  child: Switch(
                                    value: filtered[i].isAvailable,
                                    onChanged: (v) =>
                                        _toggleMenuStock(filtered[i], v),
                                    thumbColor: WidgetStateProperty.all(
                                      const Color(0xFF0B0C0E),
                                    ),
                                    trackColor:
                                        WidgetStateProperty.resolveWith((st) {
                                      return st.contains(WidgetState.selected)
                                          ? PosPalette.orange
                                          : const Color(0xFF374151);
                                    }),
                                    trackOutlineColor: WidgetStateProperty.all(
                                      Colors.transparent,
                                    ),
                                  ),
                                ),
                                _RowIconAction(
                                  icon: Icons.edit_outlined,
                                  tooltip: 'Edit Menu',
                                  onTap: () => _openAddOrEditMenuDialog(
                                    editing: filtered[i],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _RowIconAction(
                                  icon: Icons.delete_outline_rounded,
                                  tooltip: 'Hapus Menu',
                                  onTap: () async {
                                    final target = filtered[i];
                                    final ok = await _api.deleteMenu(
                                      tenantId: _tenantId,
                                      storeCode: _storeCode,
                                      menuId: target.id,
                                    );
                                    if (!mounted) return;
                                    if (ok) {
                                      setState(() {
                                        _menus = _menus
                                            .where((m) => m.id != target.id)
                                            .toList();
                                        _cart.remove(target.id);
                                      });
                                      _showFeedback(
                                        'Menu "${target.name}" berhasil dihapus.',
                                      );
                                    } else {
                                      _showFeedback(
                                        'Gagal menghapus menu dari server.',
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (filtered.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 36),
                      child: Center(
                        child: Text(
                          'Belum Ada Data Menu',
                          style: TextStyle(
                            color: PosPalette.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _buildFullTableQrUrl(String routeUrl) {
    final base = _qrClientBaseUrl.trim().endsWith('/')
        ? _qrClientBaseUrl.trim().substring(0, _qrClientBaseUrl.trim().length - 1)
        : _qrClientBaseUrl.trim();
    return '$base$routeUrl';
  }

  Future<void> _editQrClientHost() async {
    final hostCtrl = TextEditingController(text: _qrClientBaseUrl);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: const Text(
          'Alamat Web QR Client',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Gunakan alamat domain atau IP Wi-Fi lokal agar pelanggan dapat langsung memindai QR meja dari kamera HP.',
                style: TextStyle(
                  color: PosPalette.textSecondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: hostCtrl,
                decoration: const InputDecoration(
                  labelText: 'Base URL Web QR Client',
                  hintText: 'https://kitchen-synch-qr-hazel.vercel.app',
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              final next = hostCtrl.text.trim();
              if (next.isNotEmpty) Navigator.of(ctx).pop(next);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
            ),
            child: const Text(
              'Simpan Alamat',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    hostCtrl.dispose();
    if (saved != null && mounted) {
      setState(() => _qrClientBaseUrl = saved);
      _showFeedback('Alamat QR Code meja diperbarui ke $saved');
    }
  }

  Future<void> _showTableQrPreviewDialog(
    PosTableQr tb,
    String fullScanUrl,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: PosPalette.border),
        ),
        content: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                _outletName,
                style: const TextStyle(
                  color: PosPalette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: PosPalette.orangeSoftBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: PosPalette.orangeBorder),
                ),
                child: Text(
                  '${tb.tableLabel} • Kapasitas ${tb.capacity} Orang',
                  style: const TextStyle(
                    color: PosPalette.orange,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              PosQrBox(payload: fullScanUrl, size: 236),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: PosPalette.canvas,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: PosPalette.border),
                ),
                child: SelectableText(
                  fullScanUrl,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: PosPalette.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Arahkan kamera HP ke QR Code di atas untuk langsung membuka katalog pemesanan meja ini.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: PosPalette.textSecondary,
                  fontSize: 11.5,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: fullScanUrl));
              if (!mounted) return;
              _showFeedback('Tautan QR ${tb.tableLabel} disalin ke clipboard.');
            },
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text('Salin Link'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.orange,
              foregroundColor: const Color(0xFF0B0C0E),
            ),
            child: const Text(
              'Tutup',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // LAYAR 4: KITCHEN SYNCH — Manajemen Meja & Generator QR
  // ===========================================================================
  Widget _buildTableQrGeneratorScreen() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Manajemen Meja & QR Code Dine-In',
                      style: TextStyle(
                        color: PosPalette.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'QR Code standar ISO dapat langsung dipindai kamera HP pelanggan. Klik QR untuk memperbesar.',
                      style: TextStyle(
                        color: PosPalette.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: _editQrClientHost,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: PosPalette.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: PosPalette.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(
                        Icons.link_rounded,
                        size: 14,
                        color: PosPalette.orange,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _qrClientBaseUrl,
                        style: const TextStyle(
                          color: PosPalette.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.edit_rounded,
                        size: 12,
                        color: PosPalette.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: PosPalette.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: PosPalette.border),
                ),
                child: Text(
                  'Store Code: $_storeCode',
                  style: const TextStyle(
                    color: PosPalette.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 38,
                child: ElevatedButton(
                  onPressed: _addTable,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PosPalette.orange,
                    foregroundColor: const Color(0xFF0B0C0E),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: const Text('+ Tambah Meja'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(color: PosPalette.divider, height: 1),
          const SizedBox(height: 20),

          _tables.isEmpty
              ? Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  decoration: BoxDecoration(
                    color: PosPalette.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: PosPalette.border),
                  ),
                  child: const Column(
                    children: <Widget>[
                      Icon(
                        Icons.table_restaurant_rounded,
                        size: 36,
                        color: PosPalette.textSecondary,
                      ),
                      SizedBox(height: 10),
                      Text(
                        'Belum Ada Data Meja',
                        style: TextStyle(
                          color: PosPalette.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                )
              : GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _tables.length,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 290,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    mainAxisExtent: 296,
                  ),
                  itemBuilder: (context, idx) {
                    final tb = _tables[idx];
                    final isOccupied = _isTableOccupiedLive(tb);
                    final routeUrl = tb.qrOrderUrl(_storeCode);
                    final fullScanUrl = _buildFullTableQrUrl(routeUrl);
                    return Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: PosPalette.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: PosPalette.border),
                      ),
                      child: Column(
                        children: <Widget>[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Text(
                                tb.tableLabel,
                                style: const TextStyle(
                                  color: PosPalette.textPrimary,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: isOccupied
                                      ? PosPalette.orangeSoftBg
                                      : PosPalette.greenBg,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isOccupied
                                        ? PosPalette.orangeBorder
                                        : PosPalette.greenBorder,
                                  ),
                                ),
                                child: Text(
                                  isOccupied ? 'Terisi' : 'Tersedia',
                                  style: TextStyle(
                                    color: isOccupied
                                        ? PosPalette.orange
                                        : PosPalette.green,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          GestureDetector(
                            onTap: () =>
                                _showTableQrPreviewDialog(tb, fullScanUrl),
                            child: PosQrBox(
                              payload: fullScanUrl,
                              size: 136,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            routeUrl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: PosPalette.textSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const Spacer(),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: SizedBox(
                                  height: 34,
                                  child: OutlinedButton(
                                    onPressed: () async {
                                      await Clipboard.setData(
                                        ClipboardData(text: fullScanUrl),
                                      );
                                      if (!mounted) return;
                                      _showFeedback(
                                        'Tautan QR ${tb.tableLabel} disalin: $fullScanUrl',
                                      );
                                    },
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: PosPalette.elevated,
                                      foregroundColor: PosPalette.textPrimary,
                                      side: const BorderSide(
                                        color: PosPalette.border,
                                      ),
                                      padding: EdgeInsets.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    child: const Text(
                                      'Salin Link',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: SizedBox(
                                  height: 34,
                                  child: OutlinedButton(
                                    onPressed: () => _showTableQrPreviewDialog(
                                      tb,
                                      fullScanUrl,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: PosPalette.elevated,
                                      foregroundColor: PosPalette.textPrimary,
                                      side: const BorderSide(
                                        color: PosPalette.border,
                                      ),
                                      padding: EdgeInsets.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    child: const Text(
                                      'Perbesar QR',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }

  static const List<String> _idDays = <String>[
    'Sen',
    'Sel',
    'Rab',
    'Kam',
    'Jum',
    'Sab',
    'Min',
  ];

  static const List<String> _idMonths = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  bool _isSameCalendarDay(DateTime a, DateTime b) {
    final la = a.toLocal();
    final lb = b.toLocal();
    return la.year == lb.year && la.month == lb.month && la.day == lb.day;
  }

  bool _isToday(DateTime d) => _isSameCalendarDay(d, DateTime.now());

  String _formatReportDate(DateTime d) {
    final local = d.toLocal();
    final now = DateTime.now();
    final yesterday = now.subtract(const Duration(days: 1));
    final datePart =
        '${local.day} ${_idMonths[local.month - 1]} ${local.year}';
    if (_isSameCalendarDay(local, now)) {
      return 'Hari Ini • $datePart';
    }
    if (_isSameCalendarDay(local, yesterday)) {
      return 'Kemarin • $datePart';
    }
    final dayName = _idDays[local.weekday - 1];
    return '$dayName, $datePart';
  }

  void _shiftReportDate(int deltaDays) {
    final next = _selectedReportDate.add(Duration(days: deltaDays));
    final today = DateTime.now();
    final nextStart = DateTime(next.year, next.month, next.day);
    final todayStart = DateTime(today.year, today.month, today.day);
    if (nextStart.isAfter(todayStart)) return;
    setState(() => _selectedReportDate = nextStart);
  }

  Future<void> _pickReportDate() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedReportDate,
      firstDate: DateTime(2024, 1, 1),
      lastDate: today,
      builder: (ctx, child) => Theme(
        data: PosPalette.buildDarkTheme().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: PosPalette.orange,
            onPrimary: Color(0xFF0B0C0E),
            surface: PosPalette.surface,
            onSurface: PosPalette.textPrimary,
          ),
        ),
        child: child ?? const SizedBox.shrink(),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedReportDate = picked);
    }
  }

  Future<void> _cancelOrder(PosOrder order) async {
    final updated = await _api.updateOrderStatus(
      tenantId: _tenantId,
      storeCode: _storeCode,
      orderId: order.id,
      status: 'CANCELLED',
    );
    if (!mounted) return;
    if (_api.enableNetwork && updated == null) {
      _showFeedback(
        'Gagal membatalkan transaksi ${order.displayOrderCode}. Periksa koneksi server.',
      );
      return;
    }

    final cancelled = updated != null
        ? (updated.items.isEmpty && order.items.isNotEmpty
            ? updated.copyWith(items: order.items)
            : updated)
        : order.copyWith(status: 'CANCELLED', paymentStatus: 'CANCELLED');

    _upsertOrderIntoBuckets(cancelled);
    _showFeedback(
      'Transaksi ${order.displayOrderCode} berhasil dibatalkan & dikecualikan dari omzet.',
    );
  }

  Future<void> _openOrderDetailDialog(PosOrder order) async {
    final shouldCancel = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Detail Transaksi ${order.displayOrderCode}',
                    style: const TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${_formatReportDate(order.createdAt)} • ${order.formattedTime} WIB',
                    style: const TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            _OrderStatusBadge(order: order),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: PosPalette.canvas,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: PosPalette.border),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'Pelanggan & Meja',
                              style: TextStyle(
                                color: PosPalette.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${order.customerName.isEmpty ? "Pelanggan Kasir" : order.customerName} • ${order.tableLabel}',
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _PaymentMethodBadge(method: order.paymentMethod),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'DAFTAR PESANAN',
                  style: TextStyle(
                    color: PosPalette.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 8),
                if (order.items.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: PosPalette.canvas,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: PosPalette.border),
                    ),
                    child: const Text(
                      'Rincian item pesanan tidak tersedia.',
                      style: TextStyle(
                        color: PosPalette.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: PosPalette.canvas,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: PosPalette.border),
                    ),
                    child: Column(
                      children: <Widget>[
                        for (var i = 0; i < order.items.length; i++)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              border: i == 0
                                  ? null
                                  : const Border(
                                      top: BorderSide(color: PosPalette.divider),
                                    ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        '${order.items[i].quantity}x ${order.items[i].menuName}',
                                        style: const TextStyle(
                                          color: PosPalette.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (order.items[i].note
                                          .trim()
                                          .isNotEmpty) ...<Widget>[
                                        const SizedBox(height: 3),
                                        Text(
                                          'Catatan: ${order.items[i].note}',
                                          style: const TextStyle(
                                            color: PosPalette.orange,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(
                                  formatRupiah(order.items[i].lineTotal),
                                  style: const TextStyle(
                                    color: PosPalette.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: PosPalette.elevated,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: PosPalette.border),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      const Text(
                        'Total Pembayaran',
                        style: TextStyle(
                          color: PosPalette.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        formatRupiah(order.totalAmount),
                        style: TextStyle(
                          color: order.isCancelled
                              ? PosPalette.redText
                              : PosPalette.orange,
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          decoration: order.isCancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
                if (order.isCancelled) ...<Widget>[
                  const SizedBox(height: 10),
                  const Text(
                    'Transaksi ini telah dibatalkan dan tidak dihitung dalam total omzet harian.',
                    style: TextStyle(
                      color: PosPalette.redText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: <Widget>[
          if (!order.isCancelled)
            OutlinedButton.icon(
              key: const ValueKey<String>('pos_cancel_order_btn'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: OutlinedButton.styleFrom(
                foregroundColor: PosPalette.redText,
                side: const BorderSide(color: PosPalette.redBorder),
                backgroundColor: PosPalette.redBg,
              ),
              icon: const Icon(Icons.cancel_outlined, size: 16),
              label: const Text(
                'Batalkan Transaksi',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.elevated,
              foregroundColor: PosPalette.textPrimary,
            ),
            child: const Text(
              'Tutup',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    if (shouldCancel != true || !mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PosPalette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: PosPalette.border),
        ),
        title: Text(
          'Konfirmasi Pembatalan ${order.displayOrderCode}',
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Yakin ingin membatalkan transaksi ini? Nominal transaksi akan dikurangi dari total omzet harian dan tiket aktif di layar dapur (KDS) akan otomatis dihapus.',
          style: TextStyle(
            color: PosPalette.textSecondary,
            fontSize: 13,
            height: 1.45,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Kembali'),
          ),
          ElevatedButton(
            key: const ValueKey<String>('pos_confirm_cancel_order_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: PosPalette.redSolid,
              foregroundColor: Colors.white,
            ),
            child: const Text(
              'Ya, Batalkan Transaksi',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _cancelOrder(order);
    }
  }

  Future<void> _exportDailyReportCsv(List<PosOrder> dayOrders) async {
    final buffer = StringBuffer(
      'Waktu,No Order,Pelanggan,Meja,Metode,Status,Total,Rincian Menu\n',
    );
    for (final o in dayOrders) {
      final itemsSummary = o.items
          .map((e) => '${e.quantity}x ${e.menuName}')
          .join(' | ')
          .replaceAll(',', ';');
      buffer.writeln(
        '${o.formattedTime},${o.displayOrderCode},"${o.customerName}","${o.tableLabel}",${o.isQris ? "QRIS" : "TUNAI"},${o.status},${o.totalAmount},"$itemsSummary"',
      );
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    if (!mounted) return;
    _showFeedback(
      'Data CSV laporan (${_formatReportDate(_selectedReportDate)}) disalin ke clipboard.',
    );
  }

  // ===========================================================================
  // LAYAR 5: KITCHEN SYNCH — Laporan Penjualan Harian
  // ===========================================================================
  Widget _buildDailyReportScreen() {
    final dayOrders = _completedOrders
        .where((o) => _isSameCalendarDay(o.createdAt, _selectedReportDate))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final activeOrders = dayOrders.where((o) => !o.isCancelled).toList();
    final cancelledCount = dayOrders.length - activeOrders.length;
    final totalOmzet = activeOrders.fold<int>(
      0,
      (sum, o) => sum + o.totalAmount,
    );
    final totalOrders = activeOrders.length;

    final qrisOrders = activeOrders.where((o) => o.isQris).toList();
    final tunaiOrders = activeOrders.where((o) => !o.isQris).toList();
    final totalQrisAmount =
        qrisOrders.fold<int>(0, (sum, o) => sum + o.totalAmount);
    final totalTunaiAmount =
        tunaiOrders.fold<int>(0, (sum, o) => sum + o.totalAmount);
    final isViewingToday = _isToday(_selectedReportDate);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Laporan Penjualan Harian',
                      style: TextStyle(
                        color: PosPalette.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: <Widget>[
                        const Flexible(
                          child: Text(
                            'Menampilkan transaksi selesai (COMPLETED) & dibatalkan. Klik baris untuk detail.',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: PosPalette.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        if (_activeOrders.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () => setState(
                              () => _activeTab = PosNavTab.qrVerification,
                            ),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: PosPalette.orangeSoftBg,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: PosPalette.orangeBorder,
                                ),
                              ),
                              child: Text(
                                '${_activeOrders.length} masih diproses →',
                                style: const TextStyle(
                                  color: PosPalette.orange,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              // Navigasi Hari: Back / Tanggal / Next
              Container(
                height: 38,
                decoration: BoxDecoration(
                  color: PosPalette.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: PosPalette.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      key: const ValueKey<String>('report_prev_day_btn'),
                      tooltip: 'Hari Sebelumnya (Back)',
                      onPressed: () => _shiftReportDate(-1),
                      icon: const Icon(
                        Icons.chevron_left_rounded,
                        size: 20,
                        color: PosPalette.textPrimary,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      constraints: const BoxConstraints(minWidth: 36),
                    ),
                    Container(width: 1, height: 22, color: PosPalette.divider),
                    InkWell(
                      onTap: _pickReportDate,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(
                              Icons.calendar_today_rounded,
                              size: 13.5,
                              color: PosPalette.orange,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              _formatReportDate(_selectedReportDate),
                              key: const ValueKey<String>('report_date_label'),
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(width: 1, height: 22, color: PosPalette.divider),
                    IconButton(
                      key: const ValueKey<String>('report_next_day_btn'),
                      tooltip: 'Hari Berikutnya (Next)',
                      onPressed:
                          isViewingToday ? null : () => _shiftReportDate(1),
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: isViewingToday
                            ? PosPalette.textSecondary.withValues(alpha: 0.35)
                            : PosPalette.textPrimary,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      constraints: const BoxConstraints(minWidth: 36),
                    ),
                  ],
                ),
              ),
              if (!isViewingToday) ...<Widget>[
                const SizedBox(width: 8),
                SizedBox(
                  height: 38,
                  child: OutlinedButton(
                    onPressed: () =>
                        setState(() => _selectedReportDate = DateTime.now()),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: PosPalette.orangeSoftBg,
                      foregroundColor: PosPalette.orange,
                      side: const BorderSide(color: PosPalette.orangeBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: const Text(
                      'Hari Ini',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 10),
              SizedBox(
                height: 38,
                child: OutlinedButton.icon(
                  onPressed: () => _exportDailyReportCsv(dayOrders),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: PosPalette.surface,
                    foregroundColor: PosPalette.textPrimary,
                    side: const BorderSide(color: PosPalette.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 15),
                  label: const Text(
                    'Ekspor CSV',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // 4 KPI Metric Cards (Total Omzet, Total Transaksi, Total Uang QRIS, Total Uang Tunai)
          Row(
            children: <Widget>[
              Expanded(
                child: _KpiCard(
                  label: 'Total Omzet Harian',
                  value: formatRupiah(totalOmzet),
                  valueColor: PosPalette.textPrimary,
                  subtitle: cancelledCount > 0
                      ? '$totalOrders transaksi aktif • $cancelledCount dibatalkan'
                      : '$totalOrders transaksi aktif',
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _KpiCard(
                  label: 'Total Transaksi',
                  value: '$totalOrders Pesanan',
                  valueColor: PosPalette.textPrimary,
                  subtitle:
                      '${qrisOrders.length} QRIS • ${tunaiOrders.length} Tunai',
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _KpiCard(
                  label: 'Total Pembayaran QRIS',
                  value: formatRupiah(totalQrisAmount),
                  valueColor: PosPalette.orange,
                  subtitle: '${qrisOrders.length} transaksi melalui QRIS',
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _KpiCard(
                  label: 'Total Pembayaran Tunai',
                  value: formatRupiah(totalTunaiAmount),
                  valueColor: PosPalette.green,
                  subtitle: '${tunaiOrders.length} transaksi melalui Tunai',
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Transactions Table Card
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              decoration: BoxDecoration(
                color: PosPalette.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: PosPalette.border),
              ),
              child: Column(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 14,
                    ),
                    color: PosPalette.elevated,
                    child: const Row(
                      children: <Widget>[
                        SizedBox(width: 68, child: _TableHead('WAKTU')),
                        Expanded(flex: 2, child: _TableHead('NO. ORDER')),
                        Expanded(flex: 2, child: _TableHead('TIPE & MEJA')),
                        Expanded(flex: 3, child: _TableHead('PESANAN')),
                        Expanded(flex: 2, child: _TableHead('METODE')),
                        Expanded(flex: 2, child: _TableHead('STATUS')),
                        Expanded(
                          flex: 2,
                          child: _TableHead('NOMINAL', alignRight: true),
                        ),
                        SizedBox(
                          width: 78,
                          child: _TableHead('AKSI', alignRight: true),
                        ),
                      ],
                    ),
                  ),
                  if (dayOrders.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text(
                          'Belum Ada Transaksi pada ${_formatReportDate(_selectedReportDate)}',
                          style: const TextStyle(
                            color: PosPalette.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  for (var i = 0; i < dayOrders.length; i++)
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: ValueKey<String>(
                          'report_order_row_${dayOrders[i].id}',
                        ),
                        onTap: () => _openOrderDetailDialog(dayOrders[i]),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 13,
                          ),
                          decoration: BoxDecoration(
                            border: Border(
                              top: BorderSide(
                                color: i == 0
                                    ? PosPalette.border
                                    : PosPalette.divider,
                              ),
                            ),
                          ),
                          child: Row(
                            children: <Widget>[
                              SizedBox(
                                width: 68,
                                child: Text(
                                  dayOrders[i].formattedTime,
                                  style: const TextStyle(
                                    color: PosPalette.textSecondary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  dayOrders[i].displayOrderCode,
                                  style: TextStyle(
                                    color: dayOrders[i].isCancelled
                                        ? PosPalette.textSecondary
                                        : PosPalette.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    decoration: dayOrders[i].isCancelled
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  dayOrders[i].tableLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: PosPalette.textPrimary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 3,
                                child: Text(
                                  dayOrders[i].items.isEmpty
                                      ? '-'
                                      : dayOrders[i]
                                          .items
                                          .map(
                                            (it) =>
                                                '${it.quantity}x ${it.menuName}',
                                          )
                                          .join(', '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: PosPalette.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _PaymentMethodBadge(
                                    method: dayOrders[i].paymentMethod,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _OrderStatusBadge(order: dayOrders[i]),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  formatRupiah(dayOrders[i].totalAmount),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: dayOrders[i].isCancelled
                                        ? PosPalette.textSecondary
                                        : PosPalette.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    decoration: dayOrders[i].isCancelled
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 78,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: OutlinedButton(
                                    onPressed: () =>
                                        _openOrderDetailDialog(dayOrders[i]),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: PosPalette.elevated,
                                      foregroundColor: PosPalette.textPrimary,
                                      side: const BorderSide(
                                        color: PosPalette.border,
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      minimumSize: const Size(0, 28),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                    ),
                                    child: const Text(
                                      'Detail',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// REUSABLE SUB-WIDGETS
// =============================================================================

class _PosMenuGridCard extends StatelessWidget {
  const _PosMenuGridCard({
    required this.menu,
    required this.onAdd,
  });

  final PosMenu menu;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final avail = menu.isAvailable;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: PosPalette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PosPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  menu.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: avail
                        ? PosPalette.textPrimary
                        : PosPalette.textSecondary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!avail) ...<Widget>[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: PosPalette.redSolid,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: const Text(
                    'HABIS',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  menu.category,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PosPalette.textSecondary,
                    fontSize: 11.5,
                  ),
                ),
              ),
              const Text(
                ' • ',
                style: TextStyle(color: PosPalette.textSecondary, fontSize: 11),
              ),
              Flexible(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: PosPalette.elevated,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: PosPalette.border),
                  ),
                  child: Text(
                    menu.stationCode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          const Divider(color: PosPalette.divider, height: 1),
          const SizedBox(height: 9),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  formatRupiah(menu.price),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: avail
                        ? PosPalette.textPrimary
                        : PosPalette.textSecondary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (avail)
                SizedBox(
                  height: 31,
                  child: ElevatedButton(
                    onPressed: onAdd,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PosPalette.orange,
                      foregroundColor: const Color(0xFF0B0C0E),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text(
                      '+ Tambah',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                )
              else
                Container(
                  height: 31,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: PosPalette.elevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: PosPalette.border),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'Stok Habis',
                    style: TextStyle(
                      color: PosPalette.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SegmentChip extends StatelessWidget {
  const _SegmentChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? PosPalette.orange : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF0B0C0E) : PosPalette.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _PaymentMethodToggle extends StatelessWidget {
  const _PaymentMethodToggle({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? PosPalette.orangeSoftBg : PosPalette.surface,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          height: 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? PosPalette.orange : PosPalette.border,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? PosPalette.orange : PosPalette.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _TableHead extends StatelessWidget {
  const _TableHead(this.text, {this.alignRight = false});

  final String text;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: alignRight ? TextAlign.right : TextAlign.left,
      style: const TextStyle(
        color: PosPalette.textSecondary,
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
      ),
    );
  }
}

class _RowIconAction extends StatelessWidget {
  const _RowIconAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: PosPalette.elevated,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(7),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: PosPalette.border),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 15, color: PosPalette.textSecondary),
          ),
        ),
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.valueColor,
    this.subtitle,
  });

  final String label;
  final String value;
  final Color valueColor;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PosPalette.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PosPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: PosPalette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: valueColor,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 5),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: PosPalette.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderStatusBadge extends StatelessWidget {
  const _OrderStatusBadge({required this.order});

  final PosOrder order;

  @override
  Widget build(BuildContext context) {
    final upper = order.status.toUpperCase();
    late final Color bg;
    late final Color border;
    late final Color text;
    late final String label;

    if (order.isCancelled) {
      bg = PosPalette.redBg;
      border = PosPalette.redBorder;
      text = PosPalette.redText;
      label = 'DIBATALKAN';
    } else if (upper == 'COMPLETED') {
      bg = PosPalette.greenBg;
      border = PosPalette.greenBorder;
      text = PosPalette.green;
      label = 'SELESAI';
    } else if (upper == 'COOKING') {
      bg = PosPalette.orangeSoftBg;
      border = PosPalette.orangeBorder;
      text = PosPalette.orange;
      label = 'DIMASAK';
    } else {
      bg = PosPalette.elevated;
      border = PosPalette.border;
      text = PosPalette.textSecondary;
      label = 'ANTRIAN';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: text,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _ItemDivisionTag extends StatelessWidget {
  const _ItemDivisionTag({required this.item});

  final PosOrderItem item;

  @override
  Widget build(BuildContext context) {
    final isBar = item.isDrinkOrBar;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: isBar ? PosPalette.orangeSoftBg : PosPalette.elevated,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isBar ? PosPalette.orangeBorder : PosPalette.border,
        ),
      ),
      child: Text(
        isBar ? 'BAR • INFO BARISTA' : 'DAPUR KDS',
        style: TextStyle(
          color: isBar ? PosPalette.orange : PosPalette.textSecondary,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _PaymentMethodBadge extends StatelessWidget {
  const _PaymentMethodBadge({required this.method});

  final String method;

  @override
  Widget build(BuildContext context) {
    final isQris = method.toUpperCase() == 'QRIS';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: isQris ? PosPalette.orangeSoftBg : PosPalette.elevated,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isQris ? PosPalette.orangeBorder : PosPalette.border,
        ),
      ),
      child: Text(
        isQris ? 'QRIS' : 'TUNAI',
        style: TextStyle(
          color: isQris ? PosPalette.orange : PosPalette.textSecondary,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
