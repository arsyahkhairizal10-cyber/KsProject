import 'package:flutter/material.dart';

import '../models/qr_models.dart';
import '../theme/qr_theme.dart';

/// Kartu menu horizontal pada katalog pelanggan (`qr_client_web`).
///
/// Menampilkan foto asli menu dari `imageUrl` (dengan placeholder minimalis
/// bersih bila foto belum diunggah), nama menu, badge `HABIS`, kategori &
/// durasi masak, harga Rupiah, serta tombol `+ Tambah` / stepper `[- qty +]`.
class MenuItemCard extends StatelessWidget {
  const MenuItemCard({
    super.key,
    required this.menu,
    required this.quantityInCart,
    required this.onAdd,
    required this.onIncrement,
    required this.onDecrement,
  });

  final QrMenuItem menu;
  final int quantityInCart;
  final VoidCallback onAdd;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;

  @override
  Widget build(BuildContext context) {
    final available = menu.isAvailable;
    final subtitle = menu.categoryPrepSubtitle;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: QrAppPalette.darkSurface,
        borderRadius: BorderRadius.circular(QrAppPalette.cardRadius),
        border: Border.all(
          color: QrAppPalette.darkBorder,
          width: 1.0,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Opacity(
            opacity: available ? 1.0 : 0.42,
            child: _MenuPhotoThumbnail(imageUrl: menu.imageUrl),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Opacity(
                        opacity: available ? 1.0 : 0.55,
                        child: Text(
                          menu.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: QrAppPalette.darkTextPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                    ),
                    if (!available) ...<Widget>[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: QrAppPalette.statusRedBg,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: const Color(0xFF7F1D1D),
                          ),
                        ),
                        child: const Text(
                          'HABIS',
                          style: TextStyle(
                            color: QrAppPalette.statusRedText,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ] else if (menu.balancingBadge.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: menu.loadLevel == 'HIGH'
                              ? const Color(0xFF2B1A0B)
                              : const Color(0xFF11261B),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: menu.loadLevel == 'HIGH'
                                ? const Color(0xFF92400E)
                                : const Color(0xFF166534),
                          ),
                        ),
                        child: Text(
                          menu.balancingBadge,
                          style: TextStyle(
                            color: menu.loadLevel == 'HIGH'
                                ? const Color(0xFFFBBF24)
                                : const Color(0xFF4ADE80),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (subtitle.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3),
                  Opacity(
                    opacity: available ? 1.0 : 0.5,
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: QrAppPalette.darkTextSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Expanded(
                      child: Opacity(
                        opacity: available ? 1.0 : 0.5,
                        child: Text(
                          formatRupiah(menu.price),
                          style: const TextStyle(
                            color: QrAppPalette.darkTextPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                    ),
                    if (!available)
                      Container(
                        height: 32,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: QrAppPalette.darkElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: QrAppPalette.darkBorder),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'Stok Habis',
                          style: TextStyle(
                            color: QrAppPalette.darkTextSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    else if (quantityInCart <= 0)
                      SizedBox(
                        height: 32,
                        child: OutlinedButton(
                          key: ValueKey<String>('add_menu_${menu.id}'),
                          onPressed: onAdd,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: QrAppPalette.darkElevated,
                            foregroundColor: QrAppPalette.darkTextPrimary,
                            side: const BorderSide(
                              color: Color(0xFF3A3F4B),
                              width: 1.0,
                            ),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Text(
                            '+ Tambah',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      )
                    else
                      QrQuantityStepper(
                        menuId: menu.id,
                        quantity: quantityInCart,
                        onDecrement: onDecrement,
                        onIncrement: onIncrement,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Stepper kuantitas netral gelap `[-  qty  +]` (tanpa oranye pada tombol `+`)
/// yang digunakan di Katalog & Keranjang.
class QrQuantityStepper extends StatelessWidget {
  const QrQuantityStepper({
    super.key,
    required this.menuId,
    required this.quantity,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String menuId;
  final int quantity;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: QrAppPalette.darkElevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF3A3F4B),
          width: 1.0,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: ValueKey<String>('dec_menu_$menuId'),
              onTap: onDecrement,
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(7),
              ),
              child: const SizedBox(
                width: 30,
                height: 30,
                child: Icon(
                  Icons.remove_rounded,
                  size: 16,
                  color: QrAppPalette.darkTextSecondary,
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 24),
            child: Text(
              '$quantity',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: QrAppPalette.darkTextPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Material(
            color: const Color(0xFF2D313B),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(7),
            ),
            child: InkWell(
              key: ValueKey<String>('inc_menu_$menuId'),
              onTap: onIncrement,
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(7),
              ),
              child: const SizedBox(
                width: 30,
                height: 30,
                child: Icon(
                  Icons.add_rounded,
                  size: 16,
                  color: QrAppPalette.darkTextPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuPhotoThumbnail extends StatelessWidget {
  const _MenuPhotoThumbnail({this.imageUrl});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    const placeholder = Center(
      child: Icon(
        Icons.restaurant_menu_rounded,
        size: 26,
        color: QrAppPalette.darkTextSecondary,
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          color: QrAppPalette.darkElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: QrAppPalette.darkBorder),
        ),
        child: imageUrl != null && imageUrl!.trim().isNotEmpty
            ? Image.network(
                imageUrl!,
                width: 76,
                height: 76,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => placeholder,
              )
            : placeholder,
      ),
    );
  }
}
