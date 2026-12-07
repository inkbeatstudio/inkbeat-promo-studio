import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart' hide Easing, TextBox;

import '../theme.dart';

typedef LayerTimeCallback = void Function(String id, int timeUs);

String layerLabel(Layer l) => switch (l) {
      final TextLayer t => t.text.trim().isEmpty ? l.id : t.text.trim(),
      ImageLayer() => l.id,
      ShapeLayer() => l.id,
      VisualizerLayer() => l.id,
      final LyricsLayer ly => ly.lines.isEmpty ? l.id : ly.lines.first.text,
      EffectLayer() => l.id,
      RhythmLayer() => l.id,
      UnknownLayer() => l.id,
    };

IconData layerIcon(Layer l) => switch (l) {
      TextLayer() => Icons.title,
      ImageLayer() => Icons.image_outlined,
      ShapeLayer() => Icons.crop_square,
      VisualizerLayer() => Icons.graphic_eq,
      LyricsLayer() => Icons.lyrics_outlined,
      EffectLayer() => Icons.auto_awesome_outlined,
      RhythmLayer() => Icons.sports_esports_outlined,
      UnknownLayer() => Icons.extension_outlined,
    };

class TimelineView extends StatefulWidget {
  const TimelineView({
    super.key,
    required this.project,
    required this.selectedId,
    required this.playheadUs,
    required this.pixelsPerSecond,
    required this.onSelect,
    required this.onSeek,
    required this.onMove,
    required this.onTrimStart,
    required this.onTrimEnd,
    required this.onDragEnd,
    this.extraSnapTargets = const <int>[],
  });

  final Project project;
  final String? selectedId;
  final int playheadUs;
  final double pixelsPerSecond;
  final ValueChanged<String?> onSelect;
  final ValueChanged<int> onSeek;
  final LayerTimeCallback onMove;
  final LayerTimeCallback onTrimStart;
  final LayerTimeCallback onTrimEnd;
  final VoidCallback onDragEnd;
  final List<int> extraSnapTargets;

  static const double rowHeight = 40;
  static const double rulerHeight = 26;
  static const double labelWidth = 132;
  static const double handleWidth = 10;

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

enum _DragKind { move, trimStart, trimEnd }

class _TimelineViewState extends State<TimelineView> {
  final ScrollController _scroll = ScrollController();
  String? _dragId;
  _DragKind? _dragKind;
  double _dragOriginX = 0;
  int _origStart = 0;
  int _origEnd = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double get _pps => widget.pixelsPerSecond;
  double _x(int us) => us / microsPerSecond * _pps;
  int _us(double x) => (x / _pps * microsPerSecond).round();

  int _snap(int t, String exclude) {
    final targets = snapTargets(widget.project, exclude: exclude, playheadUs: widget.playheadUs, extra: widget.extraSnapTargets);
    return snapTime(t, targets, _us(8));
  }

  void _startDrag(Layer l, _DragKind kind, DragStartDetails d) {
    widget.onSelect(l.id);
    setState(() {
      _dragId = l.id;
      _dragKind = kind;
      _dragOriginX = d.globalPosition.dx;
      _origStart = l.startUs;
      _origEnd = l.endUs;
    });
  }

  void _updateDrag(DragUpdateDetails d) {
    final id = _dragId;
    final kind = _dragKind;
    if (id == null || kind == null) return;
    final delta = _us(d.globalPosition.dx - _dragOriginX);
    switch (kind) {
      case _DragKind.move:
        final dur = _origEnd - _origStart;
        var start = _snap(_origStart + delta, id);
        final endSnapped = _snap(_origStart + delta + dur, id);
        if (start == _origStart + delta && endSnapped != _origStart + delta + dur) start = endSnapped - dur;
        widget.onMove(id, start);
      case _DragKind.trimStart:
        widget.onTrimStart(id, _snap(_origStart + delta, id));
      case _DragKind.trimEnd:
        widget.onTrimEnd(id, _snap(_origEnd + delta, id));
    }
  }

  void _endDrag() {
    setState(() {
      _dragId = null;
      _dragKind = null;
    });
    widget.onDragEnd();
  }

  @override
  Widget build(BuildContext context) {
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final layers = widget.project.layersByZ.reversed.toList();
    final d = widget.project.durationUs;
    return LayoutBuilder(builder: (context, constraints) {
      final trackViewport = math.max(100.0, constraints.maxWidth - TimelineView.labelWidth);
      final trackWidth = math.max(trackViewport, _x(d) + 24);
      final height = TimelineView.rulerHeight + layers.length * TimelineView.rowHeight;
      return SizedBox(
        height: height + 14,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: TimelineView.labelWidth,
              child: Column(
                children: <Widget>[
                  const SizedBox(height: TimelineView.rulerHeight),
                  for (final l in layers)
                    _LabelCell(
                      key: Key('timelineLabel-${l.id}'),
                      layer: l,
                      selected: l.id == widget.selectedId,
                      onTap: () => widget.onSelect(l.id),
                      textStyle: t.bodySmall,
                      colors: c,
                    ),
                ],
              ),
            ),
            Expanded(
              child: Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: trackWidth,
                    height: height,
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: <Widget>[
                        Positioned(
                          left: 0,
                          top: 0,
                          width: trackWidth,
                          height: TimelineView.rulerHeight,
                          child: GestureDetector(
                            key: const Key('timelineRuler'),
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (e) => widget.onSeek(_us(e.localPosition.dx).clamp(0, d)),
                            onHorizontalDragUpdate: (e) => widget.onSeek(_us(e.localPosition.dx).clamp(0, d)),
                            child: CustomPaint(painter: _RulerPainter(_pps, d, c.muted, c.raised, widget.extraSnapTargets, c.accent)),
                          ),
                        ),
                        for (var i = 0; i < layers.length; i++)
                          Positioned(
                            left: 0,
                            top: TimelineView.rulerHeight + i * TimelineView.rowHeight,
                            width: trackWidth,
                            height: TimelineView.rowHeight,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (e) {
                                widget.onSelect(null);
                                widget.onSeek(_us(e.localPosition.dx).clamp(0, d));
                              },
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border(bottom: BorderSide(color: c.raised)),
                                ),
                              ),
                            ),
                          ),
                        for (var i = 0; i < layers.length; i++) _clip(layers[i], i, c),
                        Positioned(
                          left: _x(widget.playheadUs) - 1,
                          top: 0,
                          width: 2,
                          height: height,
                          child: IgnorePointer(child: ColoredBox(color: c.accent)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _clip(Layer l, int row, InkBeatColors c) {
    final left = _x(l.startUs);
    final width = math.max(6.0, _x(l.endUs) - left);
    final selected = l.id == widget.selectedId;
    final base = switch (l) {
      TextLayer() => const Color(0xFF3159A8),
      ImageLayer() => const Color(0xFF2F7A5B),
      ShapeLayer() => const Color(0xFF7A5B2F),
      VisualizerLayer() => const Color(0xFF6B3FA0),
      LyricsLayer() => const Color(0xFF2F6E7A),
      EffectLayer() => const Color(0xFF7A2F55),
      RhythmLayer() => const Color(0xFF5B7A2F),
      UnknownLayer() => const Color(0xFF5A6372),
    };
    final keyTimes = (transformOf(l)?.keyTimes ?? const <int>{}).toList()..sort();
    return Positioned(
      left: left,
      top: TimelineView.rulerHeight + row * TimelineView.rowHeight + 5,
      width: width,
      height: TimelineView.rowHeight - 10,
      child: Semantics(
        label: layerLabel(l),
        selected: selected,
        button: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: GestureDetector(
            key: Key('clip-${l.id}'),
            onTap: () => widget.onSelect(l.id),
            onHorizontalDragStart: (e) => _startDrag(l, _DragKind.move, e),
            onHorizontalDragUpdate: _updateDrag,
            onHorizontalDragEnd: (_) => _endDrag(),
            onHorizontalDragCancel: _endDrag,
            child: Container(
              decoration: BoxDecoration(
                color: base.withValues(alpha: selected ? 0.95 : 0.7),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: selected ? c.text : Colors.transparent, width: 1.5),
              ),
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: <Widget>[
                  Positioned.fill(
                    left: TimelineView.handleWidth,
                    right: TimelineView.handleWidth,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        layerLabel(l),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                    ),
                  ),
                  for (final k in keyTimes)
                    Positioned(
                      left: _x(k) - 4,
                      bottom: 1,
                      child: IgnorePointer(
                        child: Transform.rotate(
                          angle: math.pi / 4,
                          child: Container(width: 7, height: 7, color: const Color(0xFFFFD166)),
                        ),
                      ),
                    ),
                  _handle(l, _DragKind.trimStart, Alignment.centerLeft),
                  _handle(l, _DragKind.trimEnd, Alignment.centerRight),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _handle(Layer l, _DragKind kind, Alignment align) {
    return Align(
      alignment: align,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        child: GestureDetector(
          key: Key('${kind == _DragKind.trimStart ? 'trimStart' : 'trimEnd'}-${l.id}'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (e) => _startDrag(l, kind, e),
          onHorizontalDragUpdate: _updateDrag,
          onHorizontalDragEnd: (_) => _endDrag(),
          onHorizontalDragCancel: _endDrag,
          child: Container(
            width: TimelineView.handleWidth,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ),
    );
  }
}

class _LabelCell extends StatelessWidget {
  const _LabelCell({
    super.key,
    required this.layer,
    required this.selected,
    required this.onTap,
    required this.textStyle,
    required this.colors,
  });

  final Layer layer;
  final bool selected;
  final VoidCallback onTap;
  final TextStyle? textStyle;
  final InkBeatColors colors;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: TimelineView.rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: Space.s),
        decoration: BoxDecoration(
          color: selected ? colors.raised : null,
          border: Border(bottom: BorderSide(color: colors.raised)),
        ),
        child: Row(
          children: <Widget>[
            Icon(layerIcon(layer), size: 16, color: selected ? colors.accent : colors.muted),
            const SizedBox(width: Space.s),
            Expanded(
              child: Text(layerLabel(layer), maxLines: 1, overflow: TextOverflow.ellipsis, style: textStyle),
            ),
          ],
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter(this.pps, this.durationUs, this.color, this.background, this.beats, this.beatColor);

  final double pps;
  final int durationUs;
  final Color color;
  final Color background;
  final List<int> beats;
  final Color beatColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    if (pps >= 20) {
      final bp = Paint()
        ..color = beatColor.withValues(alpha: 0.55)
        ..strokeWidth = 1;
      for (final b in beats) {
        final x = b / microsPerSecond * pps;
        canvas.drawLine(Offset(x, size.height - 4), Offset(x, size.height), bp);
      }
    }
    final seconds = durationUs / microsPerSecond;
    final step = pps >= 120 ? 0.5 : (pps >= 40 ? 1.0 : (pps >= 15 ? 5.0 : 10.0));
    final labelEvery = pps >= 120 ? 1.0 : (pps >= 40 ? 5.0 : (pps >= 15 ? 10.0 : 30.0));
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var s = 0.0; s <= seconds + 1e-9; s += step) {
      final x = s * pps;
      final major = (s / labelEvery - (s / labelEvery).roundToDouble()).abs() < 1e-6;
      canvas.drawLine(Offset(x, size.height), Offset(x, size.height - (major ? 10 : 5)), paint);
      if (major) {
        final tp = TextPainter(
          text: TextSpan(text: _label(s), style: TextStyle(color: color, fontSize: 10)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 2));
        tp.dispose();
      }
    }
    final end = seconds * pps;
    canvas.drawLine(Offset(end, 0), Offset(end, size.height), paint..strokeWidth = 2);
  }

  String _label(double s) {
    final total = s.round();
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.pps != pps ||
      old.durationUs != durationUs ||
      old.color != color ||
      old.background != background ||
      !identical(old.beats, beats) ||
      old.beatColor != beatColor;
}
