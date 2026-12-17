import 'package:flutter/material.dart';

import '../models/pos_models.dart';
import '../theme/pos_theme.dart';

/// Vertical Icon Rail kiri (`72px`) persis desain Figma KITCHEN SYNCH POS & Admin.
class PosIconRail extends StatelessWidget {
  const PosIconRail({
    super.key,
    required this.activeTab,
    required this.onSelectTab,
    required this.pendingQrCount,
    this.onTapSettings,
  });

  final PosNavTab activeTab;
  final ValueChanged<PosNavTab> onSelectTab;
  final int pendingQrCount;
  final VoidCallback? onTapSettings;

  static const String _logoAssetPath = 'assets/images/logo_usaha.png';

  IconData _iconFor(PosNavTab tab) {
    switch (tab) {
      case PosNavTab.cashier:
        return Icons.point_of_sale_rounded;
      case PosNavTab.qrVerification:
        return Icons.qr_code_scanner_rounded;
      case PosNavTab.menuAndStation:
        return Icons.restaurant_menu_rounded;
      case PosNavTab.tableAndQr:
        return Icons.table_restaurant_rounded;
      case PosNavTab.dailyReport:
        return Icons.bar_chart_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      decoration: const BoxDecoration(
        color: PosPalette.railBg,
        border: Border(right: BorderSide(color: PosPalette.border)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        children: <Widget>[
          // Logo Usaha (fallback ke ikon default jika logo_usaha.png belum dimasukkan)
          ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Image.asset(
              _logoAssetPath,
              key: const ValueKey<String>('pos_rail_brand_logo'),
              width: 44,
              height: 44,
              fit: BoxFit.contain,
              errorBuilder: (
                BuildContext context,
                Object error,
                StackTrace? stackTrace,
              ) {
                return Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: PosPalette.orange,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.restaurant_rounded,
                    color: Color(0xFF0B0C0E),
                    size: 22,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 18),

          // 5 Primary Icon Buttons
          ...PosNavTab.values.map((PosNavTab tab) {
            final selected = tab == activeTab;
            final showBadge =
                tab == PosNavTab.qrVerification && pendingQrCount > 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Tooltip(
                message: tab.tooltip,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Material(
                      color: selected ? PosPalette.orange : PosPalette.surface,
                      borderRadius: BorderRadius.circular(11),
                      child: InkWell(
                        key: ValueKey<String>('pos_nav_${tab.name}'),
                        onTap: () => onSelectTab(tab),
                        borderRadius: BorderRadius.circular(11),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: selected
                                  ? PosPalette.orange
                                  : PosPalette.border,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            _iconFor(tab),
                            size: 20,
                            color: selected
                                ? const Color(0xFF0B0C0E)
                                : PosPalette.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    if (showBadge)
                      Positioned(
                        top: -5,
                        right: -5,
                        child: Container(
                          width: 19,
                          height: 19,
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF0B0C0E)
                                : PosPalette.orange,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: PosPalette.railBg,
                              width: 1.5,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '$pendingQrCount',
                            style: TextStyle(
                              color: selected
                                  ? PosPalette.orange
                                  : const Color(0xFF0B0C0E),
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          }),

          const Spacer(),

          // Bottom Settings Icon Button
          _BottomRailButton(
            icon: Icons.settings_outlined,
            tooltip: 'Pengaturan Outlet',
            onTap: onTapSettings,
          ),
        ],
      ),
    );
  }
}

class _BottomRailButton extends StatelessWidget {
  const _BottomRailButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: PosPalette.surface,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: PosPalette.border),
            ),
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: 18,
              color: PosPalette.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
