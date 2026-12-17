import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../theme/qr_theme.dart';

/// Komponen penampil kode **Dynamic QRIS asli** (standar ISO/IEC 18004 via `qr_flutter`)
/// yang terhubung ke rekening toko dan siap dipindai menggunakan m-Banking atau e-Wallet.
class QrisCodeBox extends StatelessWidget {
  const QrisCodeBox({
    super.key,
    this.qrisPayload,
    this.qrisImageUrl,
    this.size = 200,
  });

  final String? qrisPayload;
  final String? qrisImageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final hasUrl = qrisImageUrl != null && qrisImageUrl!.trim().isNotEmpty;
    final hasPayload = qrisPayload != null && qrisPayload!.trim().isNotEmpty;

    if (!hasUrl && !hasPayload) {
      return Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: QrAppPalette.darkElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: QrAppPalette.darkBorder),
        ),
        alignment: Alignment.center,
        child: const Text(
          'Menunggu payload QRIS dari server...',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: QrAppPalette.darkTextSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    Widget buildRealQr() {
      return QrImageView(
        data: qrisPayload!.trim(),
        version: QrVersions.auto,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        padding: EdgeInsets.zero,
        backgroundColor: Colors.white,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Color(0xFF090A0C),
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Color(0xFF090A0C),
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: hasUrl
          ? Image.network(
              qrisImageUrl!.trim(),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => hasPayload
                  ? buildRealQr()
                  : const Center(
                      child: Text(
                        'Gagal memuat gambar QRIS',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Color(0xFF111827),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
            )
          : buildRealQr(),
    );
  }
}
