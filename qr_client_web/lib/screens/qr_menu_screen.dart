import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../services/qr_order_service.dart';
import '../theme/qr_theme.dart';
import '../widgets/cart_bottom_sheet.dart';
import '../widgets/menu_item_card.dart';
import 'qr_order_status_screen.dart';
import 'qr_payment_screen.dart';

/// Layar utama pemesanan dine-in pelanggan melalui QR meja (`qr_client_web`).
class QrMenuScreen extends StatefulWidget {
  const QrMenuScreen({
    super.key,
    required this.session,
    this.orderService,
  });

  final QrTableSession session;
  final QrOrderService? orderService;

  @override
  State<QrMenuScreen> createState() => _QrMenuScreenState();
}

class _QrMenuScreenState extends State<QrMenuScreen> {
  static const Color _primaryOrange = Color(0xFFF97316);

  late final QrOrderService _service;
  late final bool _ownsService;

  final TextEditingController _searchController = TextEditingController();

  bool _isLoading = true;
  String _searchQuery = '';
  QrMenuCategory _selectedCategory = QrMenuCategory.all;

  List<QrMenuItem> _menus = <QrMenuItem>[];
  final Map<String, QrCartItem> _cart = <String, QrCartItem>{};
  QrSubmittedOrder? _lastActiveOrder;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.orderService == null;
    _service = widget.orderService ?? QrOrderService();

    _loadCatalog();
    _service.connectRealtime(
      storeCode: widget.session.storeCode,
      onMenuStockUpdated: (String menuId, bool isAvailable) {
        if (!mounted) return;
        setState(() {
          _menus = _menus
              .map(
                (QrMenuItem m) =>
                    m.id == menuId ? m.copyWith(isAvailable: isAvailable) : m,
              )
              .toList(growable: false);
          if (!isAvailable) {
            _cart.remove(menuId);
          }
        });
      },
      onOrderStageUpdated: (String orderCode, QrOrderStage stage) {
        if (!mounted) return;
        if (_lastActiveOrder != null &&
            _lastActiveOrder!.orderCode == orderCode) {
          setState(() {
            _lastActiveOrder = _lastActiveOrder!.copyWith(stage: stage);
          });
        }
      },
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    if (_ownsService) {
      _service.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    final loaded = await _service.fetchMenuCatalog(widget.session.storeCode);
    if (!mounted) return;
    setState(() {
      _menus = loaded;
      _isLoading = false;
    });
  }

  List<QrMenuItem> get _filteredMenus {
    final query = _searchQuery.trim().toLowerCase();
    return _menus.where((QrMenuItem item) {
      if (_selectedCategory != QrMenuCategory.all &&
          item.category != _selectedCategory) {
        return false;
      }
      if (query.isNotEmpty) {
        return item.name.toLowerCase().contains(query) ||
            item.description.toLowerCase().contains(query);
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

  void _clearCart() {
    setState(() {
      _cart.clear();
    });
  }

  void _openCartSheet() {
    if (_cart.isEmpty) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        return CartBottomSheet(
          session: widget.session,
          initialItems: _cartItems,
          calculateWaitMinutes: _service.calculateOrderWaitMinutes,
          onQuantityChanged: _updateCartQuantityById,
          onNoteChanged: _updateCartNoteById,
          onClearCart: _clearCart,
          onProceedToPayment: _openPaymentScreen,
        );
      },
    );
  }

  Future<void> _openPaymentScreen() async {
    if (_cart.isEmpty) return;
    final submitted = await Navigator.of(context).push<QrSubmittedOrder>(
      MaterialPageRoute<QrSubmittedOrder>(
        builder: (BuildContext context) => QrPaymentScreen(
          session: widget.session,
          cartItems: _cartItems,
          orderService: _service,
        ),
      ),
    );

    if (submitted == null || !mounted) return;

    setState(() {
      _cart.clear();
      _lastActiveOrder = submitted;
    });

    await _openOrderStatusScreen(submitted);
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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final visibleMenus = _filteredMenus;
    final currentWait = _service.calculateOrderWaitMinutes(_cartItems);

    return QrMobileViewport(
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        body: SafeArea(
          child: Stack(
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _buildHeader(context, waitMinutes: currentWait),
                  if (_lastActiveOrder != null)
                    _buildActiveOrderBanner(context, _lastActiveOrder!),
                  _buildSearchAndCategories(context),
                  Expanded(
                    child: _isLoading
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: _primaryOrange,
                            ),
                          )
                        : visibleMenus.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    'Menu tidak ditemukan untuk pencarian ini.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: colorScheme.onSurfaceVariant,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: EdgeInsets.fromLTRB(
                                  14,
                                  12,
                                  14,
                                  _cartItemCount > 0 ? 96 : 20,
                                ),
                                itemCount: visibleMenus.length,
                                separatorBuilder:
                                    (BuildContext context, int index) =>
                                        const SizedBox(height: 10),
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

              // Bilah Keranjang Mengambang di Bawah Layar
              if (_cartItemCount > 0)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: _buildFloatingCartBar(context),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, {required int waitMinutes}) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: colorScheme.outline),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _primaryOrange,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.soup_kitchen_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.session.outletName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      'KITCHEN SYNCH • ${widget.session.storeCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const ValueKey<String>('theme_toggle_button'),
                tooltip: isDark ? 'Ganti ke Tema Terang' : 'Ganti ke Tema Gelap',
                onPressed: qrThemeController.toggleTheme,
                style: IconButton.styleFrom(
                  backgroundColor: colorScheme.surfaceContainerHighest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: colorScheme.outline),
                  ),
                ),
                icon: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  size: 18,
                  color: _primaryOrange,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              // Badge Nomor Meja Aktif
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: colorScheme.outline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.table_restaurant_rounded,
                      size: 14,
                      color: _primaryOrange,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.session.tableBadge,
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),

              // Indikator Estimasi Waktu Tunggu Dapur
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: colorScheme.outline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.schedule_rounded,
                      size: 14,
                      color: _primaryOrange,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Estimasi Dapur ~$waitMinutes mnt',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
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
  }

  Widget _buildActiveOrderBanner(
    BuildContext context,
    QrSubmittedOrder activeOrder,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerHighest,
      child: InkWell(
        onTap: () => _openOrderStatusScreen(activeOrder),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: colorScheme.outline),
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Color(0xFF22C55E),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pesanan ${activeOrder.orderCode} • ${activeOrder.stage.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Text(
                'Lacak Status',
                style: TextStyle(
                  color: _primaryOrange,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: _primaryOrange,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchAndCategories(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(color: colorScheme.outline),
        ),
      ),
      child: Column(
        children: <Widget>[
          TextField(
            controller: _searchController,
            onChanged: (String v) => setState(() => _searchQuery = v),
            style: TextStyle(color: colorScheme.onSurface, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: 'Cari makanan, camilan, atau minuman...',
              hintStyle: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 19,
                color: colorScheme.onSurfaceVariant,
              ),
              suffixIcon: _searchQuery.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                      icon: Icon(
                        Icons.clear_rounded,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
              filled: true,
              fillColor: colorScheme.surface,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colorScheme.outline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: colorScheme.outline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: _primaryOrange, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: QrMenuCategory.values.map((QrMenuCategory category) {
                final selected = _selectedCategory == category;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Material(
                    color: selected ? _primaryOrange : colorScheme.surface,
                    borderRadius: BorderRadius.circular(7),
                    child: InkWell(
                      onTap: () => setState(() => _selectedCategory = category),
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color:
                                selected ? _primaryOrange : colorScheme.outline,
                          ),
                        ),
                        child: Text(
                          category.label,
                          style: TextStyle(
                            color:
                                selected ? Colors.white : colorScheme.onSurface,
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
        ],
      ),
    );
  }

  Widget _buildFloatingCartBar(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? const Color(0xFF181A1F) : const Color(0xFF111827),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        key: const ValueKey<String>('view_cart_bar'),
        onTap: _openCartSheet,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: _primaryOrange, width: 1.3),
          ),
          child: Row(
            children: <Widget>[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: _primaryOrange,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$_cartItemCount item',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Text(
                      'Estimasi Subtotal',
                      style: TextStyle(
                        color: Color(0xFF9CA3AF),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      formatRupiah(_cartSubtotal),
                      style: const TextStyle(
                        color: Color(0xFFF9FAFB),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _primaryOrange,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'Lihat Keranjang',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(
                      Icons.shopping_bag_outlined,
                      size: 16,
                      color: Colors.white,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
