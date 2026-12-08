import 'package:flutter/material.dart';

import '../main.dart';

/// Sidebar navigasi kiri (`Navigation Drawer`) untuk KDS Dapur.
///
/// Header menampilkan Logo KITCHEN SYNCH, judul aplikasi **KDS Dapur**, dan
/// Nama Outlet Aktif. Menu utama disusun menjadi:
/// 1. Papan Antrean KDS
/// 2. Kendali Stok Menu
/// 3. Riwayat Pesanan Selesai
/// 4. Profil Usaha
/// Di bagian bawah terdapat pengaturan Notifikasi Suara, Mode Tampilan, dan
/// tombol Kunci Layar (Ganti Shift PIN).
class KdsNavigationSidebar extends StatelessWidget {
  const KdsNavigationSidebar({
    super.key,
    required this.cafeName,
    required this.storeCode,
    required this.activeTicketsCount,
    this.totalMenusCount = 0,
    required this.outOfStockCount,
    required this.completedOrdersCount,
    required this.soundEnabled,
    required this.onSelectBoard,
    required this.onOpenStockControl,
    required this.onOpenCompletedHistory,
    required this.onOpenCafeProfile,
    required this.onToggleSound,
    required this.onLockShift,
  });

  final String cafeName;
  final String storeCode;
  final int activeTicketsCount;
  final int totalMenusCount;
  final int outOfStockCount;
  final int completedOrdersCount;
  final bool soundEnabled;

  final VoidCallback onSelectBoard;
  final VoidCallback onOpenStockControl;
  final VoidCallback onOpenCompletedHistory;
  final VoidCallback onOpenCafeProfile;
  final VoidCallback onToggleSound;
  final VoidCallback onLockShift;

  static const Color _primaryOrange = Color(0xFFF97316);
  static const String _logoAssetPath = 'assets/images/logo_kitchen_synch.png';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final sidebarBg = isDark ? const Color(0xFF121316) : Colors.white;
    final cardSurface =
        isDark ? const Color(0xFF181A1F) : const Color(0xFFF9FAFB);
    final borderColor = colorScheme.outline;
    final textPrimary = colorScheme.onSurface;
    final textSecondary = colorScheme.onSurfaceVariant;

    return Drawer(
      width: 308,
      backgroundColor: sidebarBg,
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      child: Container(
        decoration: BoxDecoration(
          color: sidebarBg,
          border: Border(
            right: BorderSide(color: borderColor, width: 1.0),
          ),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 1. Header Sidebar: Logo KITCHEN SYNCH, KDS Dapur, Nama Outlet Aktif
              Container(
                padding: const EdgeInsets.fromLTRB(18, 18, 12, 16),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: borderColor),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.asset(
                            _logoAssetPath,
                            key: const ValueKey<String>(
                              'sidebar_brand_logo',
                            ),
                            width: 42,
                            height: 42,
                            fit: BoxFit.contain,
                            errorBuilder: (
                              BuildContext context,
                              Object error,
                              StackTrace? stackTrace,
                            ) {
                              return Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: _primaryOrange,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.soup_kitchen_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                'KITCHEN SYNCH',
                                style: TextStyle(
                                  color: _primaryOrange,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.9,
                                ),
                              ),
                              Text(
                                'KDS Dapur',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: textPrimary,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Tutup menu',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: cardSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.storefront_rounded,
                            size: 16,
                            color: _primaryOrange,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              cafeName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF20232A)
                                  : const Color(0xFFE5E7EB),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              storeCode,
                              style: TextStyle(
                                color: textSecondary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // 2. Daftar Menu Navigasi Utama
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: Text(
                        'MENU UTAMA',
                        style: TextStyle(
                          color: textSecondary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    _SidebarNavItem(
                      icon: Icons.grid_view_rounded,
                      label: 'Papan Antrean KDS',
                      active: true,
                      badgeText: '$activeTicketsCount',
                      onTap: onSelectBoard,
                    ),
                    const SizedBox(height: 4),
                    _SidebarNavItem(
                      icon: Icons.inventory_2_outlined,
                      label: 'Kendali Stok Menu',
                      badgeText: totalMenusCount == 0
                          ? '0'
                          : (outOfStockCount > 0
                              ? '$outOfStockCount Habis'
                              : '$totalMenusCount'),
                      alertBadge: outOfStockCount > 0,
                      onTap: onOpenStockControl,
                    ),
                    const SizedBox(height: 4),
                    _SidebarNavItem(
                      icon: Icons.history_rounded,
                      label: 'Riwayat Pesanan Selesai',
                      badgeText: '$completedOrdersCount',
                      onTap: onOpenCompletedHistory,
                    ),
                    const SizedBox(height: 4),
                    _SidebarNavItem(
                      icon: Icons.storefront_outlined,
                      label: 'Profil Usaha',
                      onTap: onOpenCafeProfile,
                    ),
                  ],
                ),
              ),

              // 3. Pengaturan Cepat di Bagian Bawah Sidebar
              Container(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: borderColor),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Switch Notifikasi Suara
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
                      decoration: BoxDecoration(
                        color: cardSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            soundEnabled
                                ? Icons.volume_up_rounded
                                : Icons.volume_off_rounded,
                            size: 18,
                            color: soundEnabled ? _primaryOrange : textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Notifikasi Suara',
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  soundEnabled ? 'Aktif' : 'Bisu',
                                  style: TextStyle(
                                    color: textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            key: const ValueKey<String>(
                              'sidebar_sound_switch',
                            ),
                            value: soundEnabled,
                            onChanged: (_) => onToggleSound(),
                            thumbColor:
                                WidgetStateProperty.all<Color>(Colors.white),
                            trackColor: WidgetStateProperty.resolveWith<Color>(
                              (Set<WidgetState> states) {
                                if (states.contains(WidgetState.selected)) {
                                  return _primaryOrange;
                                }
                                return isDark
                                    ? const Color(0xFF374151)
                                    : const Color(0xFFD1D5DB);
                              },
                            ),
                            trackOutlineColor: WidgetStateProperty.all<Color>(
                              Colors.transparent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Switch Mode Tampilan (Gelap / Terang)
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
                      decoration: BoxDecoration(
                        color: cardSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: ValueListenableBuilder<ThemeMode>(
                        valueListenable: kdsThemeController,
                        builder: (BuildContext context, ThemeMode mode, _) {
                          final darkOn = mode == ThemeMode.dark;
                          return Row(
                            children: <Widget>[
                              Icon(
                                darkOn
                                    ? Icons.dark_mode_rounded
                                    : Icons.light_mode_rounded,
                                size: 18,
                                color: _primaryOrange,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Mode Tampilan',
                                      style: TextStyle(
                                        color: textPrimary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      darkOn ? 'Gelap' : 'Terang',
                                      style: TextStyle(
                                        color: textSecondary,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                key: const ValueKey<String>(
                                  'sidebar_theme_switch',
                                ),
                                value: darkOn,
                                onChanged: (bool value) {
                                  kdsThemeController.setDarkMode(value);
                                },
                                thumbColor:
                                    WidgetStateProperty.all<Color>(Colors.white),
                                trackColor: WidgetStateProperty.resolveWith<Color>(
                                  (Set<WidgetState> states) {
                                    if (states.contains(WidgetState.selected)) {
                                      return _primaryOrange;
                                    }
                                    return isDark
                                        ? const Color(0xFF374151)
                                        : const Color(0xFFD1D5DB);
                                  },
                                ),
                                trackOutlineColor:
                                    WidgetStateProperty.all<Color>(
                                  Colors.transparent,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Tombol Kunci Layar (Ganti Shift PIN)
                    SizedBox(
                      height: 40,
                      child: OutlinedButton.icon(
                        onPressed: onLockShift,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: cardSurface,
                          foregroundColor: textPrimary,
                          side: BorderSide(color: borderColor),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        icon: const Icon(
                          Icons.lock_outline_rounded,
                          size: 16,
                          color: _primaryOrange,
                        ),
                        label: const Text('Kunci Layar (Ganti Shift PIN)'),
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

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.badgeText,
    this.active = false,
    this.alertBadge = false,
  });

  final IconData icon;
  final String label;
  final String? badgeText;
  final bool active;
  final bool alertBadge;
  final VoidCallback onTap;

  static const Color _primaryOrange = Color(0xFFF97316);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final bgColor = active
        ? (isDark ? const Color(0xFF1F1915) : const Color(0xFFFFF7ED))
        : Colors.transparent;
    final borderColor = active
        ? (isDark ? const Color(0xFF431407) : const Color(0xFFFED7AA))
        : Colors.transparent;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 18,
                color: active ? _primaryOrange : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? _primaryOrange : colorScheme.onSurface,
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w700,
                  ),
                ),
              ),
              if (badgeText != null) ...<Widget>[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: alertBadge
                        ? const Color(0xFF7F1D1D)
                        : (active
                            ? _primaryOrange
                            : colorScheme.surfaceContainerHighest),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    badgeText!,
                    style: TextStyle(
                      color: alertBadge
                          ? const Color(0xFFFCA5A5)
                          : (active
                              ? Colors.white
                              : colorScheme.onSurfaceVariant),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
