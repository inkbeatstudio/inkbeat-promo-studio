import 'package:flutter/material.dart';

class InkBeatLogo extends StatelessWidget {
  const InkBeatLogo({super.key, this.size = 64, required this.fill, required this.stroke});

  final double size;
  final Color fill;
  final Color stroke;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'InkBeat',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: HatPainter(fill: fill, stroke: stroke)),
      ),
    );
  }
}

class HatPainter extends CustomPainter {
  const HatPainter({required this.fill, required this.stroke});

  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 360.0;
    canvas.save();
    canvas.translate(size.width / 2 - 256 * s, size.height / 2 - 250 * s);
    canvas.scale(s);

    final hat = Path()
      ..moveTo(120, 260)
      ..quadraticBezierTo(138, 145, 256, 156)
      ..quadraticBezierTo(374, 145, 392, 260)
      ..lineTo(428, 315)
      ..quadraticBezierTo(256, 365, 84, 315)
      ..close();
    final band = Path()
      ..moveTo(120, 260)
      ..quadraticBezierTo(256, 292, 392, 260);

    canvas.drawPath(hat, Paint()..color = fill);
    final line = Paint()
      ..color = stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(hat, line);
    canvas.drawPath(band, line..strokeWidth = 8);
    canvas.restore();
  }

  @override
  bool shouldRepaint(HatPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.stroke != stroke;
}
