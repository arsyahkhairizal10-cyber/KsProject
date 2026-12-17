import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/api_config.dart';
import '../data/services/kds_api_service.dart';
import '../data/services/kds_socket_service.dart';
import '../models/kds_models.dart';
import '../services/kds_sound_service.dart';
import '../widgets/completed_orders_drawer.dart';
import '../widgets/kds_navigation_sidebar.dart';
import '../widgets/ticket_card.dart';
import 'cafe_profile_screen.dart';
import 'kds_login_screen.dart';
import 'stock_management_screen.dart';

/// Layar utama Aplikasi Tablet KDS Dapur (WBS 1.3.4).
///
/// Navbar atas dibuat ringkas:
/// - Kiri: tombol buka Sidebar Kiri (`Icons.menu_rounded`) + jam real-time (`HH:mm:ss`)
///   beserta indikator status online.
/// - Kanan: dropdown **Filter Stasiun** dan ringkasan **Antrean & Estimasi Waktu**.
///
/// Area grid kartu pesanan tampil penuh dari kiri ke kanan tanpa panel kanan.
class KdsBoardScreen extends StatefulWidget {
  const KdsBoardScreen({
    super.key,
    this.apiService,
    this.socketService,
    this.soundService = const KdsSoundService(),
    this.tenantId = '',
    this.cafeName = '',
    this.storeCode = '',
    this.cafeEmail = '',
    this.cafeAddress = '',
    this.initialStationCode = 'ALL',
  });

  final KdsApiService? apiService;
  final KdsSocketService? socketService;
  final KdsSoundService soundService;
  final String tenantId;
  final String cafeName;
  final String storeCode;
  final String cafeEmail;
  final String cafeAddress;
  final String initialStationCode;

  @override
  State<KdsBoardScreen> createState() => _KdsBoardScreenState();
}

class _KdsBoardScreenState extends State<KdsBoardScreen> {
  static const Color _primaryOrange = Color(0xFFF97316);

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  late final KdsApiService _apiService;
  late final bool _ownsApiService;
  late final KdsSocketService _socketService;
  late final bool _ownsSocketService;

  StreamSubscription<bool>? _socketConnectionSub;
  StreamSubscription<KitchenTicket>? _orderNewSub;
  StreamSubscription<KitchenTicket>? _orderStatusSub;
  StreamSubscription<MenuStockChangeEvent>? _menuStockSub;

  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  bool _isLoading = true;
  bool _isSocketConnected = false;
  bool _soundEnabled = true;
  bool _showAllDaySummary = false;
  String _selectedStationCode = 'ALL';
  KdsStatusFilter _selectedFilter = KdsStatusFilter.all;

  List<KitchenTicket> _tickets = <KitchenTicket>[];
  List<KitchenTicket> _completedHistory = <KitchenTicket>[];
  List<KitchenMenuStock> _menuStocks = <KitchenMenuStock>[];
  List<KitchenStationOption> _stations = <KitchenStationOption>[
    const KitchenStationOption(code: 'ALL', name: 'Semua Stasiun'),
  ];
  final Set<String> _updatingTicketCodes = <String>{};
  final Set<String> _alertedOverdueCodes = <String>{};

  @override
  void initState() {
    super.initState();
    _ownsApiService = widget.apiService == null;
    _apiService = widget.apiService ?? KdsApiService();
    _ownsSocketService = widget.socketService == null;
    _socketService = widget.socketService ?? KdsSocketService();
    _isSocketConnected = _socketService.isConnected;
    _stations = List<KitchenStationOption>.from(_apiService.stationOptions);

    final validStationCodes =
        _stations.map((KitchenStationOption option) => option.code).toSet();
    _selectedStationCode = validStationCodes.contains(widget.initialStationCode)
        ? widget.initialStationCode
        : 'ALL';

    _completedHistory = <KitchenTicket>[];

    _loadSoundPreference();
    _loadBoardData();
    _initRealtimeSocket();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      var newlyOverdueDetected = false;
      final updatedTickets = _tickets.map((KitchenTicket ticket) {
        if (ticket.isCompleted) return ticket;
        final next =
            ticket.copyWith(elapsedSeconds: ticket.elapsedSeconds + 1);
        if (next.isOverdue && !_alertedOverdueCodes.contains(next.orderCode)) {
          _alertedOverdueCodes.add(next.orderCode);
          newlyOverdueDetected = true;
        }
        return next;
      }).toList(growable: false);

      setState(() {
        _now = DateTime.now();
        _tickets = updatedTickets;
      });

      if (newlyOverdueDetected && _soundEnabled) {
        widget.soundService.playOverdueAlert();
      }
    });
  }

  Future<void> _loadSoundPreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(KdsSoundService.soundEnabledPrefKey);
      if (saved != null && mounted) {
        setState(() {
          _soundEnabled = saved;
        });
      }
    } catch (_) {
      // Gunakan default suara aktif jika penyimpanan tidak tersedia.
    }
  }

  Future<void> _toggleSoundEnabled() async {
    final next = !_soundEnabled;
    setState(() {
      _soundEnabled = next;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(KdsSoundService.soundEnabledPrefKey, next);
    } catch (_) {
      // Abaikan error penyimpanan.
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _socketConnectionSub?.cancel();
    _orderNewSub?.cancel();
    _orderStatusSub?.cancel();
    _menuStockSub?.cancel();
    if (_ownsSocketService) {
      _socketService.dispose();
    }
    if (_ownsApiService) {
      _apiService.dispose();
    }
    super.dispose();
  }

  void _initRealtimeSocket() {
    _socketConnectionSub = _socketService.connectionStream.listen(
      (bool connected) {
        if (!mounted) return;
        setState(() {
          _isSocketConnected = connected;
        });
      },
    );

    _orderNewSub = _socketService.onOrderNew.listen(
      (KitchenTicket incoming) {
        if (!mounted) return;
        if (incoming.isCancelled) {
          setState(() {
            _tickets = _tickets
                .where(
                  (KitchenTicket t) =>
                      t.id != incoming.id && t.orderCode != incoming.orderCode,
                )
                .toList();
          });
          return;
        }
        final kitchenTicket = incoming.withoutBarDrinkItems();
        if (kitchenTicket == null) return;

        _apiService.upsertCachedTicket(kitchenTicket);
        var isNewTicket = false;
        var isNewlyOverdue = false;

        setState(() {
          final index = _tickets.indexWhere(
            (KitchenTicket t) =>
                t.id == kitchenTicket.id ||
                t.orderCode == kitchenTicket.orderCode,
          );
          final next = List<KitchenTicket>.from(_tickets);
          if (kitchenTicket.isCompleted) {
            if (index != -1) {
              next.removeAt(index);
            }
            _completedHistory = <KitchenTicket>[
              kitchenTicket,
              ..._completedHistory.where(
                (KitchenTicket h) => h.orderCode != kitchenTicket.orderCode,
              ),
            ];
          } else if (index != -1) {
            next[index] = kitchenTicket;
          } else {
            next.insert(0, kitchenTicket);
            isNewTicket = true;
          }

          if (kitchenTicket.isOverdue &&
              !_alertedOverdueCodes.contains(kitchenTicket.orderCode)) {
            _alertedOverdueCodes.add(kitchenTicket.orderCode);
            isNewlyOverdue = true;
          }
          _tickets = next;
        });

        if (_soundEnabled) {
          if (isNewlyOverdue) {
            widget.soundService.playOverdueAlert();
          } else if (isNewTicket) {
            widget.soundService.playNewOrderChime();
          }
        }
      },
    );

    _orderStatusSub = _socketService.onOrderStatusUpdated.listen(
      (KitchenTicket incoming) {
        if (!mounted) return;
        if (incoming.isCancelled) {
          setState(() {
            _tickets = _tickets
                .where(
                  (KitchenTicket t) =>
                      t.id != incoming.id && t.orderCode != incoming.orderCode,
                )
                .toList();
          });
          return;
        }

        final kitchenTicket = incoming.withoutBarDrinkItems();
        setState(() {
          final index = _tickets.indexWhere(
            (KitchenTicket t) =>
                t.id == incoming.id || t.orderCode == incoming.orderCode,
          );
          final next = List<KitchenTicket>.from(_tickets);
          if (incoming.isCompleted) {
            if (index != -1) {
              next.removeAt(index);
            }
            if (kitchenTicket != null || index != -1) {
              final doneTicket = kitchenTicket ?? incoming;
              _apiService.upsertCachedTicket(doneTicket);
              _completedHistory = <KitchenTicket>[
                doneTicket,
                ..._completedHistory.where(
                  (KitchenTicket h) => h.orderCode != doneTicket.orderCode,
                ),
              ];
            }
          } else if (kitchenTicket != null) {
            _apiService.upsertCachedTicket(kitchenTicket);
            if (index != -1) {
              next[index] = kitchenTicket;
            } else {
              next.insert(0, kitchenTicket);
            }
          }
          _tickets = next;
        });
      },
    );

    _menuStockSub = _socketService.onMenuStockChanged.listen(
      (MenuStockChangeEvent event) {
        if (!mounted) return;
        setState(() {
          _menuStocks = _menuStocks
              .map(
                (KitchenMenuStock menu) => menu.menuId == event.menuId
                    ? menu.copyWith(isAvailable: event.isAvailable)
                    : menu,
              )
              .toList(growable: false);
        });
      },
    );

    _socketService.connect(
      tenantId: widget.tenantId,
      storeCode: widget.storeCode,
      token: ApiConfig.authToken,
      onConnectionChanged: (bool connected) {
        if (!mounted) return;
        setState(() {
          _isSocketConnected = connected;
        });
      },
    );
  }

  Future<void> _loadBoardData({
    bool showLoading = true,
    bool chimeOnNewTickets = false,
  }) async {
    if (showLoading && mounted) {
      setState(() {
        _isLoading = true;
      });
    }

    final existingCodes =
        _tickets.map((KitchenTicket t) => t.orderCode).toSet();

    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      _apiService.fetchActiveOrders(
        widget.tenantId,
        storeCode: widget.storeCode,
      ),
      _apiService.fetchStations(
        widget.tenantId,
        storeCode: widget.storeCode,
      ),
      _apiService.fetchMenus(
        widget.tenantId,
        storeCode: widget.storeCode,
      ),
    ]);

    if (!mounted) return;
    final fetchedTickets = (results[0] as List<KitchenTicket>)
        .where((KitchenTicket t) => !t.isCompleted && !t.isCancelled)
        .map((KitchenTicket t) => t.withoutBarDrinkItems())
        .whereType<KitchenTicket>()
        .toList(growable: false);
    final fetchedStations = (results[1] as List<KitchenStationOption>)
        .where((KitchenStationOption s) => !s.isBarOrDrinkStation)
        .toList(growable: false);
    final fetchedMenus = results[2] as List<KitchenMenuStock>;

    final hasNewTickets = fetchedTickets
        .any((KitchenTicket t) => !existingCodes.contains(t.orderCode));

    for (final ticket in fetchedTickets) {
      if (ticket.isOverdue) {
        _alertedOverdueCodes.add(ticket.orderCode);
      }
    }

    final validStationCodes =
        fetchedStations.map((KitchenStationOption s) => s.code).toSet();

    setState(() {
      _tickets = fetchedTickets;
      _stations = fetchedStations;
      if (!validStationCodes.contains(_selectedStationCode)) {
        _selectedStationCode = 'ALL';
      }
      _menuStocks = fetchedMenus;
      _isLoading = false;
    });

    if (chimeOnNewTickets && hasNewTickets && _soundEnabled) {
      await widget.soundService.playNewOrderChime();
    }
  }

  String get _activeStationLabel {
    for (final option in _stations) {
      if (option.code == _selectedStationCode) {
        return option.fullLabel;
      }
    }
    return 'Semua Stasiun';
  }

  List<KitchenTicket> get _stationTickets {
    final active =
        _tickets.where((KitchenTicket t) => !t.isCompleted).toList();
    if (_selectedStationCode == 'ALL') {
      return active;
    }
    return active
        .where((KitchenTicket t) => t.stationCode == _selectedStationCode)
        .toList();
  }

  List<KitchenTicket> get _visibleTickets {
    final filtered = _stationTickets
        .where((KitchenTicket t) => t.matchesFilter(_selectedFilter))
        .toList();

    filtered.sort((KitchenTicket a, KitchenTicket b) {
      final priorityA = _ticketSortPriority(a);
      final priorityB = _ticketSortPriority(b);
      if (priorityA != priorityB) {
        return priorityA.compareTo(priorityB);
      }
      return b.elapsedSeconds.compareTo(a.elapsedSeconds);
    });

    return filtered;
  }

  int _ticketSortPriority(KitchenTicket ticket) {
    if (ticket.isOverdue) return 0;
    if (ticket.isCooking) return 1;
    return 2;
  }

  int _computeEstimatedMinutes(List<KitchenTicket> queue) {
    if (queue.isEmpty) return 0;
    final waitingCount = queue.where((KitchenTicket t) => t.isWaiting).length;
    final cookingCount = queue.where((KitchenTicket t) => t.isCooking).length;
    final totalPrep = queue.fold<int>(
      0,
      (int sum, KitchenTicket t) => sum + t.estimatedMinutes,
    );
    final avgPrep = (totalPrep / queue.length).round();
    final parallelFactor = cookingCount > 0 ? 2 : 1;
    final backlogPenalty = (waitingCount * 2) ~/ parallelFactor;
    return avgPrep + backlogPenalty;
  }

  Future<void> _handleAdvanceTicket(KitchenTicket ticket) async {
    if (_updatingTicketCodes.contains(ticket.orderCode)) return;

    final nextStatus = (ticket.allItemsCompleted || ticket.isCooking)
        ? KitchenTicketStatus.completed
        : KitchenTicketStatus.cooking;

    setState(() {
      _updatingTicketCodes.add(ticket.orderCode);
    });

    final updated = await _apiService.updateOrderStatus(
          ticket.id,
          nextStatus.apiValue,
          tenantId: widget.tenantId,
          storeCode: widget.storeCode,
        ) ??
        ticket.copyWith(
          status: nextStatus,
          items: nextStatus == KitchenTicketStatus.completed
              ? ticket.items
                  .map(
                    (KitchenTicketItem item) => item.copyWith(
                      status: KitchenTicketStatus.completed,
                      isCompleted: true,
                    ),
                  )
                  .toList(growable: false)
              : ticket.items,
        );

    _socketService.emitOrderStatusUpdated(
      orderId: ticket.id,
      status: nextStatus.apiValue,
      tenantId: widget.tenantId,
    );

    if (!mounted) return;

    setState(() {
      _updatingTicketCodes.remove(ticket.orderCode);
      if (nextStatus == KitchenTicketStatus.completed) {
        _tickets = _tickets
            .where((KitchenTicket t) => t.orderCode != ticket.orderCode)
            .toList(growable: false);
        _completedHistory = <KitchenTicket>[
          updated,
          ..._completedHistory
              .where((KitchenTicket h) => h.orderCode != updated.orderCode),
        ];
      } else {
        _tickets = _tickets
            .map(
              (KitchenTicket t) =>
                  t.orderCode == ticket.orderCode ? updated : t,
            )
            .toList(growable: false);
      }
    });

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        backgroundColor: const Color(0xFF181A1F),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: Color(0xFF2A2D35)),
        ),
        content: Text(
          nextStatus == KitchenTicketStatus.cooking
              ? '${ticket.orderCode} (${ticket.targetTitle}) mulai dimasak.'
              : '${ticket.orderCode} (${ticket.targetTitle}) selesai & masuk riwayat.',
          style: const TextStyle(
            color: Color(0xFFF9FAFB),
            fontWeight: FontWeight.w600,
          ),
        ),
        action: nextStatus == KitchenTicketStatus.completed
            ? SnackBarAction(
                label: 'URUNGKAN',
                textColor: _primaryOrange,
                onPressed: () => _undoCompleteTicket(ticket),
              )
            : null,
      ),
    );
  }

  Future<void> _handleToggleItemCompleted(
    KitchenTicket ticket,
    KitchenTicketItem item,
  ) async {
    final nextCompleted = !item.isCompleted;
    final updated = await _apiService.toggleItemCheckOff(
          ticket.id,
          item.id,
          nextCompleted,
        ) ??
        ticket.copyWith(
          status: nextCompleted && ticket.isWaiting
              ? KitchenTicketStatus.cooking
              : ticket.status,
          items: ticket.items
              .map(
                (KitchenTicketItem i) => i.id == item.id
                    ? i.copyWith(
                        isCompleted: nextCompleted,
                        status: nextCompleted
                            ? KitchenTicketStatus.completed
                            : KitchenTicketStatus.cooking,
                      )
                    : i,
              )
              .toList(growable: false),
        );
    if (!mounted) return;
    setState(() {
      _tickets = _tickets
          .map(
            (KitchenTicket t) => t.orderCode == ticket.orderCode ? updated : t,
          )
          .toList(growable: false);
    });
  }

  Future<void> _undoCompleteTicket(KitchenTicket originalTicket) async {
    final resetTicket = originalTicket.copyWith(
      status: KitchenTicketStatus.cooking,
      items: originalTicket.items
          .map(
            (KitchenTicketItem i) => i.copyWith(
              isCompleted: false,
              status: KitchenTicketStatus.cooking,
            ),
          )
          .toList(growable: false),
    );
    _apiService.upsertCachedTicket(resetTicket);
    final restored = await _apiService.updateOrderStatus(
          originalTicket.id,
          KitchenTicketStatus.cooking.apiValue,
          tenantId: widget.tenantId,
          storeCode: widget.storeCode,
        ) ??
        resetTicket;
    _socketService.emitOrderStatusUpdated(
      orderId: originalTicket.id,
      status: KitchenTicketStatus.cooking.apiValue,
      tenantId: widget.tenantId,
    );
    if (!mounted) return;
    setState(() {
      _completedHistory = _completedHistory
          .where((KitchenTicket h) => h.orderCode != restored.orderCode)
          .toList(growable: false);
      final exists = _tickets
          .any((KitchenTicket t) => t.orderCode == restored.orderCode);
      if (!exists) {
        _tickets = <KitchenTicket>[restored, ..._tickets];
      }
    });
  }

  Future<void> _handleToggleMenuAvailability(
    KitchenMenuStock menu,
    bool isAvailable,
  ) async {
    setState(() {
      _menuStocks = _menuStocks
          .map(
            (KitchenMenuStock item) => item.menuId == menu.menuId
                ? item.copyWith(isAvailable: isAvailable)
                : item,
          )
          .toList(growable: false);
    });

    await _apiService.toggleMenuStock(
      menu.menuId,
      isAvailable,
      tenantId: widget.tenantId,
      storeCode: widget.storeCode,
    );
    _socketService.emitMenuStockChanged(
      menuId: menu.menuId,
      isAvailable: isAvailable,
      tenantId: widget.tenantId,
    );
  }

  Future<void> _openStockManagementPage() async {
    Navigator.of(context).pop(); // tutup sidebar kiri
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => StockManagementScreen(
          apiService: _apiService,
          tenantId: widget.tenantId,
          storeCode: widget.storeCode,
          initialStocks: _menuStocks,
          onToggleAvailability: _handleToggleMenuAvailability,
          stockChangeStream: _socketService.onMenuStockChanged,
        ),
      ),
    );
  }

  void _openCompletedHistoryDrawer() {
    Navigator.of(context).pop(); // tutup sidebar kiri
    _scaffoldKey.currentState?.openEndDrawer();
  }

  Future<void> _openCafeProfilePage() async {
    Navigator.of(context).pop(); // tutup sidebar kiri
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => CafeProfileScreen(
          cafeName: widget.cafeName,
          storeCode: widget.storeCode,
          cafeEmail: widget.cafeEmail,
          cafeAddress: widget.cafeAddress,
          activeStationLabel: _activeStationLabel,
          onLogoutConfirmed: _performLogoutOutlet,
        ),
      ),
    );
  }

  Future<void> _performLogoutOutlet() async {
    await KdsDeviceBindingKeys.clearOutletBinding();
    if (!mounted) return;

    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => KdsLoginScreen(
          apiService: _ownsApiService ? null : _apiService,
          socketService: _ownsSocketService ? null : _socketService,
        ),
      ),
      (Route<dynamic> route) => false,
    );
  }

  String get _formattedClock {
    final hh = _now.hour.toString().padLeft(2, '0');
    final mm = _now.minute.toString().padLeft(2, '0');
    final ss = _now.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stationQueue = _stationTickets;
    final visibleTickets = _visibleTickets;
    final outOfStockCount =
        _menuStocks.where((KitchenMenuStock m) => !m.isAvailable).length;

    final waitingCount =
        stationQueue.where((KitchenTicket t) => t.isWaiting).length;
    final cookingCount =
        stationQueue.where((KitchenTicket t) => t.isCooking).length;
    final overdueCount =
        stationQueue.where((KitchenTicket t) => t.isOverdue).length;
    final estimatedMinutes = _computeEstimatedMinutes(stationQueue);
    final summaryItems = _computeAllDaySummary(stationQueue);
    final totalActivePortions = summaryItems.fold<int>(
      0,
      (int sum, _AllDaySummaryEntry entry) => sum + entry.totalQuantity,
    );

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: theme.scaffoldBackgroundColor,
      drawer: KdsNavigationSidebar(
        cafeName: widget.cafeName,
        storeCode: widget.storeCode,
        activeTicketsCount: stationQueue.length,
        activePortionsCount: totalActivePortions,
        isAllDaySummaryOpen: _showAllDaySummary,
        totalMenusCount: _menuStocks.length,
        outOfStockCount: outOfStockCount,
        completedOrdersCount: _completedHistory.length,
        soundEnabled: _soundEnabled,
        onSelectBoard: () => Navigator.of(context).pop(),
        onToggleAllDaySummary: () {
          Navigator.of(context).pop();
          setState(() {
            _showAllDaySummary = !_showAllDaySummary;
          });
        },
        onOpenStockControl: _openStockManagementPage,
        onOpenCompletedHistory: _openCompletedHistoryDrawer,
        onOpenCafeProfile: _openCafeProfilePage,
        onToggleSound: _toggleSoundEnabled,
      ),
      endDrawer: CompletedOrdersDrawer(
        completedTickets: _completedHistory,
        onRecallTicket: _undoCompleteTicket,
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _buildNavbar(
              context,
              activeCount: stationQueue.length,
              estimatedMinutes: estimatedMinutes,
            ),
            _buildFilterBar(
              context,
              allCount: stationQueue.length,
              waitingCount: waitingCount,
              cookingCount: cookingCount,
              overdueCount: overdueCount,
              totalActivePortions: totalActivePortions,
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(
                    child: _isLoading
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: _primaryOrange,
                            ),
                          )
                        : visibleTickets.isEmpty
                            ? _buildEmptyState(
                                context,
                                hasActiveTickets: _tickets.isNotEmpty,
                              )
                            : _buildTicketGrid(visibleTickets),
                  ),
                  if (_showAllDaySummary)
                    _buildAllDaySummaryPanel(
                      context,
                      entries: summaryItems,
                      totalPortions: totalActivePortions,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Navbar atas minimalis:
  /// - Kiri: tombol Menu Sidebar + Jam Real-Time (`HH:mm:ss`) & status online.
  /// - Kanan: dropdown Filter Stasiun & ringkasan Antrean + Estimasi Waktu.
  Widget _buildNavbar(
    BuildContext context, {
    required int activeCount,
    required int estimatedMinutes,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final stations = _stations;

    final bgCard = colorScheme.surface;
    final bgSubtle = colorScheme.surfaceContainerHighest;
    final borderColor = colorScheme.outline;
    final textPrimary = colorScheme.onSurface;
    final textSecondary = colorScheme.onSurfaceVariant;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bgCard,
        border: Border(
          bottom: BorderSide(color: borderColor, width: 1.0),
        ),
      ),
      child: Row(
        children: <Widget>[
          // Sisi Kiri: Tombol Menu Sidebar + Jam Real-Time & Status Online
          Material(
            color: bgSubtle,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              key: const ValueKey<String>('open_sidebar_button'),
              onTap: () => _scaffoldKey.currentState?.openDrawer(),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: borderColor),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.menu_rounded,
                  color: textPrimary,
                  size: 20,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: bgSubtle,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  key: const ValueKey<String>('socket_status_dot'),
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: _isSocketConnected
                        ? const Color(0xFF22C55E)
                        : const Color(0xFF9CA3AF),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formattedClock,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _isSocketConnected ? 'Online' : 'Offline',
                  key: const ValueKey<String>('socket_status_label'),
                  style: TextStyle(
                    color: _isSocketConnected
                        ? const Color(0xFF22C55E)
                        : textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 12),

          // Sisi Kanan: Dropdown Filter Stasiun & Ringkasan Antrean + Estimasi
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: bgSubtle,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _selectedStationCode,
                          icon: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: textSecondary,
                            size: 18,
                          ),
                          dropdownColor: bgCard,
                          borderRadius: BorderRadius.circular(10),
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                          items: stations
                              .map(
                                (KitchenStationOption option) =>
                                    DropdownMenuItem<String>(
                                  value: option.code,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        option.isAll
                                            ? Icons.grid_view_rounded
                                            : Icons.restaurant_rounded,
                                        size: 14,
                                        color: _primaryOrange,
                                      ),
                                      const SizedBox(width: 7),
                                      Text(option.fullLabel),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (String? value) {
                            if (value == null) return;
                            setState(() {
                              _selectedStationCode = value;
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: bgSubtle,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '$activeCount Antrean',
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            child: Text(
                              '•',
                              style: TextStyle(
                                color: textSecondary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Text(
                            '~$estimatedMinutes mnt',
                            style: const TextStyle(
                              color: _primaryOrange,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(
    BuildContext context, {
    required int allCount,
    required int waitingCount,
    required int cookingCount,
    required int overdueCount,
    required int totalActivePortions,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(color: colorScheme.outline),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  _StatusFilterPill(
                    label: KdsStatusFilter.all.label,
                    count: allCount,
                    selected: _selectedFilter == KdsStatusFilter.all,
                    activeColor: _primaryOrange,
                    onTap: () =>
                        setState(() => _selectedFilter = KdsStatusFilter.all),
                  ),
                  const SizedBox(width: 8),
                  _StatusFilterPill(
                    label: KdsStatusFilter.waiting.label,
                    count: waitingCount,
                    selected: _selectedFilter == KdsStatusFilter.waiting,
                    activeColor: _primaryOrange,
                    onTap: () => setState(
                      () => _selectedFilter = KdsStatusFilter.waiting,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusFilterPill(
                    label: KdsStatusFilter.cooking.label,
                    count: cookingCount,
                    selected: _selectedFilter == KdsStatusFilter.cooking,
                    activeColor: _primaryOrange,
                    onTap: () => setState(
                      () => _selectedFilter = KdsStatusFilter.cooking,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusFilterPill(
                    label: KdsStatusFilter.overdue.label,
                    count: overdueCount,
                    selected: _selectedFilter == KdsStatusFilter.overdue,
                    activeColor: const Color(0xFF991B1B),
                    emphasizeAlert: overdueCount > 0,
                    onTap: () => setState(
                      () => _selectedFilter = KdsStatusFilter.overdue,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          TextButton.icon(
            key: const ValueKey<String>('toggle_all_day_summary_button'),
            onPressed: () {
              setState(() {
                _showAllDaySummary = !_showAllDaySummary;
              });
            },
            style: TextButton.styleFrom(
              foregroundColor: _showAllDaySummary
                  ? Colors.white
                  : colorScheme.onSurfaceVariant,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
                side: BorderSide(
                  color: _showAllDaySummary
                      ? _primaryOrange
                      : colorScheme.outline,
                ),
              ),
              backgroundColor: _showAllDaySummary
                  ? _primaryOrange
                  : colorScheme.surface,
            ),
            icon: const Icon(Icons.summarize_outlined, size: 16),
            label: Text(
              'Rekap Masak ($totalActivePortions)',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () => _loadBoardData(
              showLoading: false,
              chimeOnNewTickets: true,
            ),
            style: TextButton.styleFrom(
              foregroundColor: colorScheme.onSurfaceVariant,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
                side: BorderSide(color: colorScheme.outline),
              ),
              backgroundColor: colorScheme.surface,
            ),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text(
              'Muat Ulang',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<_AllDaySummaryEntry> _computeAllDaySummary(List<KitchenTicket> queue) {
    final counts = <String, int>{};
    for (final ticket in queue) {
      if (ticket.isCompleted) continue;
      for (final item in ticket.items) {
        if (item.isCompleted) continue;
        final name = item.name.trim();
        if (name.isEmpty) continue;
        counts[name] = (counts[name] ?? 0) + item.quantity;
      }
    }
    final list = counts.entries
        .map(
          (MapEntry<String, int> e) =>
              _AllDaySummaryEntry(name: e.key, totalQuantity: e.value),
        )
        .toList();
    list.sort((_AllDaySummaryEntry a, _AllDaySummaryEntry b) {
      final cmp = b.totalQuantity.compareTo(a.totalQuantity);
      return cmp != 0 ? cmp : a.name.compareTo(b.name);
    });
    return list;
  }

  Widget _buildAllDaySummaryPanel(
    BuildContext context, {
    required List<_AllDaySummaryEntry> entries,
    required int totalPortions,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: const ValueKey<String>('all_day_summary_panel'),
      width: 256,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          left: BorderSide(color: colorScheme.outline, width: 1.0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              border: Border(bottom: BorderSide(color: colorScheme.outline)),
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.summarize_outlined,
                  size: 18,
                  color: _primaryOrange,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Rekap Masak Aktif',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '$totalPortions porsi belum selesai',
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup rekap',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  onPressed: () {
                    setState(() {
                      _showAllDaySummary = false;
                    });
                  },
                  icon: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'Belum ada item aktif untuk direkap.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: entries.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (BuildContext context, int index) {
                      final entry = entries[index];
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: colorScheme.outline),
                        ),
                        child: Row(
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: _primaryOrange,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                '${entry.totalQuantity}x',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                entry.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colorScheme.onSurface,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTicketGrid(List<KitchenTicket> tickets) {
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: tickets.length,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 260,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        mainAxisExtent: 340,
      ),
      itemBuilder: (BuildContext context, int index) {
        final ticket = tickets[index];
        return TicketCard(
          key: ValueKey<String>(ticket.orderCode),
          ticket: ticket,
          isUpdating: _updatingTicketCodes.contains(ticket.orderCode),
          onAdvanceStatus: () => _handleAdvanceTicket(ticket),
          onToggleItemCompleted: (KitchenTicketItem item) =>
              _handleToggleItemCompleted(ticket, item),
        );
      },
    );
  }

  Widget _buildEmptyState(
    BuildContext context, {
    required bool hasActiveTickets,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 440),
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
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colorScheme.outline),
              ),
              child: Icon(
                hasActiveTickets
                    ? Icons.filter_alt_off_rounded
                    : Icons.soup_kitchen_outlined,
                size: 28,
                color: _primaryOrange,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              hasActiveTickets
                  ? 'Tidak Ada Tiket pada Filter Ini'
                  : 'Belum Ada Pesanan Masuk',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasActiveTickets
                  ? 'Coba ubah filter status atau pilih "Semua Stasiun" untuk melihat pesanan aktif lainnya.'
                  : 'Menunggu pesanan baru dari POS atau QR Client',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 13,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: hasActiveTickets
                  ? () {
                      setState(() {
                        _selectedFilter = KdsStatusFilter.all;
                        _selectedStationCode = 'ALL';
                      });
                    }
                  : () => _loadBoardData(
                        showLoading: false,
                        chimeOnNewTickets: true,
                      ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _primaryOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                shadowColor: Colors.transparent,
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: Icon(
                hasActiveTickets
                    ? Icons.restart_alt_rounded
                    : Icons.refresh_rounded,
                size: 17,
              ),
              label: Text(
                hasActiveTickets
                    ? 'Tampilkan Semua Tiket'
                    : 'Segarkan Antrean',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusFilterPill extends StatelessWidget {
  const _StatusFilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.activeColor,
    required this.onTap,
    this.emphasizeAlert = false,
  });

  final String label;
  final int count;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;
  final bool emphasizeAlert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final borderColor = selected
        ? activeColor
        : (emphasizeAlert
            ? (isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFCA5A5))
            : colorScheme.outline);
    final backgroundColor = selected
        ? activeColor
        : (emphasizeAlert
            ? (isDark ? const Color(0xFF2B1416) : const Color(0xFFFEF2F2))
            : colorScheme.surface);
    final textColor = selected
        ? Colors.white
        : (emphasizeAlert
            ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B))
            : colorScheme.onSurface);

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: borderColor, width: 1.0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  color: textColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? const Color(0x33FFFFFF)
                      : colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    color: selected
                        ? Colors.white
                        : (emphasizeAlert
                            ? (isDark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFF991B1B))
                            : colorScheme.onSurfaceVariant),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AllDaySummaryEntry {
  const _AllDaySummaryEntry({
    required this.name,
    required this.totalQuantity,
  });

  final String name;
  final int totalQuantity;
}
