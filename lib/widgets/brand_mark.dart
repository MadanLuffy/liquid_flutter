import 'package:flutter/material.dart';

class BrandMark extends StatelessWidget {
  final double size;

  const BrandMark({super.key, this.size = 30});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF3B82F6), // Blue 500
            Color(0xFF4F46E5), // Indigo 600
            Color(0xFF7C3AED), // Purple 600
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2563EB).withValues(alpha: 0.35),
            blurRadius: size * 0.3,
            offset: Offset(0, size * 0.1),
          ),
        ],
      ),
      child: Center(
        child: CustomPaint(
          size: Size(size * 0.58, size * 0.68),
          painter: _BrandMarkPainter(),
        ),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // White folded page
    final pagePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final path = Path();
    final r = 2.0;
    final fold = size.width * 0.35;

    path.moveTo(r, 0);
    path.lineTo(size.width - fold, 0);
    path.lineTo(size.width, fold);
    path.lineTo(size.width, size.height - r);
    path.arcToPoint(Offset(size.width - r, size.height), radius: Radius.circular(r));
    path.lineTo(r, size.height);
    path.arcToPoint(Offset(0, size.height - r), radius: Radius.circular(r));
    path.lineTo(0, r);
    path.arcToPoint(Offset(r, 0), radius: Radius.circular(r));
    path.close();

    canvas.drawPath(path, pagePaint);

    // Fold corner
    final foldPaint = Paint()..color = const Color(0xFFC7D2FE);
    final foldPath = Path()
      ..moveTo(size.width - fold, 0)
      ..lineTo(size.width - fold, fold)
      ..lineTo(size.width, fold)
      ..close();
    canvas.drawPath(foldPath, foldPaint);

    // Top text line
    final linePaint = Paint()
      ..color = const Color(0xFF6366F1).withValues(alpha: 0.5)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.2, size.height * 0.32, size.width * 0.38, 2.0),
        const Radius.circular(1),
      ),
      linePaint,
    );

    // Center Yellow Highlight bar (Briefly signature mark)
    final highlightPaint = Paint()
      ..color = const Color(0xFFFACC15) // Bright Yellow
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.18, size.height * 0.48, size.width * 0.64, 3.2),
        const Radius.circular(1.6),
      ),
      highlightPaint,
    );

    // Bottom text line
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * 0.2, size.height * 0.68, size.width * 0.5, 2.0),
        const Radius.circular(1),
      ),
      linePaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
