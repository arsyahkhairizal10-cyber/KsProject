import 'dart:async';

import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../services/pos_api_service.dart';
import '../theme/pos_theme.dart';
import '../widgets/pos_icon_rail.dart';
import '../widgets/pos_qr_box.dart';

/// Aplikasi lengkap **KITCHEN SYNCH — POS & Admin** (5 Layar sesuai desain Figma).
///
/// Tata letak `Row` (`flex-direction: row`), latar `#0B0C0E`, Icon Rail kiri `72px`,
/// terhubung ke `backend/` REST API & Socket.IO real-time.
class PosShellScreen extends StatefulWidget {
  const PosShellScreen({
    super.key,
    this.apiService,
    this.tenantId = '11111111-1111-4111-8111-111111118616',
    this.storeCode = 'KS-8616',
    this.outletName = 'Tellcome',
  });

  final PosApiService? apiService;
  final String tenantId;
  final String storeCode;
  final String outletName;

  @override
  State<PosShellScreen> createState() => _PosShellScreenState();
}

class _PosShellScreenState extends State<PosShellScreen> {
  late final PosApiService _api;
  late final bool _ownsApi;

  StreamSubscription<PosOrder>? _orderCreatedSub;
  StreamSubscription<PosOrder>? _orderUpdatedSub;
  StreamSubscription<Map<String, dynamic>>? _stockSub;

  PosNavTab _activeTab = PosNavTab.cashier;

  // === State Layar 1: POS & Admin ===
  final TextEditingController _posSearchCtrl = TextEditingController();
  String _posSearchQuery = '';
  String _posCategory = 'Semua';
  bool _isDineIn = true;
  String _selectedTableOption = 'Meja 04 • Kapasitas 4 Orang';
  String _paymentMethod = 'TUNAI'; // TUNAI | QRIS
  bool _isSubmittingPos = false;

  // === State Layar 3: Admin Manajemen Menu & Stasiun ===
  final TextEditingController _adminSearchCtrl = TextEditingController();
  String _adminSearchQuery = '';
  String _adminStationFilter = 'Semua Stasiun';

  // === State Layar 5: Laporan Penjualan ===
  String _selectedDateRange = 'Hari Ini • 8 Des 2026';

  late List<PosMenu> _menus;
  late Map<String, PosCartItem> _cart;
  late List<PosOrder> _pendingQrOrders;
  late List<PosTableQr> _tables;
  late List<PosOrder> _completedOrders;

  int _orderCounter = 2039;

  static const List<String> _posCategories = <String>[
    'Semua',
    'Makanan Utama',
    'Minuman',
    'Camilan',
  ];

  static const List<String> _adminStationFilters = <String>[
    'Semua Stasiun',
    'ST-01 Wok',
    'ST-02 Panggangan',
    'ST-03 Minuman',
  ];

  static const List<String> _tableDropdownOptions = <String>[
    'Meja 01 • Kapasitas 4 Orang',
    'Meja 02 • Kapasitas 4 Orang',
    'Meja 03 • Kapasitas 4 Orang',
    'Meja 04 • Kapasitas 4 Orang',
    'Meja 05 • Kapasitas 6 Orang',
    'Meja 06 • Kapasitas 4 Orang',
  ];

  @override
  void initState() {
    super.initState();
    _ownsApi = widget.apiService == null;
    _api = widget.apiService ?? PosApiService();

    _menus = _initialMenus();
    _cart = <String, PosCartItem>{
      _menus[0].id: PosCartItem(
        menu: _menus[0],
        quantity: 2,
        note: 'Pedas sedang',
      ),
      _menus[3].id: PosCartItem(
        menu: _menus[3],
        quantity: 1,
        note: 'Less sugar',
      ),
    };
    _pendingQrOrders = _initialPendingQrOrders();
    _tables = _initialTables();
    _completedOrders = _initialCompletedOrders();

    _orderCreatedSub = _api.onOrderCreated.listen((PosOrder order) {
      if (!mounted) return;
      setState(() {
        if (order.isPendingVerification) {
          _pendingQrOrders = <PosOrder>[
            order,
            ..._pendingQrOrders.where((o) => o.id != order.id),
          ];
        } else {
          _completedOrders = <PosOrder>[
            order,
            ..._completedOrders.where((o) => o.id != order.id),
          ];
        }
      });
    });

    _orderUpdatedSub = _api.onOrderStatusUpdated.listen((PosOrder order) {
      if (!mounted) return;
      setState(() {
        if (!order.isPendingVerification) {
          _pendingQrOrders =
              _pendingQrOrders.where((o) => o.id != order.id).toList();
          _completedOrders = <PosOrder>[
            order,
            ..._completedOrders.where((o) => o.id != order.id),
          ];
        }
      });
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

    _syncFromBackendIfEnabled();
  }

  Future<void> _syncFromBackendIfEnabled() async {
    if (!_api.enableNetwork) return;
    _api.connectRealtime(
      tenantId: widget.tenantId,
      storeCode: widget.storeCode,
    );
    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      _api.fetchMenus(widget.tenantId, widget.storeCode),
      _api.fetchOrders(widget.tenantId, widget.storeCode),
    ]);
    if (!mounted) return;
    final remoteMenus = results[0] as List<PosMenu>;
    final remoteOrders = results[1] as List<PosOrder>;
    setState(() {
      if (remoteMenus.isNotEmpty) {
        _menus = remoteMenus;
      }
      if (remoteOrders.isNotEmpty) {
        _pendingQrOrders =
            remoteOrders.where((o) => o.isPendingVerification).toList();
        _completedOrders =
            remoteOrders.where((o) => !o.isPendingVerification).toList();
      }
    });
  }

  @override
  void dispose() {
    _orderCreatedSub?.cancel();
    _orderUpdatedSub?.cancel();
    _stockSub?.cancel();
    _posSearchCtrl.dispose();
    _adminSearchCtrl.dispose();
    if (_ownsApi) {
      _api.dispose();
    }
    super.dispose();
  }

  List<PosMenu> _initialMenus() => const <PosMenu>[
        PosMenu(
          id: '51111111-1111-4111-8111-111111110001',
          name: 'Nasi Goreng Spesial',
          category: 'Makanan Utama',
          price: 28000,
          prepMinutes: 8,
          stationCode: 'ST-01 Wok',
          stationFullName: 'ST-01 Wok & Tumis',
          isAvailable: true,
        ),
        PosMenu(
          id: '51111111-1111-4111-8111-111111110002',
          name: 'Iga Bakar Madu',
          category: 'Makanan Utama',
          price: 45000,
          prepMinutes: 14,
          stationCode: 'ST-02',
          stationFullName: 'ST-02 Panggangan',
          isAvailable: true,
        ),
        PosMenu(
          id: '51111111-1111-4111-8111-111111110003',
          name: 'Ayam Goreng Lengkuas',
          category: 'Makanan Utama',
          price: 32000,
          prepMinutes: 12,
          stationCode: 'ST-02',
          stationFullName: 'ST-02 Panggangan',
          isAvailable: false,
        ),
        PosMenu(
          id: '51111111-1111-4111-8111-111111110004',
          name: 'Es Kopi Susu Aren',
          category: 'Minuman',
          price: 18000,
          prepMinutes: 4,
          stationCode: 'ST-03',
          stationFullName: 'ST-03 Minuman',
          isAvailable: true,
        ),
        PosMenu(
          id: '51111111-1111-4111-8111-111111110006',
          name: 'Sate Maranggi Sapi',
          category: 'Makanan Utama',
          price: 38000,
          prepMinutes: 12,
          stationCode: 'ST-02',
          stationFullName: 'ST-02 Panggangan',
          isAvailable: true,
        ),
        PosMenu(
          id: '51111111-1111-4111-8111-111111110005',
          name: 'Tahu Tempe Mendoan',
          category: 'Camilan',
          price: 15000,
          prepMinutes: 6,
          stationCode: 'ST-01',
          stationFullName: 'ST-01 Wok & Tumis',
          isAvailable: true,
        ),
      ];

  List<PosOrder> _initialPendingQrOrders() => <PosOrder>[
        PosOrder(
          id: 'qr-109',
          orderNumber: '#QR-109',
          customerName: 'Budi',
          tableLabel: 'Meja 06',
          paymentMethod: 'TUNAI',
          paymentStatus: 'UNPAID',
          status: 'PENDING_PAYMENT',
          totalAmount: 92000,
          elapsedDisplay: '01:45',
          createdAt: DateTime(2026, 12, 8, 21, 50),
          items: const <PosOrderItem>[
            PosOrderItem(
              id: 'i1',
              menuName: 'Nasi Goreng Spesial',
              quantity: 2,
              lineTotal: 56000,
            ),
            PosOrderItem(
              id: 'i2',
              menuName: 'Es Kopi Susu Aren',
              quantity: 2,
              lineTotal: 36000,
            ),
          ],
        ),
        PosOrder(
          id: 'qr-110',
          orderNumber: '#QR-110',
          customerName: 'Sinta',
          tableLabel: 'Meja 02',
          paymentMethod: 'TUNAI',
          paymentStatus: 'UNPAID',
          status: 'PENDING_PAYMENT',
          totalAmount: 57000,
          elapsedDisplay: '03:12',
          createdAt: DateTime(2026, 12, 8, 21, 47),
          items: const <PosOrderItem>[
            PosOrderItem(
              id: 'i3',
              menuName: 'Iga Bakar Madu',
              quantity: 1,
              lineTotal: 45000,
            ),
            PosOrderItem(
              id: 'i4',
              menuName: 'Es Jeruk Peras',
              quantity: 1,
              lineTotal: 12000,
            ),
          ],
        ),
      ];

  List<PosTableQr> _initialTables() => const <PosTableQr>[
        PosTableQr(
          id: 't1',
          tableNumber: '01',
          tableLabel: 'Meja 01',
          tableToken: 'm01',
          capacity: 4,
          isOccupied: false,
        ),
        PosTableQr(
          id: 't2',
          tableNumber: '02',
          tableLabel: 'Meja 02',
          tableToken: 'm02',
          capacity: 4,
          isOccupied: true,
        ),
        PosTableQr(
          id: 't3',
          tableNumber: '03',
          tableLabel: 'Meja 03',
          tableToken: 'm03',
          capacity: 4,
          isOccupied: false,
        ),
        PosTableQr(
          id: 't4',
          tableNumber: '04',
          tableLabel: 'Meja 04',
          tableToken: 'm04',
          capacity: 4,
          isOccupied: true,
        ),
      ];

  List<PosOrder> _initialCompletedOrders() => <PosOrder>[
        PosOrder(
          id: 'ord-2038',
          orderNumber: '#ORD-2038',
          customerName: 'Pelanggan',
          tableLabel: 'Dine-In • Meja 05',
          paymentMethod: 'QRIS',
          paymentStatus: 'PAID',
          status: 'COMPLETED',
          totalAmount: 96000,
          createdAt: DateTime(2026, 12, 8, 21, 48),
          items: const <PosOrderItem>[],
        ),
        PosOrder(
          id: 'ord-2037',
          orderNumber: '#ORD-2037',
          customerName: 'Pelanggan',
          tableLabel: 'Dine-In • Meja 11',
          paymentMethod: 'TUNAI',
          paymentStatus: 'PAID',
          status: 'COMPLETED',
          totalAmount: 126000,
          createdAt: DateTime(2026, 12, 8, 21, 35),
          items: const <PosOrderItem>[],
        ),
        PosOrder(
          id: 'qr-108',
          orderNumber: '#QR-108',
          customerName: 'Pelanggan',
          tableLabel: 'Takeaway • #TK-18',
          paymentMethod: 'QRIS',
          paymentStatus: 'PAID',
          status: 'COMPLETED',
          totalAmount: 54000,
          createdAt: DateTime(2026, 12, 8, 21, 22),
          items: const <PosOrderItem>[],
        ),
        PosOrder(
          id: 'ord-2035',
          orderNumber: '#ORD-2035',
          customerName: 'Pelanggan',
          tableLabel: 'Dine-In • Meja 03',
          paymentMethod: 'QRIS',
          paymentStatus: 'PAID',
          status: 'COMPLETED',
          totalAmount: 65000,
          createdAt: DateTime(2026, 12, 8, 21, 10),
          items: const <PosOrderItem>[],
        ),
        PosOrder(
          id: 'ord-2034',
          orderNumber: '#ORD-2034',
          customerName: 'Pelanggan',
          tableLabel: 'Dine-In • Meja 09',
          paymentMethod: 'TUNAI',
          paymentStatus: 'PAID',
          status: 'COMPLETED',
          totalAmount: 81400,
          createdAt: DateTime(2026, 12, 8, 20, 54),
          items: const <PosOrderItem>[],
        ),
        PosOrder(
          id: 'ord-2033',
          orderNumber: '#ORD-2033',
          customerName: 'Pelanggan',
          tableLabel: 'Takeaway • #TK-17',
          paymentMethod: 'QRIS',
          paymentStatus: 'PAID',
          status: 'COMPLETED',
          totalAmount: 114000,
          createdAt: DateTime(2026, 12, 8, 20, 41),
          items: const <PosOrderItem>[],
        ),
      ];

  int get _cartTotal =>
      _cart.values.fold<int>(0, (sum, item) => sum + item.lineTotal);

  void _showFeedback(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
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
    setState(() => _isSubmittingPos = true);

    final tableShort = _isDineIn
        ? 'Dine-In • ${_selectedTableOption.split(' • ').first}'
        : 'Takeaway • #TK-${_orderCounter - 2020}';
    final total = _cartTotal;
    final items = _cart.values.toList();

    await _api.createWalkInOrder(
      tenantId: widget.tenantId,
      storeCode: widget.storeCode,
      customerName: 'Pelanggan Kasir',
      tableLabel: tableShort,
      paymentMethod: _paymentMethod == 'QRIS' ? 'QRIS' : 'CASHIER',
      items: items,
    );

    if (!mounted) return;
    final code = '#ORD-${_orderCounter++}';
    setState(() {
      _completedOrders = <PosOrder>[
        PosOrder(
          id: code,
          orderNumber: code,
          customerName: 'Pelanggan Kasir',
          tableLabel: tableShort,
          paymentMethod: _paymentMethod,
          paymentStatus: 'PAID',
          status: 'COMPLETED',
          totalAmount: total,
          createdAt: DateTime.now(),
          items: items
              .map(
                (e) => PosOrderItem(
                  id: e.menu.id,
                  menuName: e.menu.name,
                  quantity: e.quantity,
                  lineTotal: e.lineTotal,
                  note: e.note,
                ),
              )
              .toList(),
        ),
        ..._completedOrders,
      ];
      _cart.clear();
      _isSubmittingPos = false;
    });
    _showFeedback('Pesanan $code (${formatRupiah(total)}) berhasil dikirim ke dapur.');
  }

  Future<void> _confirmQrOrder(PosOrder order) async {
    await _api.updateOrderStatus(
      tenantId: widget.tenantId,
      storeCode: widget.storeCode,
      orderId: order.id,
      status: 'QUEUED',
    );
    if (!mounted) return;
    setState(() {
      _pendingQrOrders =
          _pendingQrOrders.where((o) => o.id != order.id).toList();
      _completedOrders = <PosOrder>[
        order.copyWith(status: 'COMPLETED', paymentStatus: 'PAID'),
        ..._completedOrders,
      ];
    });
    _showFeedback(
      '${order.displayOrderCode} (${order.tableLabel}) dikonfirmasi lunas & diteruskan ke KDS Dapur.',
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
      tenantId: widget.tenantId,
      storeCode: widget.storeCode,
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
    var stationFull = editing?.stationFullName ?? 'ST-01 Wok & Tumis';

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
                  items: const <String>[
                    'ST-01 Wok & Tumis',
                    'ST-02 Panggangan',
                    'ST-03 Minuman',
                  ]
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
      final price = int.tryParse(priceCtrl.text.trim()) ?? 20000;
      final prep = int.tryParse(prepCtrl.text.trim()) ?? 8;
      final shortCode = stationFull.split(' ').first;
      setState(() {
        if (editing == null) {
          _menus = <PosMenu>[
            ..._menus,
            PosMenu(
              id: 'menu-${DateTime.now().millisecondsSinceEpoch}',
              name: nameCtrl.text.trim(),
              category: category,
              price: price,
              prepMinutes: prep,
              stationCode: shortCode,
              stationFullName: stationFull,
              isAvailable: true,
            ),
          ];
        } else {
          _menus = _menus
              .map(
                (m) => m.id == editing.id
                    ? m.copyWith(
                        name: nameCtrl.text.trim(),
                        category: category,
                        price: price,
                        prepMinutes: prep,
                        stationCode: shortCode,
                        stationFullName: stationFull,
                      )
                    : m,
              )
              .toList();
        }
      });
    }
    nameCtrl.dispose();
    priceCtrl.dispose();
    prepCtrl.dispose();
  }

  void _addTable() {
    final nextNum = (_tables.length + 1).toString().padLeft(2, '0');
    setState(() {
      _tables = <PosTableQr>[
        ..._tables,
        PosTableQr(
          id: 't-$nextNum',
          tableNumber: nextNum,
          tableLabel: 'Meja $nextNum',
          tableToken: 'm$nextNum',
          capacity: 4,
          isOccupied: false,
        ),
      ];
    });
    _showFeedback('Meja $nextNum beserta QR Code berhasil ditambahkan.');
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
              pendingQrCount: _pendingQrOrders.length,
              onTapLock: () =>
                  _showFeedback('Layar kasir terkunci — masukkan PIN staf.'),
              onTapSettings: () =>
                  _showFeedback('Outlet aktif: ${widget.outletName} • ${widget.storeCode}'),
            ),
            Expanded(
              child: _buildActiveScreen(),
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
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: PosPalette.green,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${widget.outletName} • ${widget.storeCode}',
                            style: const TextStyle(
                              color: PosPalette.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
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
                  child: GridView.builder(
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
                      value: _selectedTableOption,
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
  // LAYAR 2: KITCHEN SYNCH — Antrean Verifikasi Bayar QR
  // ===========================================================================
  Widget _buildQrVerificationScreen() {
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
                      'Verifikasi Pembayaran Self-Order QR',
                      style: TextStyle(
                        color: PosPalette.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Pesanan pelanggan meja dengan metode Bayar di Kasir (Pay-First Gate)',
                      style: TextStyle(
                        color: PosPalette.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: PosPalette.orangeSoftBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: PosPalette.orange),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: PosPalette.orange,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      '${_pendingQrOrders.length} Menunggu Konfirmasi',
                      style: const TextStyle(
                        color: PosPalette.orange,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(color: PosPalette.divider, height: 1),
          const SizedBox(height: 20),
          if (_pendingQrOrders.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(40),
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
                    'Semua Pesanan QR Sudah Terverifikasi',
                    style: TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            )
          else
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
                          // Top Orange Banner Strip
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
                                  'MENUNGGU PEMBAYARAN',
                                  style: TextStyle(
                                    color: Color(0xFF0B0C0E),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                Text(
                                  order.elapsedDisplay,
                                  style: const TextStyle(
                                    color: Color(0xFF0B0C0E),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Order Code & Table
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
                          // Items List
                          Container(
                            constraints: const BoxConstraints(minHeight: 88),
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
                                      child: Text(
                                        '${it.quantity}x ${it.menuName}',
                                        style: const TextStyle(
                                          color: PosPalette.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                          // Total & Confirm Button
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
                                SizedBox(
                                  height: 42,
                                  child: ElevatedButton(
                                    key: ValueKey<String>(
                                      'verify_order_${order.id}',
                                    ),
                                    onPressed: () => _confirmQrOrder(order),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: PosPalette.orange,
                                      foregroundColor: const Color(0xFF0B0C0E),
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      textStyle: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    child: const Text(
                                      'Konfirmasi Lunas & Kirim ke Dapur',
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
                                  onTap: () {
                                    setState(() {
                                      _menus = _menus
                                          .where((m) => m.id != filtered[i].id)
                                          .toList();
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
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
                child: Text(
                  'Manajemen Meja & QR Code Dine-In',
                  style: TextStyle(
                    color: PosPalette.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: PosPalette.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: PosPalette.border),
                ),
                child: Text(
                  'Store Code: ${widget.storeCode}',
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

          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _tables.length,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 290,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              mainAxisExtent: 292,
            ),
            itemBuilder: (context, idx) {
              final tb = _tables[idx];
              final routeUrl = tb.qrOrderUrl(widget.storeCode);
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
                            color: tb.isOccupied
                                ? PosPalette.orangeSoftBg
                                : PosPalette.greenBg,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: tb.isOccupied
                                  ? PosPalette.orangeBorder
                                  : PosPalette.greenBorder,
                            ),
                          ),
                          child: Text(
                            tb.isOccupied ? 'Terisi' : 'Tersedia',
                            style: TextStyle(
                              color: tb.isOccupied
                                  ? PosPalette.orange
                                  : PosPalette.green,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    PosQrBox(payload: routeUrl, size: 132),
                    const SizedBox(height: 12),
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
                              onPressed: () => _showFeedback(
                                'QR ${tb.tableLabel} ($routeUrl) siap diunduh sebagai PNG.',
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: PosPalette.elevated,
                                foregroundColor: PosPalette.textPrimary,
                                side:
                                    const BorderSide(color: PosPalette.border),
                                padding: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: const Text(
                                'Unduh PNG',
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
                              onPressed: () => _showFeedback(
                                'Mengirim QR ${tb.tableLabel} ke antrean cetak printer.',
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: PosPalette.elevated,
                                foregroundColor: PosPalette.textPrimary,
                                side:
                                    const BorderSide(color: PosPalette.border),
                                padding: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: const Text(
                                'Cetak QR',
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

  // ===========================================================================
  // LAYAR 5: KITCHEN SYNCH — Laporan Penjualan Harian
  // ===========================================================================
  Widget _buildDailyReportScreen() {
    final extraRevenue = _completedOrders
        .skip(6)
        .fold<int>(0, (sum, o) => sum + o.totalAmount);
    final totalOmzet = 2480000 + extraRevenue;
    final totalOrders = 34 + (_completedOrders.length - 6).clamp(0, 999);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'Laporan Penjualan & Performa Outlet',
                  style: TextStyle(
                    color: PosPalette.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: PosPalette.surface,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: PosPalette.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedDateRange,
                    dropdownColor: PosPalette.surface,
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: PosPalette.textSecondary,
                    ),
                    style: const TextStyle(
                      color: PosPalette.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    items: const <String>[
                      'Hari Ini • 8 Des 2026',
                      '7 Hari Terakhir',
                      'Bulan Ini',
                    ]
                        .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedDateRange = v);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 36,
                child: OutlinedButton.icon(
                  onPressed: () => _showFeedback(
                    'Laporan penjualan ($_selectedDateRange) berhasil diekspor ke CSV.',
                  ),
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

          // 4 KPI Metric Cards
          Row(
            children: <Widget>[
              Expanded(
                child: _KpiCard(
                  label: 'Total Omzet Hari Ini',
                  value: formatRupiah(totalOmzet),
                  valueColor: PosPalette.textPrimary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _KpiCard(
                  label: 'Total Transaksi Selesai',
                  value: '$totalOrders Pesanan',
                  valueColor: PosPalette.textPrimary,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: _KpiCard(
                  label: 'Pembayaran QRIS vs Tunai',
                  value: '62% QRIS • 38% Tunai',
                  valueColor: PosPalette.orange,
                  valueFontSize: 16.5,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: _KpiCard(
                  label: 'Rata-rata Waktu Penyajian',
                  value: '08:40 menit',
                  valueColor: PosPalette.green,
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
                        SizedBox(width: 80, child: _TableHead('WAKTU')),
                        Expanded(flex: 2, child: _TableHead('NO. ORDER')),
                        Expanded(flex: 3, child: _TableHead('TIPE & MEJA')),
                        Expanded(flex: 2, child: _TableHead('METODE BAYAR')),
                        Expanded(flex: 2, child: _TableHead('STATUS DAPUR')),
                        Expanded(
                          flex: 2,
                          child: _TableHead('TOTAL NOMINAL', alignRight: true),
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < _completedOrders.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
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
                            width: 80,
                            child: Text(
                              _completedOrders[i].formattedTime,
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
                              _completedOrders[i].displayOrderCode,
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Text(
                              _completedOrders[i].tableLabel,
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _PaymentMethodBadge(
                                method: _completedOrders[i].paymentMethod,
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
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: PosPalette.greenBg,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: PosPalette.greenBorder,
                                  ),
                                ),
                                child: Text(
                                  _completedOrders[i].status,
                                  style: const TextStyle(
                                    color: PosPalette.green,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              formatRupiah(_completedOrders[i].totalAmount),
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                color: PosPalette.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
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
    this.valueFontSize = 20,
  });

  final String label;
  final String value;
  final Color valueColor;
  final double valueFontSize;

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
              fontSize: valueFontSize,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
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
