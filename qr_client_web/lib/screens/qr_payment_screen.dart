import 'dart:async';

import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../services/qr_order_service.dart';
import '../theme/qr_theme.dart';
import '../widgets/qris_code_box.dart';

/// **LAYAR 3: PEMBAYARAN QRIS / TAGIHAN KASIR (`KITCHEN SYNCH — Pembayaran`)**
///
/// Menampilkan data pesanan nyata dari `POST /api/public/orders` (`order_number`,
/// `totalAmount`, payload QRIS dinamis atau kode tagihan kasir) serta mendengarkan
/// event Socket.IO `order:status_updated` pada room `tenant_${tenantId}_order_${orderId}`.
class QrPaymentScreen extends StatefulWidget {
  const QrPaymentScreen({
    super.key,
    required this.order,
    required this.orderService,
  });

  final QrSubmittedOrder order;
  final QrOrderService orderService;

  @override
  State<QrPaymentScreen> createState() => _QrPaymentScreenState();
}

class _QrPaymentScreenState extends State<QrPaymentScreen> {
  late QrSubmittedOrder _order;
  bool _isChecking = false;

  StreamSubscription<QrOrderStatusEvent>? _statusSub;
  Timer? _expiryTimer;
  late int _remainingSeconds;

  @override
  void initState() {
    super.initState();
    _order = widget.order;
    _remainingSeconds = widget.order.expiresInSeconds;

    widget.orderService.joinOrderRoom(
      tenantId: _order.session.tenantId,
      orderId: _order.orderId,
    );

    _statusSub = widget.orderService.onOrderStatusUpdated.listen(
      (QrOrderStatusEvent event) {
        if (!mounted) return;
        if (event.orderId == _order.orderId ||
            event.orderNumber == _order.orderNumber) {
          final updated = _order.copyWith(
            stage: event.stage,
            estimatedWaitMinutes:
                event.estimatedWaitMinutes ?? _order.estimatedWaitMinutes,
          );
          _order = updated;
          if (updated.isPaid) {
            Navigator.of(context).pop(updated);
          } else {
            setState(() {});
          }
        }
      },
    );

    if (_remainingSeconds > 0) {
      _expiryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_remainingSeconds > 0) {
          setState(() {
            _remainingSeconds--;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _expiryTimer?.cancel();
    super.dispose();
  }

  String get _formattedCountdown {
    final mm = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Future<void> _checkPaymentStatus() async {
    if (_isChecking) return;
    setState(() {
      _isChecking = true;
    });

    final refreshed = await widget.orderService.refreshOrderStatus(_order);
    if (!mounted) return;

    setState(() {
      _order = refreshed;
      _isChecking = false;
    });

    Navigator.of(context).pop(refreshed);
  }

  @override
  Widget build(BuildContext context) {
    final isQris = _order.paymentMethod == QrPaymentMethod.qris;

    return QrMobileViewport(
      child: Scaffold(
        backgroundColor: QrAppPalette.darkCanvas,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(8, 10, 16, 10),
                decoration: const BoxDecoration(
                  color: QrAppPalette.darkCanvas,
                  border: Border(
                    bottom: BorderSide(color: QrAppPalette.darkBorder),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    IconButton(
                      tooltip: 'Kembali',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: QrAppPalette.darkTextPrimary,
                        size: 21,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        isQris ? 'Pembayaran QRIS' : 'Pembayaran di Kasir',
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
                    if (_remainingSeconds > 0) ...<Widget>[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: QrAppPalette.primaryOrangeSoftBg,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: QrAppPalette.primaryOrange,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(
                              Icons.timer_outlined,
                              size: 13.5,
                              color: QrAppPalette.primaryOrange,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Berlaku $_formattedCountdown',
                              style: const TextStyle(
                                color: QrAppPalette.primaryOrange,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Kontainer Tengah (#181A1F dengan border #2A2D35)
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                    decoration: BoxDecoration(
                      color: QrAppPalette.darkSurface,
                      borderRadius: BorderRadius.circular(
                        QrAppPalette.cardRadius,
                      ),
                      border: Border.all(color: QrAppPalette.darkBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          '${_order.session.outletName} • ${_order.session.tableLabel}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: QrAppPalette.darkTextSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: QrAppPalette.darkElevated,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: QrAppPalette.darkBorder),
                          ),
                          child: Text(
                            _order.displayOrderNumber,
                            style: const TextStyle(
                              color: QrAppPalette.primaryOrange,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Total Tagihan',
                          style: TextStyle(
                            color: QrAppPalette.darkTextSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          formatRupiah(_order.totalAmount),
                          key: const ValueKey<String>('payment_total_amount'),
                          style: const TextStyle(
                            color: QrAppPalette.darkTextPrimary,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 14),

                        if (isQris) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'QRIS',
                              style: TextStyle(
                                color: Color(0xFF111827),
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.4,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          QrisCodeBox(
                            key: const ValueKey<String>('qris_matrix_box'),
                            qrisPayload: _order.qrisPayload,
                            qrisImageUrl: _order.qrisImageUrl,
                            size: 200,
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'Pindai kode QRIS menggunakan aplikasi m-Banking atau e-Wallet Anda. Tiket otomatis masuk ke layar dapur setelah pembayaran terverifikasi.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: QrAppPalette.darkTextSecondary,
                              fontSize: 12.5,
                              height: 1.45,
                            ),
                          ),
                        ] else ...<Widget>[
                          const Text(
                            'Kode Tagihan Kasir',
                            style: TextStyle(
                              color: QrAppPalette.darkTextSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: QrAppPalette.darkElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: QrAppPalette.primaryOrange,
                              ),
                            ),
                            child: SelectableText(
                              _order.invoiceNumber,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: QrAppPalette.darkTextPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Tunjukkan kode tagihan ${_order.invoiceNumber} kepada petugas kasir untuk konfirmasi pembayaran sebesar ${formatRupiah(_order.totalAmount)}.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: QrAppPalette.darkTextSecondary,
                              fontSize: 12.5,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // Tombol Bawah: Cek Status Pembayaran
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
                  child: ElevatedButton(
                    key: const ValueKey<String>('confirm_payment_button'),
                    onPressed: _isChecking ? null : _checkPaymentStatus,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: QrAppPalette.primaryOrange,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          QrAppPalette.cardRadius,
                        ),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    child: _isChecking
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Text('Cek Status Pembayaran'),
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
