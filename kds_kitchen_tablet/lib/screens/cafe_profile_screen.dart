import 'package:flutter/material.dart';

/// Halaman penuh **Profil Usaha** outlet yang tertaut ke tablet KDS.
///
/// Menampilkan informasi outlet dalam kartu rapi dan tombol
/// **Keluar Akun Outlet (Logout)** yang menghapus tautan outlet.
class CafeProfileScreen extends StatelessWidget {
  const CafeProfileScreen({
    super.key,
    required this.cafeName,
    required this.storeCode,
    required this.cafeEmail,
    required this.cafeAddress,
    required this.activeStationLabel,
    required this.onLogoutConfirmed,
  });

  final String cafeName;
  final String storeCode;
  final String cafeEmail;
  final String cafeAddress;
  final String activeStationLabel;

  /// Dipanggil setelah pengguna mengonfirmasi logout.
  final Future<void> Function() onLogoutConfirmed;

  static const Color _primaryOrange = Color(0xFFF97316);

  Future<void> _confirmLogout(BuildContext context) async {
    final colorScheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colorScheme.outline),
          ),
          title: Text(
            'Keluar Akun Outlet?',
            style: TextStyle(
              color: colorScheme.onSurface,
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          content: Text(
            'Tautan perangkat dengan $cafeName ($storeCode) akan dihapus. Anda perlu melakukan aktivasi outlet ulang untuk menggunakan KDS.',
            style: TextStyle(
              color: colorScheme.onSurfaceVariant,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                'Batal',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF991B1B),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text(
                'Ya, Keluar Outlet',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await onLogoutConfirmed();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: colorScheme.outline)),
        leading: IconButton(
          tooltip: 'Kembali ke Papan KDS',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Row(
          children: <Widget>[
            const Icon(
              Icons.storefront_rounded,
              color: _primaryOrange,
              size: 20,
            ),
            const SizedBox(width: 8),
            Text(
              'Profil Usaha',
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Kartu identitas outlet
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colorScheme.outline),
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: _primaryOrange,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.storefront_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              cafeName,
                              style: TextStyle(
                                color: colorScheme.onSurface,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: <Widget>[
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF22C55E),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Perangkat KDS tertaut • $storeCode',
                                  style: TextStyle(
                                    color: colorScheme.onSurfaceVariant,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 8),
                  child: Text(
                    'INFORMASI OUTLET',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colorScheme.outline),
                  ),
                  child: Column(
                    children: <Widget>[
                      _InfoRow(
                        icon: Icons.store_mall_directory_outlined,
                        label: 'Nama Kafe / Outlet',
                        value: cafeName.isEmpty ? '-' : cafeName,
                      ),
                      Divider(height: 1, color: colorScheme.outline),
                      _InfoRow(
                        icon: Icons.qr_code_2_rounded,
                        label: 'Kode Toko',
                        value: storeCode.isEmpty ? '-' : storeCode,
                      ),
                      Divider(height: 1, color: colorScheme.outline),
                      _InfoRow(
                        icon: Icons.email_outlined,
                        label: 'Email Terdaftar',
                        value: cafeEmail.isEmpty ? '-' : cafeEmail,
                      ),
                      Divider(height: 1, color: colorScheme.outline),
                      _InfoRow(
                        icon: Icons.location_on_outlined,
                        label: 'Alamat Outlet',
                        value: cafeAddress.isEmpty ? '-' : cafeAddress,
                      ),
                      Divider(height: 1, color: colorScheme.outline),
                      _InfoRow(
                        icon: Icons.restaurant_rounded,
                        label: 'Stasiun Dapur Aktif',
                        value: activeStationLabel,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: () => _confirmLogout(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF991B1B),
                      foregroundColor: const Color(0xFFFEF2F2),
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Keluar Akun Outlet (Logout)'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Logout akan menghapus tautan outlet dari tablet ini dan kembali ke layar aktivasi outlet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: const Color(0xFFF97316)),
          const SizedBox(width: 12),
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
