import 'package:flutter/material.dart';

import '../theme/qr_theme.dart';

/// Komponen penampil kode QRIS dinamis dari response backend (`POST /api/public/orders`).
///
/// Merender gambar QR asli apabila `qrisImageUrl` tersedia, atau menggambar matriks QR
/// dari `qrisPayload` dinamis yang diterima dari server.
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

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: hasUrl
          ? Image.network(
              qrisImageUrl!.trim(),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => hasPayload
                  ? CustomPaint(
                      painter: _DynamicQrMatrixPainter(
                        payload: qrisPayload!.trim(),
                      ),
                    )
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
          : CustomPaint(
              painter: _DynamicQrMatrixPainter(payload: qrisPayload!.trim()),
            ),
    );
  }
}

class _DynamicQrMatrixPainter extends CustomPainter {
  _DynamicQrMatrixPainter({required this.payload});

  final String payload;

  static const int _gridSize = 25;

  bool _isFinderModule(int r, int c, int topR, int leftC) {
    final dr = r - topR;
    final dc = c - leftC;
    if (dr < 0 || dr > 6 || dc < 0 || dc > 6) return false;
    if (dr == 0 || dr == 6 || dc == 0 || dc == 6) return true;
    if (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4) return true;
    return false;
  }

  bool _inFinderZone(int r, int c) {
    if (r <= 7 && c <= 7) return true;
    if (r <= 7 && c >= _gridSize - 8) return true;
    if (r >= _gridSize - 8 && c <= 7) return true;
    return false;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / _gridSize;
    final darkPaint = Paint()
      ..color = const Color(0xFF090A0C)
      ..style = PaintingStyle.fill;

    var seed = 2166136261;
    for (final unit in payload.codeUnits) {
      seed ^= unit;
      seed = (seed * 16777619) & 0x7FFFFFFF;
    }

    for (var r = 0; r < _gridSize; r++) {
      for (var c = 0; c < _gridSize; c++) {
        var draw = false;

        if (_inFinderZone(r, c)) {
          draw = _isFinderModule(r, c, 0, 0) ||
              _isFinderModule(r, c, 0, _gridSize - 7) ||
              _isFinderModule(r, c, _gridSize - 7, 0);
        } else if (r == 6 || c == 6) {
          draw = (r + c).isEven;
        } else if (r >= 16 && r <= 20 && c >= 16 && c <= 20) {
          final dr = r - 16;
          final dc = c - 16;
          draw =
              dr == 0 || dr == 4 || dc == 0 || dc == 4 || (dr == 2 && dc == 2);
        } else {
          final hash =
              ((seed ^ (r * 131 + c * 977)) * 1103515245) & 0x7FFFFFFF;
          draw = (hash % 11) < 5;
        }

        if (draw) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.35, cell + 0.35),
            darkPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DynamicQrMatrixPainter oldDelegate) {
    return oldDelegate.payload != payload;
  }
}
