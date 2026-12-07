import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

/// 100% offline vector QR Code widget rendered on a high-contrast white quiet zone
/// so any iPhone or Android camera can scan instantly on both light and dark themes.
class OfflineQrCode extends StatelessWidget {
  final String data;
  final double size;
  final int errorCorrectLevel;

  const OfflineQrCode({
    super.key,
    required this.data,
    this.size = 176,
    this.errorCorrectLevel = QrErrorCorrectLevel.M,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = data.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();

    QrImage? qrImage;
    try {
      final qrCode = QrCode.fromData(
        data: trimmed,
        errorCorrectLevel: errorCorrectLevel,
      );
      qrImage = QrImage(qrCode);
    } catch (_) {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(18),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          size: Size.square(size),
          painter: _QrPainter(qrImage),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage qrImage;

  const _QrPainter(this.qrImage);

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0) return;

    final paint = Paint()
      ..color = const Color(0xFF0F172A)
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    final moduleSize = size.width / count;
    // Slight 0.35px bleed eliminates sub-pixel hairline seams on web CanvasKit
    final drawSize = moduleSize + 0.35;

    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (qrImage.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH(
              col * moduleSize,
              row * moduleSize,
              drawSize,
              drawSize,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.qrImage != qrImage;
}
