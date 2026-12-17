import 'dart:async';

import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../services/qr_order_service.dart';
import '../theme/qr_theme.dart';

/// **LAYAR 4: STATUS PESANAN REAL-TIME (`KITCHEN SYNCH — Status Pesanan`)**
///
/// Terhubung secara real-time ke Socket.IO room `tenant_${tenantId}_order_${orderId}`
/// untuk memantau perubahan status nyata dari Kasir & KDS Dapur:
/// `Menunggu Pembayaran` -> `Diterima Dapur` -> `Sedang Dimasak` -> `Siap Disajikan`
/// secara langsung dari event backend.
class QrOrderStatusScreen extends StatefulWidget {
  const QrOrderStatusScreen({
    super.key,
    required this.initialOrder,
    required this.orderService,
  });

  final QrSubmittedOrder initialOrder;
  final QrOrderService orderService;

  @override
  State<QrOrderStatusScreen> createState() => _QrOrderStatusScreenState();
}

class _QrOrderStatusScreenState extends State<QrOrderStatusScreen>
    with SingleTickerProviderStateMixin {
  late QrSubmittedOrder _order;
  late final AnimationController _pulseController;
  StreamSubscription<QrOrderStatusEvent>? _statusSub;
  Timer? _statusPollTimer;

  @override
  void initState() {
    super.initState();
    _order = widget.initialOrder;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);

    widget.orderService.joinOrderRoom(
      tenantId: _order.session.tenantId,
      orderId: _order.orderId,
    );

    _statusSub = widget.orderService.onOrderStatusUpdated.listen(
      (QrOrderStatusEvent event) {
        if (!mounted) return;
        if (event.orderId == _order.orderId ||
            event.orderNumber == _order.orderNumber) {
          setState(() {
            _order = _order.copyWith(
              stage: event.stage,
              estimatedWaitMinutes:
                  event.estimatedWaitMinutes ?? _order.estimatedWaitMinutes,
            );
          });
          if (_order.stage == QrOrderStage.ready) {
            _statusPollTimer?.cancel();
          }
        }
      },
    );

    if (widget.orderService.enableNetwork &&
        _order.stage != QrOrderStage.ready) {
      _statusPollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
        if (!mounted || _order.stage == QrOrderStage.ready) return;
        final refreshed = await widget.orderService.refreshOrderStatus(_order);
        if (!mounted) return;
        if (refreshed.stage != _order.stage) {
          setState(() => _order = refreshed);
          if (refreshed.stage == QrOrderStage.ready) {
            _statusPollTimer?.cancel();
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _statusPollTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm WIB';
  }

  @override
  Widget build(BuildContext context) {
    final currentStep = _order.stage.stepIndex;
    final isPaid = _order.isPaid;

    return QrMobileViewport(
      child: Scaffold(
        backgroundColor: QrAppPalette.darkCanvas,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header: Status Pesanan | badge nomor order & meja
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                decoration: const BoxDecoration(
                  color: QrAppPalette.darkCanvas,
                  border: Border(
                    bottom: BorderSide(color: QrAppPalette.darkBorder),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        'Status Pesanan',
                        style: TextStyle(
                          color: QrAppPalette.darkTextPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: QrAppPalette.darkSurface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: QrAppPalette.darkBorder),
                      ),
                      child: Text(
                        '${_order.displayOrderNumber} • ${_order.session.tableLabel}',
                        style: const TextStyle(
                          color: QrAppPalette.primaryOrange,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: <Widget>[
                    // Box Estimasi Siap (Atas) berbingkai oranye
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 20,
                      ),
                      decoration: BoxDecoration(
                        color: QrAppPalette.darkSurface,
                        borderRadius: BorderRadius.circular(
                          QrAppPalette.cardRadius,
                        ),
                        border: Border.all(
                          color: QrAppPalette.primaryOrange,
                          width: 1.4,
                        ),
                      ),
                      child: Column(
                        children: <Widget>[
                          const Text(
                            'ESTIMASI PESANAN SIAP',
                            style: TextStyle(
                              color: QrAppPalette.darkTextSecondary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _order.stage == QrOrderStage.ready
                                ? 'Siap Disajikan'
                                : (_order.estimatedWaitMinutes > 0
                                    ? '~${_order.estimatedWaitMinutes} Menit'
                                    : _order.effectiveStageLabel),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: QrAppPalette.primaryOrange,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: isPaid
                                  ? QrAppPalette.statusGreenBg
                                  : QrAppPalette.primaryOrangeSoftBg,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: isPaid
                                    ? QrAppPalette.statusGreenBorder
                                    : QrAppPalette.primaryOrangeBorder,
                              ),
                            ),
                            child: Text(
                              '● ${_order.paymentMethod.paidBadgeLabel(isPaid: isPaid)}',
                              style: TextStyle(
                                color: isPaid
                                    ? QrAppPalette.statusGreen
                                    : QrAppPalette.primaryOrange,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Pelacak Proses (Vertical Progress Tracker — 4 Tahap Real-Time)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: QrAppPalette.darkSurface,
                        borderRadius: BorderRadius.circular(
                          QrAppPalette.cardRadius,
                        ),
                        border: Border.all(color: QrAppPalette.darkBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _StatusTrackerStep(
                            title: isPaid
                                ? (_order.paymentMethod == QrPaymentMethod.qris
                                    ? 'Pembayaran QRIS Terverifikasi Otomatis'
                                    : 'Pembayaran Terverifikasi')
                                : 'Menunggu Pembayaran',
                            subtitle: isPaid
                                ? (_order.paymentMethod == QrPaymentMethod.qris
                                    ? '${_formatTime(_order.createdAt)} • Dana masuk ke rekening toko & otomatis tercatat di POS'
                                    : '${_formatTime(_order.createdAt)} • Pembayaran selesai dikonfirmasi')
                                : 'Menunggu konfirmasi pembayaran pesanan Anda',
                            state: currentStep >= 1
                                ? _StepVisualState.completed
                                : _StepVisualState.activePulsing,
                            pulseAnimation: _pulseController,
                            showConnector: true,
                          ),
                          _StatusTrackerStep(
                            title: _order.isBarOnly
                                ? 'Diterima Area Bar'
                                : 'Diterima Dapur',
                            subtitle: _order.isBarOnly
                                ? 'Pesanan minuman diteruskan langsung ke Barista (tanpa antrean dapur)'
                                : (_order.stationSummary.isNotEmpty
                                    ? 'Diteruskan ke ${_order.stationSummary}'
                                    : 'Tiket pesanan masuk ke antrean dapur'),
                            state: currentStep > 1
                                ? _StepVisualState.completed
                                : (currentStep == 1
                                    ? _StepVisualState.activePulsing
                                    : _StepVisualState.upcoming),
                            pulseAnimation: _pulseController,
                            showConnector: true,
                          ),
                          _StatusTrackerStep(
                            title: _order.isBarOnly
                                ? 'Sedang Disiapkan di Bar'
                                : 'Sedang Dimasak di Dapur',
                            subtitle: _order.isBarOnly
                                ? 'Barista sedang meracik minuman pesanan Anda'
                                : 'Koki sedang menyiapkan makanan pesanan Anda',
                            state: currentStep > 2
                                ? _StepVisualState.completed
                                : (currentStep == 2
                                    ? _StepVisualState.activePulsing
                                    : _StepVisualState.upcoming),
                            pulseAnimation: _pulseController,
                            showConnector: true,
                          ),
                          _StatusTrackerStep(
                            title:
                                'Siap Disajikan ke ${_order.session.tableLabel}',
                            subtitle: currentStep >= 3
                                ? 'Pesanan siap disajikan ke meja Anda'
                                : null,
                            state: currentStep >= 3
                                ? _StepVisualState.completed
                                : _StepVisualState.upcoming,
                            pulseAnimation: _pulseController,
                            showConnector: false,
                          ),
                          if (_order.hasBarItems && !_order.isBarOnly) ...<Widget>[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: QrAppPalette.darkElevated,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: QrAppPalette.darkBorder,
                                ),
                              ),
                              child: const Row(
                                children: <Widget>[
                                  Icon(
                                    Icons.local_cafe_rounded,
                                    size: 14,
                                    color: QrAppPalette.primaryOrange,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Item minuman disiapkan langsung di area Bar, sementara makanan diproses di layar Dapur.',
                                      style: TextStyle(
                                        color: QrAppPalette.darkTextSecondary,
                                        fontSize: 11.5,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Rincian Pesanan (Tanpa Pajak)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: QrAppPalette.darkSurface,
                        borderRadius: BorderRadius.circular(
                          QrAppPalette.cardRadius,
                        ),
                        border: Border.all(color: QrAppPalette.darkBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Text(
                            'RINCIAN PESANAN',
                            style: TextStyle(
                              color: QrAppPalette.darkTextSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: 12),
                          for (var i = 0; i < _order.items.length; i++) ...<Widget>[
                            if (i > 0) const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    '${_order.items[i].quantity}x ${_order.items[i].menu.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: QrAppPalette.darkTextPrimary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  formatRupiah(_order.items[i].lineTotal),
                                  style: const TextStyle(
                                    color: QrAppPalette.darkTextPrimary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Divider(
                              height: 1,
                              color: QrAppPalette.darkBorder,
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              const Text(
                                'Total',
                                style: TextStyle(
                                  color: QrAppPalette.darkTextPrimary,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                formatRupiah(_order.totalAmount),
                                key: const ValueKey<String>(
                                  'status_total_amount',
                                ),
                                style: const TextStyle(
                                  color: QrAppPalette.primaryOrange,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Tombol Bawah: "+ Pesan Menu Tambahan"
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: const BoxDecoration(
                  color: QrAppPalette.darkSurface,
                  border: Border(
                    top: BorderSide(color: QrAppPalette.darkBorder),
                  ),
                ),
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('order_again_button'),
                    onPressed: () => Navigator.of(context).pop(_order),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: QrAppPalette.darkElevated,
                      foregroundColor: QrAppPalette.darkTextPrimary,
                      side: const BorderSide(
                        color: QrAppPalette.darkBorder,
                        width: 1.2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          QrAppPalette.cardRadius,
                        ),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    icon: const Icon(
                      Icons.add_rounded,
                      size: 19,
                      color: QrAppPalette.primaryOrange,
                    ),
                    label: const Text('Pesan Menu Tambahan'),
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

enum _StepVisualState { completed, activePulsing, upcoming }

class _StatusTrackerStep extends StatelessWidget {
  const _StatusTrackerStep({
    required this.title,
    required this.state,
    required this.pulseAnimation,
    required this.showConnector,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final _StepVisualState state;
  final Animation<double> pulseAnimation;
  final bool showConnector;

  @override
  Widget build(BuildContext context) {
    final isCompleted = state == _StepVisualState.completed;
    final isActive = state == _StepVisualState.activePulsing;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 28,
            child: Column(
              children: <Widget>[
                SizedBox(
                  width: 26,
                  height: 26,
                  child: Center(
                    child: isCompleted
                        ? Container(
                            width: 24,
                            height: 24,
                            decoration: const BoxDecoration(
                              color: QrAppPalette.statusGreen,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.check_rounded,
                              size: 15,
                              color: Colors.white,
                            ),
                          )
                        : isActive
                            ? AnimatedBuilder(
                                animation: pulseAnimation,
                                builder: (BuildContext context, _) {
                                  final haloSize =
                                      18.0 + (pulseAnimation.value * 7.0);
                                  return Stack(
                                    alignment: Alignment.center,
                                    children: <Widget>[
                                      Container(
                                        width: haloSize,
                                        height: haloSize,
                                        decoration: BoxDecoration(
                                          color: QrAppPalette.primaryOrange
                                              .withValues(
                                            alpha: 0.28 -
                                                (pulseAnimation.value * 0.14),
                                          ),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      Container(
                                        width: 12,
                                        height: 12,
                                        decoration: const BoxDecoration(
                                          color: QrAppPalette.primaryOrange,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              )
                            : Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: QrAppPalette.darkElevated,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: QrAppPalette.darkBorder,
                                    width: 2,
                                  ),
                                ),
                              ),
                  ),
                ),
                if (showConnector)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: isCompleted
                          ? QrAppPalette.statusGreen
                          : QrAppPalette.darkBorder,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: showConnector ? 18 : 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      color: isCompleted || isActive
                          ? QrAppPalette.darkTextPrimary
                          : QrAppPalette.darkTextSecondary,
                      fontSize: 14,
                      fontWeight:
                          isActive ? FontWeight.w800 : FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        color: QrAppPalette.darkTextSecondary,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
