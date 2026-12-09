import 'package:flutter/material.dart';

/// Matriks QR Code hitam-putih tajam di kotak putih bersih untuk layar
/// **Manajemen Meja & Generator QR**.
class PosQrBox extends StatelessWidget {
  const PosQrBox({
    super.key,
    required this.payload,
    this.size = 132,
  });

  final String payload;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
      ),
      child: CustomPaint(
        painter: _PosQrPainter(payload: payload),
      ),
    );
  }
}

class _PosQrPainter extends CustomPainter {
  _PosQrPainter({required this.payload});

  final String payload;

  static const int _grid = 17;

  bool _isFinder(int r, int c, int topR, int leftC) {
    final dr = r - topR;
    final dc = c - leftC;
    if (dr < 0 || dr > 4 || dc < 0 || dc > 4) return false;
    if (dr == 0 || dr == 4 || dc == 0 || dc == 4) return true;
    return dr == 2 && dc == 2;
  }

  bool _inFinderZone(int r, int c) {
    if (r <= 5 && c <= 5) return true;
    if (r <= 5 && c >= _grid - 6) return true;
    if (r >= _grid - 6 && c <= 5) return true;
    return false;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / _grid;
    final paint = Paint()
      ..color = const Color(0xFF090A0C)
      ..style = PaintingStyle.fill;

    var seed = 2166136261;
    for (final unit in payload.codeUnits) {
      seed ^= unit;
      seed = (seed * 16777619) & 0x7FFFFFFF;
    }

    for (var r = 0; r < _grid; r++) {
      for (var c = 0; c < _grid; c++) {
        var draw = false;
        if (_inFinderZone(r, c)) {
          draw = _isFinder(r, c, 0, 0) ||
              _isFinder(r, c, 0, _grid - 5) ||
              _isFinder(r, c, _grid - 5, 0);
        } else {
          final hash = ((seed ^ (r * 131 + c * 977)) * 1103515245) & 0x7FFFFFFF;
          draw = (hash % 11) < 5;
        }
        if (draw) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell + 0.3, cell + 0.3),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PosQrPainter oldDelegate) =>
      oldDelegate.payload != payload;
}
