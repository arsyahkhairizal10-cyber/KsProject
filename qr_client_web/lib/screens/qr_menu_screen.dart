import 'dart:async';

import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../services/qr_order_service.dart';
import '../theme/qr_theme.dart';
import '../widgets/menu_item_card.dart';
import 'qr_cart_screen.dart';
import 'qr_order_status_screen.dart';
import 'qr_payment_screen.dart';

/// **LAYAR 1: KATALOG MENU UTAMA (`KITCHEN SYNCH — QR Client`)**
///
/// Memvalidasi parameter URL `/order/:storeCode/:tableToken` secara dinamis ke
/// `GET /api/public/outlet-table/:storeCode/:tableToken`, memuat menu asli dari
/// `GET /api/public/menus?tenant_id=...` secara langsung dari server.
class QrMenuScreen extends StatefulWidget {
  const QrMenuScreen({
    super.key,
    required this.routeParams,
    this.orderService,
  });

  final QrRouteParams routeParams;
  final QrOrderService? orderService;

  @override
  State<QrMenuScreen> createState() => _QrMenuScreenState();
}

class _QrMenuScreenState extends State<QrMenuScreen> {
  static const String _allCategoryLabel = 'Semua';

  late final QrOrderService _service;
  late final bool _ownsService;

  StreamSubscription<QrMenuStockEvent>? _stockSub;
  StreamSubscription<QrOrderStatusEvent>? _orderStatusSub;
  StreamSubscription<QrStationLoadEvent>? _stationLoadSub;

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _manualStoreCtrl = TextEditingController();
  final TextEditingController _manualTableCtrl = TextEditingController();
  late QrRouteParams _activeRouteParams;

  bool _isResolvingTable = true;
  bool _isLoadingMenus = false;
  bool _isInvalidTable = false;

  QrTableSession? _session;
  List<QrMenuItem> _menus = <QrMenuItem>[];
  List<String> _categories = <String>[];
  int _estimatedWaitMinutes = 0;
  bool _isRushHour = false;
  bool _balancingActive = false;
  bool _isSilentSyncing = false;

  String _searchQuery = '';
  String _selectedCategory = _allCategoryLabel;
  String _customerName = '';

  final Map<String, QrCartItem> _cart = <String, QrCartItem>{};
  QrSubmittedOrder? _lastActiveOrder;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.orderService == null;
    _service = widget.orderService ?? QrOrderService();
    _activeRouteParams = widget.routeParams;

    _stockSub = _service.onMenuStockChanged.listen((QrMenuStockEvent event) {
      if (!mounted) return;
      setState(() {
        _menus = _menus
            .map(
              (QrMenuItem m) => m.id == event.menuId
                  ? m.copyWith(isAvailable: event.isAvailable)
                  : m,
            )
            .toList(growable: false);
        if (!event.isAvailable) {
          _cart.remove(event.menuId);
        }
      });
    });

    _orderStatusSub =
        _service.onOrderStatusUpdated.listen((QrOrderStatusEvent event) {
      if (!mounted) return;
      final active = _lastActiveOrder;
      if (active == null) return;
      if (active.orderId == event.orderId ||
          active.orderNumber == event.orderNumber) {
        setState(() {
          _lastActiveOrder = active.copyWith(
            stage: event.stage,
            estimatedWaitMinutes:
                event.estimatedWaitMinutes ?? active.estimatedWaitMinutes,
          );
        });
      }
    });

    _stationLoadSub =
        _service.onStationLoadUpdated.listen((QrStationLoadEvent event) {
      if (!mounted) return;
      setState(() {
        _estimatedWaitMinutes = event.estimatedWaitMinutes;
        _isRushHour = event.isRushHour;
        _balancingActive = event.balancingActive;
      });
      _reloadMenusSilently();
    });

    _initializeTableAndMenus();
  }

  @override
  void dispose() {
    _stockSub?.cancel();
    _orderStatusSub?.cancel();
    _stationLoadSub?.cancel();
    _searchController.dispose();
    _manualStoreCtrl.dispose();
    _manualTableCtrl.dispose();
    if (_ownsService) {
      _service.dispose();
    }
    super.dispose();
  }

  Future<void> _initializeTableAndMenus() async {
    if (!_activeRouteParams.isValid) {
      setState(() {
        _isResolvingTable = false;
        _isInvalidTable = true;
      });
      return;
    }

    setState(() {
      _isResolvingTable = true;
      _isInvalidTable = false;
    });

    final resolvedSession = await _service.fetchOutletTable(
      storeCode: _activeRouteParams.storeCode,
      tableToken: _activeRouteParams.tableToken,
    );

    if (!mounted) return;

    if (resolvedSession == null) {
      setState(() {
        _session = null;
        _isResolvingTable = false;
        _isInvalidTable = true;
      });
      return;
    }

    setState(() {
      _session = resolvedSession;
      _estimatedWaitMinutes = resolvedSession.estimatedWaitMinutes;
      _isResolvingTable = false;
      _isLoadingMenus = true;
    });

    _service.connectRealtime(
      tenantId: resolvedSession.tenantId,
      storeCode: resolvedSession.storeCode,
    );

    await _reloadMenusOnly();
  }

  void _openManualTableSession() {
    final store = _manualStoreCtrl.text.trim();
    final table = _manualTableCtrl.text.trim();
    if (store.isEmpty || table.isEmpty) return;
    setState(() {
      _activeRouteParams = QrRouteParams(storeCode: store, tableToken: table);
    });
    _initializeTableAndMenus();
  }

  Future<void> _reloadMenusOnly() async {
    final session = _session;
    if (session == null) return;

    setState(() {
      _isLoadingMenus = true;
    });

    final result = await _service.fetchMenus(
      tenantId: session.tenantId,
      storeCode: session.storeCode,
    );

    if (!mounted) return;
    setState(() {
      _menus = result.menus;
      _categories = result.categories;
      _estimatedWaitMinutes = result.estimatedWaitMinutes;
      _isRushHour = result.isRushHour;
      _balancingActive = result.balancingActive;
      if (_selectedCategory != _allCategoryLabel &&
          !_categories.contains(_selectedCategory)) {
        _selectedCategory = _allCategoryLabel;
      }
      _isLoadingMenus = false;
    });
  }

  /// Menyegarkan urutan katalog & estimasi waktu per menu dari Balancing Engine
  /// secara diam-diam saat event `station:load_updated` diterima via WebSocket.
  Future<void> _reloadMenusSilently() async {
    final session = _session;
    if (session == null || _isSilentSyncing || _isLoadingMenus) return;
    _isSilentSyncing = true;
    try {
      final result = await _service.fetchMenus(
        tenantId: session.tenantId,
        storeCode: session.storeCode,
      );
      if (!mounted || result.menus.isEmpty) return;
      setState(() {
        _menus = result.menus;
        _categories = result.categories;
        _isRushHour = result.isRushHour || _isRushHour;
        _balancingActive = result.balancingActive;
      });
    } finally {
      _isSilentSyncing = false;
    }
  }

  List<String> get _categoryTabs => _categories.isEmpty
      ? const <String>[]
      : <String>[_allCategoryLabel, ..._categories];

  List<QrMenuItem> get _filteredMenus {
    final query = _searchQuery.trim().toLowerCase();
    return _menus.where((QrMenuItem item) {
      if (_selectedCategory != _allCategoryLabel &&
          item.category != _selectedCategory) {
        return false;
      }
      if (query.isNotEmpty) {
        return item.name.toLowerCase().contains(query) ||
            item.description.toLowerCase().contains(query) ||
            item.category.toLowerCase().contains(query);
      }
      return true;
    }).toList(growable: false);
  }

  List<QrCartItem> get _cartItems => _cart.values.toList(growable: false);

  int get _cartItemCount => _cart.values.fold<int>(
        0,
        (int sum, QrCartItem item) => sum + item.quantity,
      );

  int get _cartSubtotal => _cart.values.fold<int>(
        0,
        (int sum, QrCartItem item) => sum + item.lineTotal,
      );

  void _setCartQuantity(QrMenuItem menu, int nextQty) {
    if (!menu.isAvailable) return;
    setState(() {
      if (nextQty <= 0) {
        _cart.remove(menu.id);
      } else {
        final existing = _cart[menu.id];
        _cart[menu.id] = QrCartItem(
          menu: menu,
          quantity: nextQty,
          note: existing?.note ?? '',
        );
      }
    });
  }

  void _updateCartQuantityById(String menuId, int nextQty) {
    final existing = _cart[menuId];
    if (existing == null) return;
    _setCartQuantity(existing.menu, nextQty);
  }

  void _updateCartNoteById(String menuId, String note) {
    final existing = _cart[menuId];
    if (existing == null) return;
    setState(() {
      _cart[menuId] = existing.copyWith(note: note);
    });
  }

  Future<void> _openCartScreen() async {
    final session = _session;
    if (session == null || _cart.isEmpty) return;

    final createdOrder = await Navigator.of(context).push<QrSubmittedOrder>(
      MaterialPageRoute<QrSubmittedOrder>(
        builder: (BuildContext context) => QrCartScreen(
          session: session,
          initialItems: _cartItems,
          initialCustomerName: _customerName,
          orderService: _service,
          onQuantityChanged: _updateCartQuantityById,
          onNoteChanged: _updateCartNoteById,
        ),
      ),
    );

    if (createdOrder == null || !mounted) return;

    _service.joinOrderRoom(
      tenantId: session.tenantId,
      orderId: createdOrder.orderId,
    );

    setState(() {
      _customerName = createdOrder.customerName;
      _cart.clear();
      _lastActiveOrder = createdOrder;
    });

    if (createdOrder.isPaid) {
      await _openOrderStatusScreen(createdOrder);
    } else {
      await _openPaymentScreen(createdOrder);
    }
  }

  Future<void> _openPaymentScreen(QrSubmittedOrder order) async {
    final afterPayment = await Navigator.of(context).push<QrSubmittedOrder>(
      MaterialPageRoute<QrSubmittedOrder>(
        builder: (BuildContext context) => QrPaymentScreen(
          order: order,
          orderService: _service,
        ),
      ),
    );

    if (afterPayment == null || !mounted) return;

    setState(() {
      _lastActiveOrder = afterPayment;
    });

    await _openOrderStatusScreen(afterPayment);
  }

  Future<void> _openOrderStatusScreen(QrSubmittedOrder order) async {
    final updatedOrder = await Navigator.of(context).push<QrSubmittedOrder>(
      MaterialPageRoute<QrSubmittedOrder>(
        builder: (BuildContext context) => QrOrderStatusScreen(
          initialOrder: order,
          orderService: _service,
        ),
      ),
    );

    if (updatedOrder != null && mounted) {
      setState(() {
        _lastActiveOrder = updatedOrder;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return QrMobileViewport(
      child: Scaffold(
        backgroundColor: QrAppPalette.darkCanvas,
        body: SafeArea(
          child: _isResolvingTable
              ? _buildInitialTableLoader()
              : (_isInvalidTable || _session == null)
                  ? _buildInvalidQrState()
                  : _buildCatalogBody(_session!),
        ),
      ),
    );
  }

  Widget _buildInitialTableLoader() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: QrAppPalette.primaryOrange,
            ),
          ),
          SizedBox(height: 14),
          Text(
            'Memverifikasi identitas meja...',
            style: TextStyle(
              color: QrAppPalette.darkTextSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInvalidQrState() {
    final hasParams = _activeRouteParams.isValid;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: QrAppPalette.darkSurface,
            borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
            border: Border.all(color: QrAppPalette.darkBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.asset(
                    'assets/images/logo_kitchen_synch.png',
                    key: const ValueKey<String>('qr_brand_logo'),
                    width: 60,
                    height: 60,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: QrAppPalette.primaryOrangeSoftBg,
                        borderRadius: BorderRadius.circular(14),
                        border:
                            Border.all(color: QrAppPalette.primaryOrangeBorder),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.qr_code_scanner_rounded,
                        size: 28,
                        color: QrAppPalette.primaryOrange,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                hasParams
                    ? 'QR Code Meja Tidak Valid atau Tidak Ditemukan'
                    : 'Pindai QR Code Meja Outlet',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: QrAppPalette.darkTextPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                hasParams
                    ? 'Silakan pindai ulang QR Code resmi di meja outlet atau periksa Kode Toko dan Token Meja di bawah ini.'
                    : 'Pindai QR Code pada meja outlet untuk membuka menu, atau masukkan Kode Toko & Token Meja secara manual.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: QrAppPalette.darkTextSecondary,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              TextField(
                key: const ValueKey<String>('qr_manual_store'),
                controller: _manualStoreCtrl,
                style: const TextStyle(
                  color: QrAppPalette.darkTextPrimary,
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  hintText: 'Kode Toko Outlet',
                  hintStyle: const TextStyle(
                    color: QrAppPalette.darkTextSecondary,
                    fontSize: 12.5,
                  ),
                  filled: true,
                  fillColor: QrAppPalette.darkCanvas,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        const BorderSide(color: QrAppPalette.darkBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        const BorderSide(color: QrAppPalette.darkBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        const BorderSide(color: QrAppPalette.primaryOrange),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('qr_manual_table'),
                controller: _manualTableCtrl,
                style: const TextStyle(
                  color: QrAppPalette.darkTextPrimary,
                  fontSize: 13,
                ),
                decoration: InputDecoration(
                  hintText: 'Token Meja QR',
                  hintStyle: const TextStyle(
                    color: QrAppPalette.darkTextSecondary,
                    fontSize: 12.5,
                  ),
                  filled: true,
                  fillColor: QrAppPalette.darkCanvas,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        const BorderSide(color: QrAppPalette.darkBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        const BorderSide(color: QrAppPalette.darkBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide:
                        const BorderSide(color: QrAppPalette.primaryOrange),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 44,
                child: ElevatedButton(
                  key: const ValueKey<String>('qr_manual_submit'),
                  onPressed: _openManualTableSession,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: QrAppPalette.primaryOrange,
                    foregroundColor: const Color(0xFF0B0C0E),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Buka Menu Meja',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              if (hasParams) ...<Widget>[
                const SizedBox(height: 10),
                SizedBox(
                  height: 40,
                  child: OutlinedButton.icon(
                    onPressed: _initializeTableAndMenus,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: QrAppPalette.darkElevated,
                      foregroundColor: QrAppPalette.darkTextPrimary,
                      side: const BorderSide(color: QrAppPalette.darkBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 16,
                      color: QrAppPalette.primaryOrange,
                    ),
                    label: const Text(
                      'Coba Muat Ulang',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCatalogBody(QrTableSession session) {
    final visibleMenus = _filteredMenus;
    final currentWait = _cart.isEmpty
        ? _estimatedWaitMinutes
        : _service.calculateOrderWaitMinutes(_cartItems);

    return Stack(
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildHeader(session, waitMinutes: currentWait),
            if (_lastActiveOrder != null)
              _buildActiveOrderBanner(_lastActiveOrder!),
            _buildSearchAndCategories(),
            Expanded(
              child: _isLoadingMenus
                  ? const _MenuLoadingSkeletonList()
                  : _menus.isEmpty
                      ? _buildEmptyCatalogState()
                      : visibleMenus.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text(
                                  'Menu tidak ditemukan untuk pencarian ini.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: QrAppPalette.darkTextSecondary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                          : ListView.separated(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                _cartItemCount > 0 ? 92 : 20,
                              ),
                              itemCount: visibleMenus.length,
                              separatorBuilder:
                                  (BuildContext context, int index) =>
                                      const SizedBox(height: 12),
                              itemBuilder: (BuildContext context, int index) {
                                final item = visibleMenus[index];
                                final qty = _cart[item.id]?.quantity ?? 0;
                                return MenuItemCard(
                                  key: ValueKey<String>(
                                    'menu_card_${item.id}',
                                  ),
                                  menu: item,
                                  quantityInCart: qty,
                                  onAdd: () => _setCartQuantity(item, 1),
                                  onIncrement: () =>
                                      _setCartQuantity(item, qty + 1),
                                  onDecrement: () =>
                                      _setCartQuantity(item, qty - 1),
                                );
                              },
                            ),
            ),
          ],
        ),

        // Floating Bottom Cart Bar hanya tampil jika minimal 1 item dipilih
        if (_cartItemCount > 0)
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: _buildFloatingCartBar(),
          ),
      ],
    );
  }

  Widget _buildEmptyCatalogState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: QrAppPalette.darkSurface,
            borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
            border: Border.all(color: QrAppPalette.darkBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: QrAppPalette.darkElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: QrAppPalette.darkBorder),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.restaurant_menu_rounded,
                  size: 24,
                  color: QrAppPalette.primaryOrange,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Menu Belum Tersedia',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: QrAppPalette.darkTextPrimary,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Katalog menu untuk outlet ini belum tersedia atau sedang disinkronisasi.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: QrAppPalette.darkTextSecondary,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 40,
                child: OutlinedButton.icon(
                  onPressed: _reloadMenusOnly,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: QrAppPalette.darkElevated,
                    foregroundColor: QrAppPalette.darkTextPrimary,
                    side: const BorderSide(color: QrAppPalette.darkBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(
                    Icons.refresh_rounded,
                    size: 16,
                    color: QrAppPalette.primaryOrange,
                  ),
                  label: const Text(
                    'Muat Ulang',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(QrTableSession session, {required int waitMinutes}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      color: QrAppPalette.darkCanvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  'assets/images/logo_kitchen_synch.png',
                  width: 34,
                  height: 34,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: QrAppPalette.primaryOrange,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: const Icon(
                      Icons.restaurant_rounded,
                      color: Colors.white,
                      size: 19,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  session.outletName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: QrAppPalette.darkTextPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: QrAppPalette.primaryOrangeSoftBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: QrAppPalette.primaryOrange,
                    width: 1.0,
                  ),
                ),
                child: Text(
                  session.tableLabel,
                  style: const TextStyle(
                    color: QrAppPalette.primaryOrange,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (waitMinutes > 0) ...<Widget>[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: QrAppPalette.darkSurface,
                borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
                border: Border.all(
                  color: _isRushHour
                      ? QrAppPalette.primaryOrange
                      : QrAppPalette.darkBorder,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.access_time_rounded,
                        size: 16,
                        color: QrAppPalette.primaryOrange,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: RichText(
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          text: TextSpan(
                            style: const TextStyle(
                              fontFamily: 'Plus Jakarta Sans',
                              color: QrAppPalette.darkTextSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                            children: <InlineSpan>[
                              const TextSpan(
                                text: 'Estimasi penyajian dapur saat ini ',
                              ),
                              TextSpan(
                                text: '~$waitMinutes menit',
                                style: const TextStyle(
                                  color: QrAppPalette.primaryOrange,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_balancingActive) ...<Widget>[
                    const SizedBox(height: 5),
                    Text(
                      _isRushHour
                          ? 'Jam sibuk (Rush Hour) • Menu lebih cepat diprioritaskan di atas'
                          : 'Balancing Engine aktif • Menu lebih cepat diprioritaskan di atas',
                      style: const TextStyle(
                        color: QrAppPalette.darkTextSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActiveOrderBanner(QrSubmittedOrder activeOrder) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: QrAppPalette.darkSurface,
        borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
        child: InkWell(
          onTap: () => activeOrder.isPaid
              ? _openOrderStatusScreen(activeOrder)
              : _openPaymentScreen(activeOrder),
          borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
              border: Border.all(color: QrAppPalette.primaryOrange),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: activeOrder.isPaid
                        ? QrAppPalette.statusGreen
                        : QrAppPalette.primaryOrange,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Pesanan ${activeOrder.displayOrderNumber} • ${activeOrder.effectiveStageLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: QrAppPalette.darkTextPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Text(
                  'Lihat Status',
                  style: TextStyle(
                    color: QrAppPalette.primaryOrange,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: QrAppPalette.primaryOrange,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchAndCategories() {
    final tabs = _categoryTabs;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: <Widget>[
          TextField(
            controller: _searchController,
            onChanged: (String v) => setState(() => _searchQuery = v),
            style: const TextStyle(
              color: QrAppPalette.darkTextPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: 'Cari menu makanan atau minuman...',
              hintStyle: const TextStyle(
                color: QrAppPalette.darkTextSecondary,
                fontSize: 13,
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 19,
                color: QrAppPalette.darkTextSecondary,
              ),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                      icon: const Icon(
                        Icons.clear_rounded,
                        size: 18,
                        color: QrAppPalette.darkTextSecondary,
                      ),
                    ),
              filled: true,
              fillColor: QrAppPalette.darkSurface,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
                borderSide: const BorderSide(color: QrAppPalette.darkBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
                borderSide: const BorderSide(color: QrAppPalette.darkBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
                borderSide: const BorderSide(
                  color: QrAppPalette.primaryOrange,
                  width: 1.4,
                ),
              ),
            ),
          ),
          if (tabs.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: tabs.map((String categoryLabel) {
                    final selected = _selectedCategory == categoryLabel;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Material(
                        color: selected
                            ? QrAppPalette.primaryOrange
                            : QrAppPalette.darkSurface,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          onTap: () => setState(
                            () => _selectedCategory = categoryLabel,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: selected
                                    ? QrAppPalette.primaryOrange
                                    : QrAppPalette.darkBorder,
                              ),
                            ),
                            child: Text(
                              categoryLabel,
                              style: TextStyle(
                                color: selected
                                    ? Colors.white
                                    : QrAppPalette.darkTextSecondary,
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
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFloatingCartBar() {
    return Material(
      color: QrAppPalette.primaryOrange,
      borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
      child: InkWell(
        key: const ValueKey<String>('view_cart_bar'),
        onTap: _openCartScreen,
        borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: <Widget>[
              const Icon(
                Icons.shopping_bag_outlined,
                size: 19,
                color: Colors.white,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$_cartItemCount Item • ${formatRupiah(_cartSubtotal)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    'Lihat Keranjang',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(width: 5),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuLoadingSkeletonList extends StatelessWidget {
  const _MenuLoadingSkeletonList();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      itemCount: 4,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) {
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: QrAppPalette.darkSurface,
            borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
            border: Border.all(color: QrAppPalette.darkBorder),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: QrAppPalette.darkElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 150,
                      height: 14,
                      decoration: BoxDecoration(
                        color: QrAppPalette.darkElevated,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: 110,
                      height: 11,
                      decoration: BoxDecoration(
                        color: QrAppPalette.darkElevated,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Container(
                          width: 80,
                          height: 14,
                          decoration: BoxDecoration(
                            color: QrAppPalette.darkElevated,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        Container(
                          width: 78,
                          height: 30,
                          decoration: BoxDecoration(
                            color: QrAppPalette.darkElevated,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
