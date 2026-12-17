import 'dart:async';

import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../services/qr_order_service.dart';
import '../theme/qr_theme.dart';
import '../widgets/qris_code_box.dart';
import '../widgets/slide_to_confirm.dart';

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
  Timer? _autoPollTimer;
  bool _hasPopped = false;
  late int _remainingSeconds;

  void _completeIfPaid(QrSubmittedOrder updated) {
    if (!mounted || _hasPopped || !updated.isPaid) return;
    _hasPopped = true;
    _autoPollTimer?.cancel();
    _expiryTimer?.cancel();
    Navigator.of(context).pop(updated);
  }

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
            _completeIfPaid(updated);
          } else {
            setState(() {});
          }
        }
      },
    );

    // Polling otomatis setiap 3 detik agar ketika dana QRIS masuk ke rekening toko
    // melalui webhook bank/payment gateway, layar langsung lanjut otomatis tanpa tunggu kasir.
    if (widget.orderService.enableNetwork) {
      _autoPollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
        if (!mounted || _hasPopped || _isChecking) return;
        final refreshed = await widget.orderService.refreshOrderStatus(_order);
        if (!mounted || _hasPopped) return;
        if (refreshed.isPaid) {
          _order = refreshed;
          _completeIfPaid(refreshed);
        }
      });
    }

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
    _autoPollTimer?.cancel();
    super.dispose();
  }

  String get _formattedCountdown {
    final mm = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Future<void> _confirmOrCheckPayment() async {
    if (_isChecking || _hasPopped) return;
    setState(() {
      _isChecking = true;
    });

    final isQris = _order.paymentMethod == QrPaymentMethod.qris;
    final refreshed = isQris
        ? await widget.orderService.verifyQrisSettlement(_order)
        : await widget.orderService.refreshOrderStatus(_order);
    if (!mounted) return;

    setState(() {
      _order = refreshed;
      _isChecking = false;
    });

    if (refreshed.isPaid) {
      _completeIfPaid(refreshed);
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: QrAppPalette.darkSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: QrAppPalette.primaryOrange),
            ),
            content: Text(
              isQris
                  ? 'Dana QRIS belum terdeteksi masuk ke rekening toko. Silakan selesaikan pembayaran lalu geser kembali.'
                  : 'Pembayaran tunai belum dikonfirmasi kasir. Tunjukkan kode tagihan di kasir.',
              style: const TextStyle(
                color: QrAppPalette.darkTextPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
    }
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
                          // Info Rekening Toko yang Terhubung ke QRIS
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: QrAppPalette.statusGreenBg,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: QrAppPalette.statusGreenBorder,
                              ),
                            ),
                            child: Column(
                              children: <Widget>[
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: <Widget>[
                                    Icon(
                                      Icons.verified_user_rounded,
                                      size: 14,
                                      color: QrAppPalette.statusGreen,
                                    ),
                                    SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'TERHUBUNG LANGSUNG KE REKENING TOKO',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: QrAppPalette.statusGreen,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _order.effectiveMerchantBank.displaySummary(
                                    _order.session.outletName,
                                  ),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: QrAppPalette.darkTextPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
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
                            size: 204,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _order.isBarOnly
                                ? 'Pindai QRIS dengan m-Banking/e-Wallet Anda — nominal ${formatRupiah(_order.totalAmount)} otomatis terisi. Begitu dana masuk, pesanan langsung muncul di POS Kasir & disiapkan di Bar.'
                                : 'Pindai QRIS dengan m-Banking/e-Wallet Anda — nominal ${formatRupiah(_order.totalAmount)} otomatis terisi. Begitu dana masuk, pesanan langsung muncul di POS Kasir & otomatis diteruskan ke Dapur.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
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

              // Slide-to-Confirm Bawah (pengganti button konfirmasi pembayaran)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: const BoxDecoration(
                  color: QrAppPalette.darkSurface,
                  border: Border(
                    top: BorderSide(color: QrAppPalette.darkBorder),
                  ),
                ),
                child: QrSlideToConfirm(
                  key: const ValueKey<String>('confirm_payment_button'),
                  enabled: !_isChecking,
                  isLoading: _isChecking,
                  resetAfterConfirm: true,
                  label: isQris
                      ? 'Geser Konfirmasi Bayar QRIS'
                      : 'Geser Cek Status Pembayaran',
                  confirmedLabel: 'Memverifikasi Pembayaran...',
                  onConfirmed: _confirmOrCheckPayment,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
