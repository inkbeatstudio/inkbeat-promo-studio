import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../media/waveform.dart';

class WaveformView extends StatelessWidget {
  const WaveformView({
    super.key,
    required this.data,
    required this.startUs,
    required this.lengthUs,
    required this.playheadUs,
    required this.onSeekStart,
    required this.barColor,
    required this.selectionColor,
    required this.playheadColor,
    required this.backgroundColor,
    this.semanticLabel,
  });

  final WaveformData data;
  final int startUs;
  final int lengthUs;
  final int? playheadUs;
  final ValueChanged<int> onSeekStart;
  final Color barColor;
  final Color selectionColor;
  final Color playheadColor;
  final Color backgroundColor;
  final String? semanticLabel;

  int _timeAt(double dx, double width) {
    final f = (dx / width).clamp(0.0, 1.0);
    return (f * data.durationUs).round() - lengthUs ~/ 2;
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => onSeekStart(_timeAt(d.localPosition.dx, width)),
            onHorizontalDragUpdate: (d) => onSeekStart(_timeAt(d.localPosition.dx, width)),
            child: CustomPaint(
              size: Size(width, 88),
              painter: _WaveformPainter(
                data: data,
                startUs: startUs,
                lengthUs: lengthUs,
                playheadUs: playheadUs,
                barColor: barColor,
                selectionColor: selectionColor,
                playheadColor: playheadColor,
                backgroundColor: backgroundColor,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.data,
    required this.startUs,
    required this.lengthUs,
    required this.playheadUs,
    required this.barColor,
    required this.selectionColor,
    required this.playheadColor,
    required this.backgroundColor,
  });

  final WaveformData data;
  final int startUs;
  final int lengthUs;
  final int? playheadUs;
  final Color barColor;
  final Color selectionColor;
  final Color playheadColor;
  final Color backgroundColor;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8));
    canvas.save();
    canvas.clipRRect(r);
    canvas.drawRect(Offset.zero & size, Paint()..color = backgroundColor);
    final total = data.durationUs <= 0 ? 1 : data.durationUs;
    final x0 = size.width * startUs / total;
    final x1 = size.width * math.min(total, startUs + lengthUs) / total;
    canvas.drawRect(Rect.fromLTRB(x0, 0, x1, size.height), Paint()..color = selectionColor);
    final bars = math.max(1, (size.width / 3).floor());
    final mid = size.height / 2;
    final bar = Paint()
      ..color = barColor
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < bars; i++) {
      final from = (i * data.buckets) ~/ bars;
      final to = math.max(from + 1, ((i + 1) * data.buckets) ~/ bars);
      var peak = 0.0;
      for (var j = from; j < to && j < data.buckets; j++) {
        if (data.peaks[j] > peak) peak = data.peaks[j];
      }
      final h = math.max(1.0, peak * (size.height - 12) / 2);
      final x = i * 3 + 1.5;
      canvas.drawLine(Offset(x, mid - h), Offset(x, mid + h), bar);
    }
    final edge = Paint()
      ..color = playheadColor
      ..strokeWidth = 2;
    canvas.drawLine(Offset(x0, 0), Offset(x0, size.height), edge);
    canvas.drawLine(Offset(x1, 0), Offset(x1, size.height), edge);
    final p = playheadUs;
    if (p != null) {
      final xp = size.width * p / total;
      canvas.drawLine(Offset(xp, 0), Offset(xp, size.height), Paint()
        ..color = playheadColor
        ..strokeWidth = 3);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.data != data ||
      old.startUs != startUs ||
      old.lengthUs != lengthUs ||
      old.playheadUs != playheadUs ||
      old.barColor != barColor ||
      old.selectionColor != selectionColor;
}
