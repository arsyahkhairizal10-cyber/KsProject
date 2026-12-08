import 'dart:async';

import 'package:flutter/material.dart';

import '../data/services/kds_api_service.dart';
import '../data/services/kds_socket_service.dart';
import '../models/kds_models.dart';

/// Halaman penuh **Kendali Stok Menu** khusus Kepala Koki.
///
/// Terhubung langsung dengan [KdsApiService.fetchMenus] dan
/// [KdsApiService.toggleMenuStock] serta menerima pembaruan real-time dari
/// [stockChangeStream] (`menu:stock_changed`).
class StockManagementScreen extends StatefulWidget {
  const StockManagementScreen({
    super.key,
    required this.initialStocks,
    this.onToggleAvailability,
    this.apiService,
    this.tenantId = '',
    this.storeCode = '',
    this.stockChangeStream,
  });

  final List<KitchenMenuStock> initialStocks;
  final Future<void> Function(KitchenMenuStock menu, bool isAvailable)?
      onToggleAvailability;
  final KdsApiService? apiService;
  final String tenantId;
  final String storeCode;
  final Stream<MenuStockChangeEvent>? stockChangeStream;

  @override
  State<StockManagementScreen> createState() => _StockManagementScreenState();
}

enum _StockStatusFilter { all, available, outOfStock }

class _StockManagementScreenState extends State<StockManagementScreen> {
  static const Color _primaryOrange = Color(0xFFF97316);
  static const String _allStations = 'Semua Stasiun';

  final TextEditingController _searchController = TextEditingController();

  late List<KitchenMenuStock> _stocks;
  StreamSubscription<MenuStockChangeEvent>? _stockChangeSub;
  final Set<String> _updatingIds = <String>{};
  String _searchQuery = '';
  String _selectedStation = _allStations;
  _StockStatusFilter _statusFilter = _StockStatusFilter.all;

  @override
  void initState() {
    super.initState();
    _stocks = List<KitchenMenuStock>.from(widget.initialStocks);
    _syncMenusFromApi();
    _stockChangeSub = widget.stockChangeStream?.listen(
      (MenuStockChangeEvent event) {
        if (!mounted) return;
        setState(() {
          _stocks = _stocks
              .map(
                (KitchenMenuStock m) => m.menuId == event.menuId
                    ? m.copyWith(isAvailable: event.isAvailable)
                    : m,
              )
              .toList(growable: false);
        });
      },
    );
  }

  Future<void> _syncMenusFromApi() async {
    final api = widget.apiService;
    if (api == null) return;
    final fetched = await api.fetchMenus(
      widget.tenantId,
      storeCode: widget.storeCode,
    );
    if (!mounted) return;
    if (fetched.isNotEmpty || _stocks.isEmpty) {
      setState(() {
        _stocks = List<KitchenMenuStock>.from(fetched);
      });
    }
  }

  @override
  void dispose() {
    _stockChangeSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<String> get _stationOptions {
    final stations = _stocks
        .map((KitchenMenuStock m) => m.stationName)
        .toSet()
        .toList()
      ..sort();
    return <String>[_allStations, ...stations];
  }

  List<KitchenMenuStock> get _visibleStocks {
    final query = _searchQuery.trim().toLowerCase();
    return _stocks.where((KitchenMenuStock menu) {
      if (_selectedStation != _allStations &&
          menu.stationName != _selectedStation) {
        return false;
      }
      if (_statusFilter == _StockStatusFilter.available && !menu.isAvailable) {
        return false;
      }
      if (_statusFilter == _StockStatusFilter.outOfStock && menu.isAvailable) {
        return false;
      }
      if (query.isNotEmpty &&
          !menu.menuName.toLowerCase().contains(query) &&
          !menu.stationName.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList(growable: false);
  }

  Future<void> _toggle(KitchenMenuStock menu, bool isAvailable) async {
    setState(() {
      _updatingIds.add(menu.menuId);
      _stocks = _stocks
          .map(
            (KitchenMenuStock m) => m.menuId == menu.menuId
                ? m.copyWith(isAvailable: isAvailable)
                : m,
          )
          .toList(growable: false);
    });

    if (widget.onToggleAvailability != null) {
      await widget.onToggleAvailability!(menu, isAvailable);
    } else if (widget.apiService != null) {
      await widget.apiService!.toggleMenuStock(
        menu.menuId,
        isAvailable,
        tenantId: widget.tenantId,
        storeCode: widget.storeCode,
      );
    }

    if (!mounted) return;
    setState(() {
      _updatingIds.remove(menu.menuId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final availableCount =
        _stocks.where((KitchenMenuStock m) => m.isAvailable).length;
    final outOfStockCount = _stocks.length - availableCount;
    final visible = _visibleStocks;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: colorScheme.outline)),
        leading: IconButton(
          tooltip: 'Kembali ke Papan KDS',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Row(
          children: <Widget>[
            const Icon(
              Icons.inventory_2_outlined,
              color: _primaryOrange,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'Kendali Stok Menu',
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: colorScheme.outline),
              ),
              child: Text(
                'Khusus Kepala Koki',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          _CountChip(
            label: 'Tersedia',
            count: availableCount,
            color: const Color(0xFF22C55E),
          ),
          const SizedBox(width: 8),
          _CountChip(
            label: 'Habis',
            count: outOfStockCount,
            color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Pencarian + filter stasiun + filter status
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colorScheme.outline)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  controller: _searchController,
                  onChanged: (String v) => setState(() => _searchQuery = v),
                  style: TextStyle(color: colorScheme.onSurface, fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'Cari nama menu atau stasiun...',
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
                            icon: Icon(
                              Icons.clear_rounded,
                              size: 18,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                    filled: true,
                    fillColor: colorScheme.surface,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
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
                      borderSide:
                          const BorderSide(color: _primaryOrange, width: 1.5),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: <Widget>[
                      for (final station in _stationOptions) ...<Widget>[
                        _FilterChipButton(
                          label: station,
                          selected: _selectedStation == station,
                          onTap: () =>
                              setState(() => _selectedStation = station),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Container(
                        width: 1,
                        height: 22,
                        color: colorScheme.outline,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      const SizedBox(width: 4),
                      _FilterChipButton(
                        label: 'Semua Status',
                        selected: _statusFilter == _StockStatusFilter.all,
                        onTap: () => setState(
                          () => _statusFilter = _StockStatusFilter.all,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipButton(
                        label: 'Tersedia',
                        selected:
                            _statusFilter == _StockStatusFilter.available,
                        onTap: () => setState(
                          () => _statusFilter = _StockStatusFilter.available,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _FilterChipButton(
                        label: 'Habis',
                        selected:
                            _statusFilter == _StockStatusFilter.outOfStock,
                        onTap: () => setState(
                          () => _statusFilter = _StockStatusFilter.outOfStock,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Grid kartu item menu
          Expanded(
            child: visible.isEmpty
                ? Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 420),
                      margin: const EdgeInsets.all(24),
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: colorScheme.outline),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Container(
                            width: 50,
                            height: 50,
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: colorScheme.outline),
                            ),
                            child: Icon(
                              _stocks.isEmpty
                                  ? Icons.inventory_2_outlined
                                  : Icons.filter_alt_off_rounded,
                              size: 26,
                              color: _primaryOrange,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _stocks.isEmpty
                                ? 'Belum Ada Data Menu'
                                : 'Tidak Ada Menu yang Cocok',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colorScheme.onSurface,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _stocks.isEmpty
                                ? 'Daftar menu dari outlet akan tampil otomatis setelah tersinkronisasi dengan server.'
                                : 'Coba ubah kata kunci pencarian atau pilih filter stasiun lainnya.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: visible.length,
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 320,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      mainAxisExtent: 112,
                    ),
                    itemBuilder: (BuildContext context, int index) {
                      final menu = visible[index];
                      return _StockMenuCard(
                        menu: menu,
                        isUpdating: _updatingIds.contains(menu.menuId),
                        onChanged: (bool v) => _toggle(menu, v),
                      );
                    },
                  ),
          ),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(top: BorderSide(color: colorScheme.outline)),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.sync_rounded,
                  size: 15,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Perubahan stok langsung tersinkronisasi ke Kasir, Aplikasi Waiter, dan Papan KDS.',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: colorScheme.outline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$count',
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? const Color(0xFFF97316) : colorScheme.surface,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: selected ? const Color(0xFFF97316) : colorScheme.outline,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : colorScheme.onSurface,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _StockMenuCard extends StatelessWidget {
  const _StockMenuCard({
    required this.menu,
    required this.isUpdating,
    required this.onChanged,
  });

  final KitchenMenuStock menu;
  final bool isUpdating;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final available = menu.isAvailable;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: available
              ? colorScheme.outline
              : (isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFCA5A5)),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  menu.menuName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    decoration: available ? null : TextDecoration.lineThrough,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  menu.stationName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: available
                        ? (isDark
                            ? const Color(0xFF14291E)
                            : const Color(0xFFDCFCE7))
                        : (isDark
                            ? const Color(0xFF7F1D1D)
                            : const Color(0xFFFEE2E2)),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    available ? 'Tersedia' : 'Habis',
                    style: TextStyle(
                      color: available
                          ? (isDark
                              ? const Color(0xFF4ADE80)
                              : const Color(0xFF15803D))
                          : (isDark
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFF991B1B)),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Switch(
            key: ValueKey<String>('stock_switch_${menu.menuId}'),
            value: available,
            onChanged: isUpdating ? null : onChanged,
            thumbColor: WidgetStateProperty.all<Color>(Colors.white),
            trackColor: WidgetStateProperty.resolveWith<Color>(
              (Set<WidgetState> states) {
                if (states.contains(WidgetState.selected)) {
                  return const Color(0xFF16A34A);
                }
                return isDark
                    ? const Color(0xFF7F1D1D)
                    : const Color(0xFFDC2626);
              },
            ),
            trackOutlineColor:
                WidgetStateProperty.all<Color>(Colors.transparent),
          ),
        ],
      ),
    );
  }
}
