import 'package:flutter/material.dart';

/// Komponen visual matriks kode QR pembayaran QRIS / referensi tagihan kasir
/// yang digambar secara deterministik dan tajam tanpa membutuhkan aset gambar eksternal.
class QrisCodeBox extends StatelessWidget {
  const QrisCodeBox({
    super.key,
    required this.payload,
    this.size = 188,
  });

  final String payload;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: CustomPaint(
        painter: _DeterministicQrPainter(payload: payload),
      ),
    );
  }
}

class _DeterministicQrPainter extends CustomPainter {
  _DeterministicQrPainter({required this.payload});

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
      ..color = const Color(0xFF111827)
      ..style = PaintingStyle.fill;
    final orangePaint = Paint()
      ..color = const Color(0xFFF97316)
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
        } else if (r >= 10 && r <= 14 && c >= 10 && c <= 14) {
          // Emblem tengah kecil khas QRIS modern
          final isCenterBorder = r == 10 || r == 14 || c == 10 || c == 14;
          final isCenterCore = r == 12 && c == 12;
          if (isCenterCore) {
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(c * cell, r * cell, cell, cell),
                const Radius.circular(1.5),
              ),
              orangePaint,
            );
            continue;
          }
          draw = !isCenterBorder && (r == 12 || c == 12);
        } else {
          final hash = ((seed ^ (r * 131 + c * 977)) * 1103515245) & 0x7FFFFFFF;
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
  bool shouldRepaint(covariant _DeterministicQrPainter oldDelegate) {
    return oldDelegate.payload != payload;
  }
}
