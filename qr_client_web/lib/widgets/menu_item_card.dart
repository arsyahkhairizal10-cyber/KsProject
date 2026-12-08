import 'package:flutter/material.dart';

import '../models/qr_models.dart';

/// Kartu menu pelanggan berdesain *flat & crisp* (Orange, Black, & Grey tanpa glow).
///
/// Menampilkan ikon visual hidangan, nama menu, deskripsi singkat, harga Rupiah,
/// estimasi masak, label `HABIS` saat stok kosong, serta tombol `+ Tambah` atau
/// stepper `- 1 +` saat sudah berada di keranjang.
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

  static const Color _primaryOrange = Color(0xFFF97316);

  IconData _resolveMenuIcon() {
    switch (menu.iconType) {
      case 'poultry':
        return Icons.dinner_dining_rounded;
      case 'grill':
        return Icons.outdoor_grill_rounded;
      case 'wok':
        return Icons.ramen_dining_rounded;
      case 'soup':
        return Icons.soup_kitchen_rounded;
      case 'snack':
        return Icons.tapas_rounded;
      case 'coffee':
        return Icons.coffee_rounded;
      case 'tea':
        return Icons.emoji_food_beverage_rounded;
      case 'juice':
        return Icons.local_bar_rounded;
      default:
        return Icons.restaurant_menu_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final available = menu.isAvailable;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: quantityInCart > 0 && available
              ? _primaryOrange
              : colorScheme.outline,
          width: 1.0,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Visual ikon hidangan
          Opacity(
            opacity: available ? 1.0 : 0.45,
            child: Stack(
              children: <Widget>[
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: colorScheme.outline),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    _resolveMenuIcon(),
                    size: 30,
                    color: available
                        ? _primaryOrange
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                Positioned(
                  bottom: 4,
                  left: 4,
                  right: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xCC0B0C0E)
                          : const Color(0xE6FFFFFF),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '~${menu.prepMinutes} mnt',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),

          // Detail menu + aksi keranjang
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Opacity(
                        opacity: available ? 1.0 : 0.52,
                        child: Text(
                          menu.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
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
                          color: isDark
                              ? const Color(0xFF7F1D1D)
                              : const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          'HABIS',
                          style: TextStyle(
                            color: isDark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFF991B1B),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Opacity(
                  opacity: available ? 1.0 : 0.48,
                  child: Text(
                    menu.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Expanded(
                      child: Opacity(
                        opacity: available ? 1.0 : 0.5,
                        child: Text(
                          formatRupiah(menu.price),
                          style: TextStyle(
                            color: colorScheme.onSurface,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    if (!available)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: colorScheme.outline),
                        ),
                        child: Text(
                          'Stok Habis',
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    else if (quantityInCart <= 0)
                      SizedBox(
                        height: 33,
                        child: ElevatedButton.icon(
                          key: ValueKey<String>('add_menu_${menu.id}'),
                          onPressed: onAdd,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _primaryOrange,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shadowColor: Colors.transparent,
                            padding: const EdgeInsets.symmetric(horizontal: 11),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text(
                            'Tambah',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        height: 33,
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: _primaryOrange),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _StepperIconButton(
                              key: ValueKey<String>('dec_menu_${menu.id}'),
                              icon: Icons.remove_rounded,
                              onTap: onDecrement,
                            ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(minWidth: 26),
                              child: Text(
                                '$quantityInCart',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: colorScheme.onSurface,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            _StepperIconButton(
                              key: ValueKey<String>('inc_menu_${menu.id}'),
                              icon: Icons.add_rounded,
                              onTap: onIncrement,
                              accent: true,
                            ),
                          ],
                        ),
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

class _StepperIconButton extends StatelessWidget {
  const _StepperIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.accent = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 31,
        height: 31,
        child: Icon(
          icon,
          size: 16,
          color: accent ? const Color(0xFFF97316) : colorScheme.onSurface,
        ),
      ),
    );
  }
}
