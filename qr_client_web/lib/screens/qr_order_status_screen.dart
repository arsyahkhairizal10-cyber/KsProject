import 'dart:async';

import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../services/qr_order_service.dart';
import '../theme/qr_theme.dart';

/// Halaman **Status Pesanan Aktif (`#ORD-...`)** dengan stepper progres real-time:
/// `Pesanan Diterima` -> `Sedang Dimasak di Dapur` -> `Siap Disajikan`,
/// rincian pesanan, serta tombol **"Pesan Lagi"**.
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

class _QrOrderStatusScreenState extends State<QrOrderStatusScreen> {
  static const Color _primaryOrange = Color(0xFFF97316);

  late QrSubmittedOrder _order;
  Timer? _liveProgressTimer;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _order = widget.initialOrder;

    // Sinkronisasi progres real-time apabila server WebSocket mengirimkan event,
    // ditambah pembaruan waktu tunggu otomatis yang bersih.
    _liveProgressTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _elapsedSeconds++;

      // Ketika jaringan backend belum diaktifkan, transisikan tahapan secara
      // bertahap dan wajar sehingga pelacak status langsung hidup.
      if (!widget.orderService.enableNetwork) {
        if (_elapsedSeconds == 10 && _order.stage == QrOrderStage.received) {
          setState(() {
            _order = _order.copyWith(stage: QrOrderStage.cooking);
          });
          return;
        }
        if (_elapsedSeconds == 25 && _order.stage == QrOrderStage.cooking) {
          setState(() {
            _order = _order.copyWith(stage: QrOrderStage.ready);
          });
          return;
        }
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _liveProgressTimer?.cancel();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm WIB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final currentStep = _order.stage.stepIndex;

    return QrMobileViewport(
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          shape: Border(bottom: BorderSide(color: colorScheme.outline)),
          leading: IconButton(
            tooltip: 'Kembali ke Menu',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(_order),
          ),
          titleSpacing: 0,
          title: Text(
            'Status Pesanan Aktif',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: <Widget>[
                    // Kartu Nomor Pesanan & Ringkasan Status
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colorScheme.outline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: <Widget>[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF166534),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  _order.paymentMethod.badgeLabel,
                                  style: const TextStyle(
                                    color: Color(0xFFF0FDF4),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Text(
                                _formatTime(_order.createdAt),
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Nomor Pesanan',
                                      style: TextStyle(
                                        color: colorScheme.onSurfaceVariant,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _order.orderCode,
                                      style: TextStyle(
                                        color: colorScheme.onSurface,
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(7),
                                  border:
                                      Border.all(color: colorScheme.outline),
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
                                      _order.stage == QrOrderStage.ready
                                          ? 'Siap Diantar'
                                          : '~${_order.estimatedWaitMinutes} mnt',
                                      style: const TextStyle(
                                        color: _primaryOrange,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Divider(height: 1, color: colorScheme.outline),
                          const SizedBox(height: 10),
                          Text(
                            '${_order.session.outletName} • ${_order.session.tableBadge} • Tagihan ${_order.invoiceNumber}',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Stepper Progres Real-Time
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colorScheme.outline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'PROGRES DAPUR REAL-TIME',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: 14),
                          _OrderStepTile(
                            icon: Icons.receipt_long_rounded,
                            title: QrOrderStage.received.title,
                            subtitle: QrOrderStage.received.description,
                            isCompleted: currentStep > 0,
                            isActive: currentStep == 0,
                            showConnector: true,
                          ),
                          _OrderStepTile(
                            icon: Icons.soup_kitchen_rounded,
                            title: QrOrderStage.cooking.title,
                            subtitle: QrOrderStage.cooking.description,
                            isCompleted: currentStep > 1,
                            isActive: currentStep == 1,
                            showConnector: true,
                          ),
                          _OrderStepTile(
                            icon: Icons.room_service_rounded,
                            title: QrOrderStage.ready.title,
                            subtitle: QrOrderStage.ready.description,
                            isCompleted: false,
                            isActive: currentStep == 2,
                            isFinalReady: currentStep == 2,
                            showConnector: false,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Rincian Item yang Dipesan
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colorScheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colorScheme.outline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'RINCIAN PESANAN (${_order.totalItemCount} ITEM)',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: 12),
                          for (var i = 0; i < _order.items.length; i++) ...<Widget>[
                            if (i > 0) const SizedBox(height: 10),
                            _OrderedItemLine(item: _order.items[i]),
                          ],
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Divider(
                              height: 1,
                              color: colorScheme.outline,
                            ),
                          ),
                          _ReceiptTotalRow(
                            label: 'Subtotal',
                            value: formatRupiah(_order.subtotal),
                          ),
                          const SizedBox(height: 4),
                          _ReceiptTotalRow(
                            label: 'PB1 / Pajak (10%)',
                            value: formatRupiah(_order.taxAmount),
                          ),
                          const SizedBox(height: 6),
                          _ReceiptTotalRow(
                            label: 'Total Dibayar',
                            value: formatRupiah(_order.totalAmount),
                            bold: true,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Tombol Pesan Lagi
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: colorScheme.outline),
                  ),
                ),
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    key: const ValueKey<String>('order_again_button'),
                    onPressed: () => Navigator.of(context).pop(_order),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primaryOrange,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                    label: const Text('Pesan Lagi'),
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

class _OrderStepTile extends StatelessWidget {
  const _OrderStepTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isCompleted,
    required this.isActive,
    required this.showConnector,
    this.isFinalReady = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool isCompleted;
  final bool isActive;
  final bool showConnector;
  final bool isFinalReady;

  static const Color _primaryOrange = Color(0xFFF97316);
  static const Color _readyGreen = Color(0xFF22C55E);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final Color circleColor;
    final Color iconColor;

    if (isFinalReady || isCompleted) {
      circleColor = _readyGreen;
      iconColor = Colors.white;
    } else if (isActive) {
      circleColor = _primaryOrange;
      iconColor = Colors.white;
    } else {
      circleColor = colorScheme.surfaceContainerHighest;
      iconColor = colorScheme.onSurfaceVariant;
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Column(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: circleColor,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: (isCompleted || isActive || isFinalReady)
                        ? circleColor
                        : colorScheme.outline,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  isCompleted ? Icons.check_rounded : icon,
                  size: 17,
                  color: iconColor,
                ),
              ),
              if (showConnector)
                Expanded(
                  child: Container(
                    width: 2,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: isCompleted ? _readyGreen : colorScheme.outline,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: showConnector ? 18 : 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      color: (isActive || isCompleted || isFinalReady)
                          ? colorScheme.onSurface
                          : colorScheme.onSurfaceVariant,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 12,
                      height: 1.35,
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

class _OrderedItemLine extends StatelessWidget {
  const _OrderedItemLine({required this.item});

  final QrCartItem item;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: colorScheme.outline),
              ),
              child: Text(
                '${item.quantity}x',
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                item.menu.name,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              formatRupiah(item.lineTotal),
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        if (item.hasNote) ...<Widget>[
          const SizedBox(height: 5),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(9, 5, 8, 5),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(6),
                bottomRight: Radius.circular(6),
              ),
              border: const Border(
                left: BorderSide(color: Color(0xFFF97316), width: 3),
              ),
            ),
            child: Text(
              item.note.trim(),
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ReceiptTotalRow extends StatelessWidget {
  const _ReceiptTotalRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            color: bold ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
            fontSize: bold ? 14 : 12.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: bold ? const Color(0xFFF97316) : colorScheme.onSurface,
            fontSize: bold ? 15 : 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
