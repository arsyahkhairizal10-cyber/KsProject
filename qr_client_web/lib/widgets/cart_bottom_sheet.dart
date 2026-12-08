import 'package:flutter/material.dart';

import '../models/qr_models.dart';

/// Bottom sheet Keranjang Pesanan Dine-In dengan pengatur porsi,
/// input catatan khusus per item, serta rincian Subtotal, PB1 (10%),
/// Total Pembayaran, dan Total Estimasi Waktu Tunggu.
class CartBottomSheet extends StatefulWidget {
  const CartBottomSheet({
    super.key,
    required this.session,
    required this.initialItems,
    required this.calculateWaitMinutes,
    required this.onQuantityChanged,
    required this.onNoteChanged,
    required this.onClearCart,
    required this.onProceedToPayment,
  });

  final QrTableSession session;
  final List<QrCartItem> initialItems;
  final int Function(List<QrCartItem> items) calculateWaitMinutes;
  final void Function(String menuId, int nextQuantity) onQuantityChanged;
  final void Function(String menuId, String note) onNoteChanged;
  final VoidCallback onClearCart;
  final VoidCallback onProceedToPayment;

  @override
  State<CartBottomSheet> createState() => _CartBottomSheetState();
}

class _CartBottomSheetState extends State<CartBottomSheet> {
  static const Color _primaryOrange = Color(0xFFF97316);

  late List<QrCartItem> _items;
  final Map<String, TextEditingController> _noteControllers =
      <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _items = List<QrCartItem>.from(widget.initialItems);
    for (final item in _items) {
      _noteControllers[item.menu.id] = TextEditingController(text: item.note);
    }
  }

  @override
  void dispose() {
    for (final ctrl in _noteControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _updateQty(QrCartItem target, int nextQty) {
    widget.onQuantityChanged(target.menu.id, nextQty);
    setState(() {
      if (nextQty <= 0) {
        _items = _items
            .where((QrCartItem i) => i.menu.id != target.menu.id)
            .toList();
        _noteControllers.remove(target.menu.id)?.dispose();
      } else {
        _items = _items
            .map(
              (QrCartItem i) => i.menu.id == target.menu.id
                  ? i.copyWith(quantity: nextQty)
                  : i,
            )
            .toList();
      }
    });

    if (_items.isEmpty && mounted) {
      Navigator.of(context).pop();
    }
  }

  void _updateNote(QrCartItem target, String note) {
    widget.onNoteChanged(target.menu.id, note);
    setState(() {
      _items = _items
          .map(
            (QrCartItem i) =>
                i.menu.id == target.menu.id ? i.copyWith(note: note) : i,
          )
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final screenHeight = MediaQuery.of(context).size.height;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final subtotal = _items.fold<int>(
      0,
      (int sum, QrCartItem item) => sum + item.lineTotal,
    );
    final taxAmount = (subtotal * 0.10).round();
    final totalAmount = subtotal + taxAmount;
    final totalWaitMinutes = widget.calculateWaitMinutes(_items);

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 480,
          maxHeight: screenHeight * 0.90,
        ),
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Container(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(16)),
              border: Border(
                top: BorderSide(color: colorScheme.outline),
                left: BorderSide(color: colorScheme.outline),
                right: BorderSide(color: colorScheme.outline),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Handle bar kecil
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(top: 10, bottom: 6),
                      decoration: BoxDecoration(
                        color: colorScheme.outline,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),

                  // Header Keranjang
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 8, 10),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'Keranjang Pesanan',
                                style: TextStyle(
                                  color: colorScheme.onSurface,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${widget.session.outletName} • ${widget.session.tableBadge}',
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            widget.onClearCart();
                            Navigator.of(context).pop();
                          },
                          child: const Text(
                            'Kosongkan',
                            style: TextStyle(
                              color: Color(0xFFEF4444),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Tutup keranjang',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: colorScheme.outline),

                  // Daftar item keranjang + catatan khusus
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(16),
                      itemCount: _items.length,
                      separatorBuilder: (BuildContext context, int index) =>
                          const SizedBox(height: 12),
                      itemBuilder: (BuildContext context, int index) {
                        final item = _items[index];
                        final ctrl = _noteControllers.putIfAbsent(
                          item.menu.id,
                          () => TextEditingController(text: item.note),
                        );

                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colorScheme.outline),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          item.menu.name,
                                          style: TextStyle(
                                            color: colorScheme.onSurface,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${formatRupiah(item.menu.price)} / porsi',
                                          style: TextStyle(
                                            color: colorScheme.onSurfaceVariant,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    formatRupiah(item.lineTotal),
                                    style: TextStyle(
                                      color: colorScheme.onSurface,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: <Widget>[
                                  Expanded(
                                    child: TextField(
                                      key: ValueKey<String>(
                                        'cart_note_${item.menu.id}',
                                      ),
                                      controller: ctrl,
                                      onChanged: (String v) =>
                                          _updateNote(item, v),
                                      style: TextStyle(
                                        color: colorScheme.onSurface,
                                        fontSize: 12,
                                      ),
                                      decoration: InputDecoration(
                                        hintText:
                                            'Catatan khusus (cth: Sambal dipisah)',
                                        hintStyle: TextStyle(
                                          color: colorScheme.onSurfaceVariant,
                                          fontSize: 11.5,
                                        ),
                                        prefixIcon: const Icon(
                                          Icons.edit_note_rounded,
                                          size: 17,
                                          color: _primaryOrange,
                                        ),
                                        prefixIconConstraints:
                                            const BoxConstraints(
                                          minWidth: 34,
                                          minHeight: 32,
                                        ),
                                        filled: true,
                                        fillColor: colorScheme.surface,
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 8,
                                        ),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(7),
                                          borderSide: BorderSide(
                                            color: colorScheme.outline,
                                          ),
                                        ),
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(7),
                                          borderSide: BorderSide(
                                            color: item.hasNote
                                                ? _primaryOrange
                                                : colorScheme.outline,
                                          ),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(7),
                                          borderSide: const BorderSide(
                                            color: _primaryOrange,
                                            width: 1.4,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Container(
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: colorScheme.surface,
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: colorScheme.outline,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: <Widget>[
                                        InkWell(
                                          onTap: () => _updateQty(
                                            item,
                                            item.quantity - 1,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: SizedBox(
                                            width: 30,
                                            height: 32,
                                            child: Icon(
                                              item.quantity == 1
                                                  ? Icons.delete_outline_rounded
                                                  : Icons.remove_rounded,
                                              size: 16,
                                              color: item.quantity == 1
                                                  ? const Color(0xFFEF4444)
                                                  : colorScheme.onSurface,
                                            ),
                                          ),
                                        ),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minWidth: 24,
                                          ),
                                          child: Text(
                                            '${item.quantity}',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: colorScheme.onSurface,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        InkWell(
                                          onTap: () => _updateQty(
                                            item,
                                            item.quantity + 1,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: const SizedBox(
                                            width: 30,
                                            height: 32,
                                            child: Icon(
                                              Icons.add_rounded,
                                              size: 16,
                                              color: _primaryOrange,
                                            ),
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
                      },
                    ),
                  ),

                  // Rincian biaya & estimasi waktu tunggu
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    decoration: BoxDecoration(
                      color: colorScheme.surface,
                      border: Border(
                        top: BorderSide(color: colorScheme.outline),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(color: colorScheme.outline),
                          ),
                          child: Row(
                            children: <Widget>[
                              const Icon(
                                Icons.schedule_rounded,
                                size: 15,
                                color: _primaryOrange,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  'Total Estimasi Waktu Tunggu Dapur',
                                  style: TextStyle(
                                    color: colorScheme.onSurfaceVariant,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '~$totalWaitMinutes mnt',
                                style: const TextStyle(
                                  color: _primaryOrange,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        _SummaryLine(
                          label: 'Subtotal',
                          value: formatRupiah(subtotal),
                        ),
                        const SizedBox(height: 4),
                        _SummaryLine(
                          label: 'PB1 / Pajak Restoran (10%)',
                          value: formatRupiah(taxAmount),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Divider(
                            height: 1,
                            color: colorScheme.outline,
                          ),
                        ),
                        _SummaryLine(
                          label: 'Total Pembayaran',
                          value: formatRupiah(totalAmount),
                          emphasize: true,
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 46,
                          child: ElevatedButton.icon(
                            key: const ValueKey<String>(
                              'proceed_payment_button',
                            ),
                            onPressed: () {
                              Navigator.of(context).pop();
                              widget.onProceedToPayment();
                            },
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
                            icon: const Icon(Icons.payment_rounded, size: 18),
                            label: Text(
                              'Lanjut ke Pembayaran • ${formatRupiah(totalAmount)}',
                            ),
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
      ),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: emphasize
                  ? colorScheme.onSurface
                  : colorScheme.onSurfaceVariant,
              fontSize: emphasize ? 14 : 12.5,
              fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            color: emphasize ? const Color(0xFFF97316) : colorScheme.onSurface,
            fontSize: emphasize ? 15.5 : 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
