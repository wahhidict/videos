import 'package:flutter/material.dart';

/// WASEL brand mark: a delivery pin with tableware and speed lines.
class WaselLogoMark extends StatelessWidget {
  const WaselLogoMark({super.key, this.size = 48});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _WaselMarkPainter()),
      );
}

class _WaselMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 100;
    final sy = size.height / 100;
    canvas.save();
    canvas.scale(sx, sy);
    final orange = Paint()
      ..color = const Color(0xFFF1592A)
      ..style = PaintingStyle.fill;
    final white = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    final pin = Path()
      ..moveTo(55, 2)
      ..cubicTo(32, 2, 15, 18, 15, 40)
      ..cubicTo(15, 56, 27, 70, 50, 98)
      ..cubicTo(73, 70, 95, 55, 95, 37)
      ..cubicTo(95, 17, 78, 2, 55, 2)
      ..close();
    canvas.drawPath(pin, orange);

    final streak = Paint()
      ..color = const Color(0xFFF1592A)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(2, 22), const Offset(18, 22), streak);
    canvas.drawLine(const Offset(0, 38), const Offset(13, 38), streak);
    canvas.drawLine(const Offset(5, 54), const Offset(18, 54), streak);

    final fork = Path()
      ..moveTo(43, 21)
      ..cubicTo(40, 20, 39, 23, 38, 26)
      ..lineTo(29, 42)
      ..cubicTo(27, 47, 28, 52, 33, 55)
      ..lineTo(41, 60)
      ..lineTo(34, 73)
      ..lineTo(50, 84)
      ..lineTo(61, 64)
      ..cubicTo(65, 58, 64, 54, 60, 49)
      ..lineTo(50, 37)
      ..lineTo(57, 25)
      ..cubicTo(59, 21, 54, 18, 51, 22)
      ..lineTo(44, 35)
      ..lineTo(40, 32)
      ..lineTo(47, 23)
      ..close();
    canvas.drawPath(fork, white);

    final spoon = Path()
      ..moveTo(72, 39)
      ..cubicTo(82, 34, 91, 40, 89, 51)
      ..cubicTo(88, 59, 81, 67, 72, 68)
      ..lineTo(60, 86)
      ..lineTo(53, 81)
      ..lineTo(65, 61)
      ..cubicTo(61, 52, 64, 43, 72, 39)
      ..close();
    canvas.drawPath(spoon, white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
