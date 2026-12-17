import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Widget **QR Code Asli Standar ISO/IEC 18004 (Scannable)**
/// menggunakan `qr_flutter` — dapat dipindai langsung oleh kamera HP,
/// aplikasi m-Banking, e-Wallet, maupun pemindai QR meja.
class PosQrBox extends StatelessWidget {
  const PosQrBox({
    super.key,
    required this.payload,
    this.size = 148,
  });

  final String payload;
  final double size;

  @override
  Widget build(BuildContext context) {
    final safeData = payload.trim().isEmpty ? 'KITCHEN-SYNCH' : payload.trim();
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: QrImageView(
        data: safeData,
        version: QrVersions.auto,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        padding: EdgeInsets.zero,
        eyeStyle: const QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: Color(0xFF0B0C0E),
        ),
        dataModuleStyle: const QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: Color(0xFF0B0C0E),
        ),
      ),
    );
  }
}
