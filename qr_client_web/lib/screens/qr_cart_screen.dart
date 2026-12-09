import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../services/qr_order_service.dart';
import '../theme/qr_theme.dart';
import '../widgets/menu_item_card.dart';

/// **LAYAR 2: KERANJANG & KONFIRMASI (`KITCHEN SYNCH — Keranjang Pesanan`)**
///
/// Input `Nama Pemesan` dimulai dari string kosong `""` dengan validasi wajib isi.
/// Saat menekan `Lanjut ke Pembayaran`, pesanan langsung dikirim ke
/// `POST /api/public/orders` (tanpa pajak PB1/PPN) untuk mendapatkan `order_id`,
/// `order_number`, estimasi waktu Balancing Engine, dan payload QRIS / tagihan kasir.
class QrCartScreen extends StatefulWidget {
  const QrCartScreen({
    super.key,
    required this.session,
    required this.initialItems,
    required this.initialCustomerName,
    required this.orderService,
    required this.onQuantityChanged,
    required this.onNoteChanged,
  });

  final QrTableSession session;
  final List<QrCartItem> initialItems;
  final String initialCustomerName;
  final QrOrderService orderService;
  final void Function(String menuId, int nextQuantity) onQuantityChanged;
  final void Function(String menuId, String note) onNoteChanged;

  @override
  State<QrCartScreen> createState() => _QrCartScreenState();
}

class _QrCartScreenState extends State<QrCartScreen> {
  late List<QrCartItem> _items;
  late final TextEditingController _nameController;
  QrPaymentMethod _selectedMethod = QrPaymentMethod.qris;
  String? _nameError;
  bool _isSubmittingOrder = false;

  @override
  void initState() {
    super.initState();
    _items = List<QrCartItem>.from(widget.initialItems);
    _nameController = TextEditingController(text: widget.initialCustomerName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  int get _totalAmount => _items.fold<int>(
        0,
        (int sum, QrCartItem item) => sum + item.lineTotal,
      );

  void _changeQty(QrCartItem item, int nextQty) {
    if (_isSubmittingOrder) return;
    widget.onQuantityChanged(item.menu.id, nextQty);
    setState(() {
      if (nextQty <= 0) {
        _items.removeWhere((QrCartItem e) => e.menu.id == item.menu.id);
      } else {
        _items = _items
            .map(
              (QrCartItem e) =>
                  e.menu.id == item.menu.id ? e.copyWith(quantity: nextQty) : e,
            )
            .toList();
      }
    });

    if (_items.isEmpty && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _editNote(QrCartItem item) async {
    if (_isSubmittingOrder) return;
    final controller = TextEditingController(text: item.note);
    final updated = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: QrAppPalette.darkSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
            side: const BorderSide(color: QrAppPalette.darkBorder),
          ),
          title: Text(
            'Catatan • ${item.menu.name}',
            style: const TextStyle(
              color: QrAppPalette.darkTextPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: const TextStyle(
              color: QrAppPalette.darkTextPrimary,
              fontSize: 13.5,
            ),
            decoration: InputDecoration(
              hintText: 'Tulis catatan khusus untuk dapur...',
              hintStyle: const TextStyle(
                color: QrAppPalette.darkTextSecondary,
                fontSize: 12.5,
              ),
              filled: true,
              fillColor: QrAppPalette.darkCanvas,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: QrAppPalette.darkBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: QrAppPalette.darkBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(
                  color: QrAppPalette.primaryOrange,
                  width: 1.4,
                ),
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text(
                'Batal',
                style: TextStyle(color: QrAppPalette.darkTextSecondary),
              ),
            ),
            ElevatedButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              style: ElevatedButton.styleFrom(
                backgroundColor: QrAppPalette.primaryOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text(
                'Simpan',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (updated == null || !mounted) return;
    widget.onNoteChanged(item.menu.id, updated);
    setState(() {
      _items = _items
          .map(
            (QrCartItem e) =>
                e.menu.id == item.menu.id ? e.copyWith(note: updated) : e,
          )
          .toList();
    });
  }

  Future<void> _submitAndProceedToPayment() async {
    if (_items.isEmpty || _isSubmittingOrder) return;

    final customerName = _nameController.text.trim();
    if (customerName.isEmpty) {
      setState(() {
        _nameError = 'Nama pemesan wajib diisi.';
      });
      return;
    }

    setState(() {
      _nameError = null;
      _isSubmittingOrder = true;
    });

    try {
      final createdOrder = await widget.orderService.createOrder(
        session: widget.session,
        customerName: customerName,
        items: _items,
        paymentMethod: _selectedMethod,
      );
      if (!mounted) return;
      Navigator.of(context).pop(createdOrder);
    } on QrOrderException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmittingOrder = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: QrAppPalette.statusRedBg,
            behavior: SnackBarBehavior.floating,
            content: Text(
              e.message,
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
    final waitMinutes = widget.orderService.calculateOrderWaitMinutes(_items);
    final stationSummary = widget.orderService.summarizeStations(_items);

    return QrMobileViewport(
      child: Scaffold(
        backgroundColor: QrAppPalette.darkCanvas,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Header: ← Keranjang Pesanan | badge meja aktif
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
                      onPressed: _isSubmittingOrder
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: QrAppPalette.darkTextPrimary,
                        size: 21,
                      ),
                    ),
                    const Expanded(
                      child: Text(
                        'Keranjang Pesanan',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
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
                      child: Text(
                        widget.session.tableBadge,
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
                    // Input Nama Pemesan (wajib diisi, default kosong "")
                    const Text(
                      'Nama Pemesan',
                      style: TextStyle(
                        color: QrAppPalette.darkTextSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey<String>('customer_name_input'),
                      controller: _nameController,
                      enabled: !_isSubmittingOrder,
                      onChanged: (_) {
                        if (_nameError != null) {
                          setState(() => _nameError = null);
                        }
                      },
                      style: const TextStyle(
                        color: QrAppPalette.darkTextPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Masukkan nama Anda...',
                        hintStyle: const TextStyle(
                          color: QrAppPalette.darkTextSecondary,
                          fontSize: 13.5,
                        ),
                        errorText: _nameError,
                        errorStyle: const TextStyle(
                          color: QrAppPalette.statusRedText,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                        filled: true,
                        fillColor: QrAppPalette.darkSurface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 13,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            QrAppPalette.cardRadius,
                          ),
                          borderSide: const BorderSide(
                            color: QrAppPalette.darkBorder,
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            QrAppPalette.cardRadius,
                          ),
                          borderSide: const BorderSide(
                            color: QrAppPalette.darkBorder,
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            QrAppPalette.cardRadius,
                          ),
                          borderSide: const BorderSide(
                            color: QrAppPalette.primaryOrange,
                            width: 1.4,
                          ),
                        ),
                        errorBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(
                            QrAppPalette.cardRadius,
                          ),
                          borderSide: const BorderSide(
                            color: QrAppPalette.statusRedText,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Bagian MENU DIPILIH
                    const Text(
                      'MENU DIPILIH',
                      style: TextStyle(
                        color: QrAppPalette.darkTextSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (var i = 0; i < _items.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(height: 10),
                      _CartSelectedItemCard(
                        item: _items[i],
                        onEditNote: () => _editNote(_items[i]),
                        onDecrement: () =>
                            _changeQty(_items[i], _items[i].quantity - 1),
                        onIncrement: () =>
                            _changeQty(_items[i], _items[i].quantity + 1),
                      ),
                    ],

                    if (waitMinutes > 0 || stationSummary.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 16),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          QrAppPalette.cardRadius,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: QrAppPalette.darkSurface,
                            borderRadius: BorderRadius.circular(
                              QrAppPalette.cardRadius,
                            ),
                            border: Border.all(color: QrAppPalette.darkBorder),
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: const BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: QrAppPalette.primaryOrange,
                                  width: 3.5,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    const Expanded(
                                      child: Text(
                                        'Estimasi Waktu Penyajian',
                                        style: TextStyle(
                                          color: QrAppPalette.darkTextPrimary,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (waitMinutes > 0) ...<Widget>[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              QrAppPalette.primaryOrangeSoftBg,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                            color: QrAppPalette.primaryOrange,
                                          ),
                                        ),
                                        child: Text(
                                          '~$waitMinutes Menit',
                                          style: const TextStyle(
                                            color: QrAppPalette.primaryOrange,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                if (stationSummary.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Dihitung otomatis berdasarkan antrean stasiun $stationSummary saat ini.',
                                    style: const TextStyle(
                                      color: QrAppPalette.darkTextSecondary,
                                      fontSize: 12,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),

                    // Bagian METODE PEMBAYARAN
                    const Text(
                      'METODE PEMBAYARAN',
                      style: TextStyle(
                        color: QrAppPalette.darkTextSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 10),

                    _PaymentMethodOptionCard(
                      key: const ValueKey<String>('payment_option_qris'),
                      icon: Icons.qr_code_2_rounded,
                      title: QrPaymentMethod.qris.title,
                      subtitle: QrPaymentMethod.qris.subtitle,
                      selected: _selectedMethod == QrPaymentMethod.qris,
                      onTap: _isSubmittingOrder
                          ? () {}
                          : () => setState(
                                () => _selectedMethod = QrPaymentMethod.qris,
                              ),
                    ),
                    const SizedBox(height: 10),
                    _PaymentMethodOptionCard(
                      key: const ValueKey<String>('payment_option_cashier'),
                      icon: Icons.point_of_sale_rounded,
                      title: QrPaymentMethod.cashier.title,
                      subtitle: QrPaymentMethod.cashier.subtitle,
                      selected: _selectedMethod == QrPaymentMethod.cashier,
                      onTap: _isSubmittingOrder
                          ? () {}
                          : () => setState(
                                () => _selectedMethod = QrPaymentMethod.cashier,
                              ),
                    ),
                  ],
                ),
              ),

              // Footer Bawah: Total Pembayaran murni tanpa pajak + Tombol Lanjut
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                decoration: const BoxDecoration(
                  color: QrAppPalette.darkSurface,
                  border: Border(
                    top: BorderSide(color: QrAppPalette.darkBorder),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        const Text(
                          'Total Pembayaran',
                          style: TextStyle(
                            color: QrAppPalette.darkTextSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          formatRupiah(_totalAmount),
                          key: const ValueKey<String>('cart_total_amount'),
                          style: const TextStyle(
                            color: QrAppPalette.darkTextPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 50,
                      child: ElevatedButton(
                        key: const ValueKey<String>(
                          'proceed_to_payment_button',
                        ),
                        onPressed: _isSubmittingOrder
                            ? null
                            : _submitAndProceedToPayment,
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
                        child: _isSubmittingOrder
                            ? const SizedBox(
                                width: 19,
                                height: 19,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : const Text('Lanjut ke Pembayaran'),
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
  }
}

class _CartSelectedItemCard extends StatelessWidget {
  const _CartSelectedItemCard({
    required this.item,
    required this.onEditNote,
    required this.onDecrement,
    required this.onIncrement,
  });

  final QrCartItem item;
  final VoidCallback onEditNote;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: QrAppPalette.darkSurface,
        borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
        border: Border.all(color: QrAppPalette.darkBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${item.quantity}x ${item.menu.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: QrAppPalette.darkTextPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatRupiah(item.lineTotal),
                style: const TextStyle(
                  color: QrAppPalette.darkTextPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: Material(
                  color: QrAppPalette.darkElevated,
                  borderRadius: BorderRadius.circular(7),
                  child: InkWell(
                    key: ValueKey<String>('edit_note_${item.menu.id}'),
                    onTap: onEditNote,
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: QrAppPalette.darkBorder),
                      ),
                      child: Text(
                        item.hasNote
                            ? '✎ Catatan: ${item.note.trim()}'
                            : '✎ Tambah catatan...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: item.hasNote
                              ? QrAppPalette.darkTextPrimary
                              : QrAppPalette.darkTextSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              QrQuantityStepper(
                menuId: 'cart_${item.menu.id}',
                quantity: item.quantity,
                onDecrement: onDecrement,
                onIncrement: onIncrement,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PaymentMethodOptionCard extends StatelessWidget {
  const _PaymentMethodOptionCard({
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

  @override
  Widget build(BuildContext context) {
    return Material(
      color: QrAppPalette.darkSurface,
      borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
            border: Border.all(
              color: selected
                  ? QrAppPalette.primaryOrange
                  : QrAppPalette.darkBorder,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: selected
                      ? QrAppPalette.primaryOrangeSoftBg
                      : QrAppPalette.darkElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected
                        ? QrAppPalette.primaryOrangeBorder
                        : QrAppPalette.darkBorder,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: 21,
                  color: selected
                      ? QrAppPalette.primaryOrange
                      : QrAppPalette.darkTextSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        color: QrAppPalette.darkTextPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: QrAppPalette.darkTextSecondary,
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 20,
                color: selected
                    ? QrAppPalette.primaryOrange
                    : QrAppPalette.darkBorder,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
