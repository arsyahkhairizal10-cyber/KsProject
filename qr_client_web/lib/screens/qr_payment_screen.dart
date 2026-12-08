import 'dart:async';

import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../services/qr_order_service.dart';
import '../theme/qr_theme.dart';
import '../widgets/qris_code_box.dart';

/// Gerbang pembayaran (*Pay-First Gate*) untuk pesanan dine-in pelanggan.
///
/// Menyediakan pilihan **QRIS Instan** (kode QR pembayaran + status verifikasi)
/// dan **Bayar Tunai di Kasir** (nomor tagihan + kode pindai kasir).
class QrPaymentScreen extends StatefulWidget {
  const QrPaymentScreen({
    super.key,
    required this.session,
    required this.cartItems,
    required this.orderService,
  });

  final QrTableSession session;
  final List<QrCartItem> cartItems;
  final QrOrderService orderService;

  @override
  State<QrPaymentScreen> createState() => _QrPaymentScreenState();
}

class _QrPaymentScreenState extends State<QrPaymentScreen> {
  static const Color _primaryOrange = Color(0xFFF97316);

  QrPaymentMethod _selectedMethod = QrPaymentMethod.qris;
  late final String _invoiceNumber;
  bool _isSubmitting = false;

  Timer? _expiryTimer;
  int _remainingSeconds = 900; // 15:00 batas waktu QRIS

  @override
  void initState() {
    super.initState();
    _invoiceNumber = widget.orderService.generateInvoiceNumber(
      widget.session.storeCode,
      widget.session.tableLabel,
    );
    _expiryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_remainingSeconds > 0) {
        setState(() {
          _remainingSeconds--;
        });
      }
    });
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    super.dispose();
  }

  String get _formattedCountdown {
    final mm = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_remainingSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  Future<void> _confirmPayment() async {
    if (_isSubmitting) return;
    setState(() {
      _isSubmitting = true;
    });

    final submitted = await widget.orderService.submitPaidOrder(
      session: widget.session,
      items: widget.cartItems,
      paymentMethod: _selectedMethod,
      preGeneratedInvoice: _invoiceNumber,
    );

    if (!mounted) return;
    Navigator.of(context).pop(submitted);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final subtotal = widget.cartItems.fold<int>(
      0,
      (int sum, QrCartItem item) => sum + item.lineTotal,
    );
    final taxAmount = (subtotal * 0.10).round();
    final totalAmount = subtotal + taxAmount;
    final waitMinutes =
        widget.orderService.calculateOrderWaitMinutes(widget.cartItems);

    return QrMobileViewport(
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          shape: Border(bottom: BorderSide(color: colorScheme.outline)),
          leading: IconButton(
            tooltip: 'Kembali',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Pembayaran Pesanan',
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${widget.session.outletName} • ${widget.session.tableBadge}',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
                    // Ringkasan Tagihan
                    Container(
                      padding: const EdgeInsets.all(14),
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
                              Expanded(
                                child: Text(
                                  'Total Pembayaran',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: colorScheme.onSurfaceVariant,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Est. Masak ~$waitMinutes mnt',
                                style: const TextStyle(
                                  color: _primaryOrange,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            formatRupiah(totalAmount),
                            style: TextStyle(
                              color: colorScheme.onSurface,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Termasuk Subtotal ${formatRupiah(subtotal)} + PB1 10% (${formatRupiah(taxAmount)})',
                            style: TextStyle(
                              color: colorScheme.onSurfaceVariant,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    Text(
                      'PILIH METODE PEMBAYARAN',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Pilihan Metode Pembayaran
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _MethodChoiceCard(
                            key: const ValueKey<String>('method_qris'),
                            icon: Icons.qr_code_scanner_rounded,
                            title: 'QRIS Instan',
                            subtitle: 'E-Wallet & M-Banking',
                            selected:
                                _selectedMethod == QrPaymentMethod.qris,
                            onTap: () => setState(
                              () => _selectedMethod = QrPaymentMethod.qris,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _MethodChoiceCard(
                            key: const ValueKey<String>('method_cashier'),
                            icon: Icons.point_of_sale_rounded,
                            title: 'Bayar Tunai di Kasir',
                            subtitle: 'Pindai di POS Kasir',
                            selected:
                                _selectedMethod == QrPaymentMethod.cashier,
                            onTap: () => setState(
                              () => _selectedMethod = QrPaymentMethod.cashier,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Konten instruksi pembayaran sesuai pilihan
                    if (_selectedMethod == QrPaymentMethod.qris)
                      _buildQrisPanel(context, totalAmount: totalAmount)
                    else
                      _buildCashierPanel(context, totalAmount: totalAmount),
                  ],
                ),
              ),

              // Tombol Konfirmasi Bawah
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
                    key: const ValueKey<String>('confirm_payment_button'),
                    onPressed: _isSubmitting ? null : _confirmPayment,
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
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(Colors.white),
                            ),
                          )
                        : const Icon(
                            Icons.verified_outlined,
                            size: 19,
                          ),
                    label: Text(
                      _selectedMethod == QrPaymentMethod.qris
                          ? 'Konfirmasi Pembayaran QRIS'
                          : 'Konfirmasi Nomor Tagihan Kasir',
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

  Widget _buildQrisPanel(BuildContext context, {required int totalAmount}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colorScheme.outline),
      ),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Expanded(
                child: Text(
                  'QRIS • Pembayaran Nasional',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colorScheme.onSurface,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: colorScheme.outline),
                ),
                child: Text(
                  'Berlaku $_formattedCountdown',
                  style: const TextStyle(
                    color: _primaryOrange,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              '${widget.session.outletName.toUpperCase()} • ${widget.session.storeCode}',
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 16),
          QrisCodeBox(
            payload:
                'QRIS|${widget.session.storeCode}|$_invoiceNumber|$totalAmount',
            size: 192,
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: colorScheme.outline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: _primaryOrange,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    'Status: Menunggu Verifikasi Pembayaran QRIS',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Pindai kode QRIS di atas melalui aplikasi m-banking atau dompet digital Anda, lalu tekan tombol konfirmasi di bawah.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCashierPanel(BuildContext context, {required int totalAmount}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colorScheme.outline),
      ),
      child: Column(
        children: <Widget>[
          Text(
            'Nomor Tagihan Kasir',
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _primaryOrange),
            ),
            child: SelectableText(
              _invoiceNumber,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(height: 14),
          QrisCodeBox(
            payload: 'POS_CASHIER|$_invoiceNumber|$totalAmount',
            size: 164,
          ),
          const SizedBox(height: 12),
          Text(
            'Tunjukkan Nomor Tagihan atau kode QR di atas kepada petugas kasir untuk menyelesaikan pembayaran tunai sebesar ${formatRupiah(totalAmount)}.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _MethodChoiceCard extends StatelessWidget {
  const _MethodChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  static const Color _primaryOrange = Color(0xFFF97316);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? _primaryOrange : colorScheme.outline,
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Icon(
                    icon,
                    size: 20,
                    color: selected
                        ? _primaryOrange
                        : colorScheme.onSurfaceVariant,
                  ),
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 17,
                    color: selected ? _primaryOrange : colorScheme.outline,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colorScheme.onSurface,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
