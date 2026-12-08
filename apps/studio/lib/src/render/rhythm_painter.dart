import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:project_core/project_core.dart';

const Color _missColor = Color(0xFFF28B82);

class SceneAudioCache {
  static final Expando<List<OnsetEvent>> _onsets = Expando<List<OnsetEvent>>();

  static List<OnsetEvent> onsetsFor(AudioFeatures f) => _onsets[f] ??= detectOnsets(f);
}

class RhythmLive {
  const RhythmLive(this.layerId, this.taps);

  final String layerId;
  final List<RhythmTap> taps;
}

int stableHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

final Map<String, List<ChartNote>> _chartCache = <String, List<ChartNote>>{};

List<ChartNote> rhythmChart(
  RhythmLayer layer, {
  required List<OnsetEvent> onsets,
  required TempoEstimate? tempo,
  required int fromUs,
  required int toUs,
}) {
  final lanes = rhythmLaneCount(layer.game, layer.lanes);
  final seed = stableHash(layer.id) & 0xffff;
  final key = '${identityHashCode(onsets)}|${tempo?.bpm}|${tempo?.offsetUs}|${layer.game.name}|$lanes|'
      '${(layer.sensitivity * 1000).round()}|$fromUs|$toUs|$seed';
  final hit = _chartCache[key];
  if (hit != null) return hit;
  if (_chartCache.length > 48) _chartCache.clear();
  return _chartCache[key] = buildChart(
    onsets: onsets,
    tempo: tempo,
    fromUs: fromUs,
    toUs: toUs,
    lanes: lanes,
    density: layer.sensitivity,
    seed: seed,
  );
}

final Expando<(List<ChartNote>, RhythmResult)> _judged = Expando<(List<ChartNote>, RhythmResult)>();

RhythmResult rhythmResultFor(RhythmLayer layer, List<ChartNote> chart, {List<RhythmTap>? liveTaps, int? nowUs}) {
  final anyLane = rhythmInputOf(layer.game) == RhythmInput.single;
  if (liveTaps != null) return judgeTaps(chart, liveTaps, anyLane: anyLane, nowUs: nowUs);
  if (!layer.recorded) {
    final cached = _judged[chart];
    if (cached != null && identical(cached.$1, chart)) return cached.$2;
    final r = autoPlay(chart);
    _judged[chart] = (chart, r);
    return r;
  }
  final cached = _judged[layer.taps];
  if (cached != null && identical(cached.$1, chart)) return cached.$2;
  final r = judgeTaps(chart, layer.taps, anyLane: anyLane);
  _judged[layer.taps] = (chart, r);
  return r;
}

Color _op(int argb, double opacity) {
  final c = Color(argb);
  return c.withValues(alpha: c.a * opacity);
}

Color _a(Color c, double alpha) => c.withValues(alpha: c.a * alpha.clamp(0.0, 1.0));

double _h(int seed, int i) {
  var x = (seed * 374761393 + i * 668265263) & 0x7fffffff;
  x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
  return (x ^ (x >> 16)) / 0x7fffffff;
}

double _ease(double t) => 1 - math.pow(1 - t.clamp(0.0, 1.0), 3).toDouble();

class _Ctx {
  _Ctx(this.canvas, this.box, this.layer, this.songUs, this.result, this.opacity, {this.liveTaps})
      : color = _op(layer.color, opacity),
        accent = _op(layer.accentColor, opacity),
        look = (layer.lookaheadMs * 1000).round(),
        unit = math.max(1.0, math.min(box.width, box.height) / 300);

  final Canvas canvas;
  final Rect box;
  final RhythmLayer layer;
  final int songUs;
  final RhythmResult result;
  final double opacity;
  final List<RhythmTap>? liveTaps;
  final Color color;
  final Color accent;
  final int look;
  final double unit;

  Color judgementColor(Judgement j) => switch (j) {
        Judgement.perfect => accent,
        Judgement.great => Color.lerp(accent, color, 0.45)!,
        Judgement.good => _a(color, 0.85),
        Judgement.miss => _a(_missColor, opacity),
      };

  bool hitDone(JudgedNote n) => n.judgement != null && n.judgement != Judgement.miss && n.tapUs! <= songUs;

  bool missed(JudgedNote n) =>
      n.judgement == Judgement.miss && songUs >= n.note.timeUs + goodWindowUs - 1;

  Iterable<int> recentPresses(int lane, int withinUs) sync* {
    final taps = liveTaps ?? layer.taps;
    if (taps.isEmpty) {
      for (final n in result.notes) {
        if ((lane < 0 || n.note.lane == lane) && n.tapUs != null && n.tapUs! <= songUs && songUs - n.tapUs! < withinUs) {
          yield n.tapUs!;
        }
      }
      return;
    }
    for (var i = taps.length - 1; i >= 0; i--) {
      final t = taps[i];
      if (t.timeUs > songUs) continue;
      if (songUs - t.timeUs >= withinUs) {
        if (liveTaps != null) break;
        continue;
      }
      if (lane < 0 || t.lane == lane) yield t.timeUs;
    }
  }

  double pressAmount(int lane) {
    var best = 0.0;
    for (final t in recentPresses(lane, 140000)) {
      best = math.max(best, 1 - (songUs - t) / 140000);
    }
    return best;
  }

  List<int> actionTimes() {
    final taps = liveTaps ?? layer.taps;
    if (taps.isEmpty) return <int>[for (final n in result.notes) n.note.timeUs];
    return <int>[for (final t in taps) t.timeUs]..sort();
  }
}

void paintRhythmGame(
  Canvas canvas,
  Size size,
  RhythmLayer layer,
  ResolvedTransform t,
  int songUs,
  List<ChartNote> chart, {
  List<RhythmTap>? liveTaps,
  int? nowUs,
}) {
  final opacity = t.opacity.clamp(0.0, 1.0);
  if (opacity <= 0) return;
  final w = layer.width * size.width;
  final h = layer.height * size.height;
  final center = Offset(t.x * size.width, t.y * size.height);
  final box = Rect.fromCenter(center: center, width: w, height: h);
  final result = rhythmResultFor(layer, chart, liveTaps: liveTaps, nowUs: nowUs);
  final ctx = _Ctx(canvas, box, layer, songUs, result, opacity, liveTaps: liveTaps);
  canvas.save();
  canvas.translate(center.dx, center.dy);
  if (t.rotation != 0) canvas.rotate(t.rotation * math.pi / 180);
  if (t.scale != 1) canvas.scale(t.scale);
  canvas.translate(-center.dx, -center.dy);
  switch (layer.game) {
    case RhythmGame.tiles:
      _tiles(ctx);
    case RhythmGame.lanes:
      _highway(ctx);
    case RhythmGame.ring:
      _ring(ctx);
    case RhythmGame.catcher:
      _catcher(ctx);
    case RhythmGame.jump:
      _jump(ctx);
    case RhythmGame.hop:
      _hop(ctx);
    case RhythmGame.runner:
      _runner(ctx);
    case RhythmGame.snake:
      _snake(ctx);
  }
  if (layer.showHud) _hud(ctx);
  canvas.restore();
}

void _burst(_Ctx c, Offset at, double size, Judgement j, int sinceUs) {
  final k = (sinceUs / 320000).clamp(0.0, 1.0);
  if (k >= 1) return;
  final col = c.judgementColor(j);
  final e = _ease(k);
  c.canvas.drawCircle(
    at,
    size * (0.6 + 0.9 * e),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = c.unit * 2.2 * (1 - k)
      ..color = _a(col, 1 - k),
  );
  if (j == Judgement.perfect) {
    final p = Paint()..color = _a(col, 1 - k);
    for (var i = 0; i < 6; i++) {
      final ang = i * math.pi / 3 + 0.3;
      final r = size * (0.7 + 1.1 * e);
      c.canvas.drawCircle(at + Offset(math.cos(ang) * r, math.sin(ang) * r), c.unit * 1.6 * (1 - k), p);
    }
  }
}

void _tiles(_Ctx c) {
  final box = c.box;
  final lanes = rhythmLaneCount(c.layer.game, c.layer.lanes);
  final laneW = box.width / lanes;
  final hitY = box.bottom - box.height * 0.14;
  final travel = hitY - box.top;
  final canvas = c.canvas;
  canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(c.unit * 6)), Paint()..color = _a(const Color(0xFF000000), 0.22 * c.opacity));
  for (var i = 0; i < lanes; i++) {
    final x = box.left + laneW * i;
    final press = c.pressAmount(i);
    if (i.isOdd) canvas.drawRect(Rect.fromLTWH(x, box.top, laneW, box.height), Paint()..color = _a(c.color, 0.04));
    if (press > 0) {
      canvas.drawRect(
        Rect.fromLTRB(x, box.top + box.height * 0.35, x + laneW, hitY),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, box.top + box.height * 0.35),
            Offset(0, hitY),
            <Color>[_a(c.accent, 0), _a(c.accent, 0.22 * press)],
          ),
      );
    }
  }
  final sep = Paint()
    ..color = _a(c.color, 0.14)
    ..strokeWidth = c.unit * 0.7;
  for (var i = 1; i < lanes; i++) {
    canvas.drawLine(Offset(box.left + laneW * i, box.top), Offset(box.left + laneW * i, box.bottom), sep);
  }
  final tileH = math.max(c.unit * 8, box.height * 0.055);
  for (var i = 0; i < lanes; i++) {
    final press = c.pressAmount(i);
    final r = Rect.fromCenter(
      center: Offset(box.left + laneW * (i + 0.5), hitY - tileH / 2),
      width: laneW * (0.84 - 0.06 * press),
      height: tileH * (1 - 0.12 * press),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(tileH * 0.28)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = c.unit * 1.6
        ..color = Color.lerp(_a(c.color, 0.55), c.accent, press)!,
    );
  }
  for (final n in c.result.notes) {
    final dt = n.note.timeUs - c.songUs;
    if (dt > c.look || dt < -600000) continue;
    final x = box.left + laneW * n.note.lane + laneW * 0.08;
    final rx = laneW * 0.84;
    if (c.hitDone(n)) {
      _burst(c, Offset(x + rx / 2, hitY - tileH / 2), tileH * 0.8, n.judgement!, c.songUs - n.tapUs!);
      continue;
    }
    final y = hitY - travel * dt / c.look;
    final miss = c.missed(n) || (n.judgement == Judgement.miss && dt < -goodWindowUs);
    final fade = dt < 0 ? (1 + dt / 600000).clamp(0.0, 1.0) : 1.0;
    final base = miss ? _a(_missColor, c.opacity * fade) : _a(Color.lerp(c.color, c.accent, (1 - dt / c.look).clamp(0.0, 1.0) * 0.35)!, fade);
    final rr = RRect.fromRectAndRadius(Rect.fromLTWH(x, y - tileH, rx, tileH), Radius.circular(tileH * 0.28));
    canvas.drawRRect(rr.shift(Offset(0, c.unit * 1.5)), Paint()..color = _a(const Color(0xFF000000), 0.25 * fade * c.opacity));
    canvas.drawRRect(rr, Paint()..color = base);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x + rx * 0.12, y - tileH * 0.78, rx * 0.76, tileH * 0.18), Radius.circular(tileH * 0.09)),
      Paint()..color = _a(const Color(0xFFFFFFFF), 0.28 * fade * c.opacity),
    );
  }
  canvas.drawLine(
    Offset(box.left, hitY),
    Offset(box.right, hitY),
    Paint()
      ..color = c.accent
      ..strokeWidth = c.unit * 1.8,
  );
}

double _depthY(double z, double horizon, double hitY) {
  const k = 3.2;
  final p = 1 / (1 + k * z);
  final p1 = 1 / (1 + k);
  return horizon + (hitY - horizon) * ((p - p1) / (1 - p1));
}

double _depthScale(double z) {
  const k = 3.2;
  final p = 1 / (1 + k * z);
  final p1 = 1 / (1 + k);
  return (p - p1) / (1 - p1);
}

void _highway(_Ctx c) {
  final box = c.box;
  final canvas = c.canvas;
  final lanes = rhythmLaneCount(c.layer.game, c.layer.lanes);
  final horizon = box.top + box.height * 0.04;
  final hitY = box.bottom - box.height * 0.13;
  final topW = box.width * 0.26;
  final botW = box.width;
  double halfAt(double y) => (topW + (botW - topW) * ((y - horizon) / (box.bottom - horizon))) / 2;
  final cx = box.center.dx;
  final road = Path()
    ..moveTo(cx - topW / 2, horizon)
    ..lineTo(cx + topW / 2, horizon)
    ..lineTo(cx + botW / 2, box.bottom)
    ..lineTo(cx - botW / 2, box.bottom)
    ..close();
  canvas.drawPath(
    road,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, horizon),
        Offset(0, box.bottom),
        <Color>[_a(const Color(0xFF000000), 0.05 * c.opacity), _a(const Color(0xFF000000), 0.38 * c.opacity)],
      ),
  );
  final stripe = Paint()
    ..color = _a(c.color, 0.07)
    ..strokeWidth = c.unit;
  const stripeUs = 250000;
  final phase = (c.songUs % stripeUs) / stripeUs;
  for (var i = 0; i < 12; i++) {
    final z = ((i + 1 - phase) * stripeUs) / c.look;
    if (z > 1 || z < 0) continue;
    final y = _depthY(z, horizon, hitY);
    final hw = halfAt(y);
    canvas.drawLine(Offset(cx - hw, y), Offset(cx + hw, y), stripe);
  }
  final edge = Paint()
    ..color = _a(c.color, 0.6)
    ..strokeWidth = c.unit * 1.4;
  canvas.drawLine(Offset(cx - topW / 2, horizon), Offset(cx - botW / 2, box.bottom), edge);
  canvas.drawLine(Offset(cx + topW / 2, horizon), Offset(cx + botW / 2, box.bottom), edge);
  final sep = Paint()
    ..color = _a(c.color, 0.16)
    ..strokeWidth = c.unit * 0.8;
  for (var i = 1; i < lanes; i++) {
    final f = i / lanes - 0.5;
    canvas.drawLine(Offset(cx + topW * f, horizon), Offset(cx + botW * f, box.bottom), sep);
  }
  final hw = halfAt(hitY);
  for (var i = 0; i < lanes; i++) {
    final press = c.pressAmount(i);
    final l = cx - hw + 2 * hw * i / lanes;
    final r = cx - hw + 2 * hw * (i + 1) / lanes;
    final pad = Rect.fromLTRB(l + (r - l) * 0.1, hitY - c.unit * 4, r - (r - l) * 0.1, hitY + c.unit * 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(pad, Radius.circular(c.unit * 4)),
      Paint()..color = Color.lerp(_a(c.color, 0.35), c.accent, press)!,
    );
  }
  final notes = c.result.notes.reversed;
  for (final n in notes) {
    final dt = n.note.timeUs - c.songUs;
    if (dt > c.look || dt < -400000) continue;
    final laneMid = (n.note.lane + 0.5) / lanes - 0.5;
    if (c.hitDone(n)) {
      _burst(c, Offset(cx + 2 * hw * laneMid, hitY), (2 * hw / lanes) * 0.35, n.judgement!, c.songUs - n.tapUs!);
      continue;
    }
    final z = dt / c.look;
    double y;
    double s;
    if (z >= 0) {
      y = _depthY(z, horizon, hitY);
      s = _depthScale(z);
    } else {
      y = hitY + (box.bottom - hitY) * (-dt / 400000);
      s = 1;
    }
    final half = halfAt(y);
    final x = cx + 2 * half * laneMid;
    final nw = 2 * half / lanes * 0.78;
    final nh = math.max(c.unit * 2, c.unit * 9 * s);
    final miss = n.judgement == Judgement.miss && dt < -goodWindowUs;
    final fade = dt < 0 ? (1 + dt / 400000).clamp(0.0, 1.0) : (0.35 + 0.65 * s);
    final col = miss ? _a(_missColor, c.opacity * fade) : _a(Color.lerp(c.color, c.accent, 0.25 + 0.5 * s)!, fade);
    final rect = Rect.fromCenter(center: Offset(x, y - nh / 2), width: nw, height: nh);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(nh * 0.4)), Paint()..color = col);
  }
}

void _ring(_Ctx c) {
  final box = c.box;
  final canvas = c.canvas;
  final cx = box.center.dx;
  final cy = box.center.dy;
  final maxR = math.min(box.width, box.height) / 2;
  final ringR = maxR * 0.36;
  final notes = c.result.notes;
  var pulse = 0.0;
  for (final t in c.actionTimes()) {
    final d = c.songUs - t;
    if (d >= 0 && d < 220000) pulse = math.max(pulse, 1 - d / 220000);
  }
  canvas.drawCircle(Offset(cx, cy), ringR * (1 + 0.05 * pulse), Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = c.unit * (2 + 1.5 * pulse)
    ..color = _a(c.color, 0.55 + 0.45 * pulse));
  canvas.drawCircle(Offset(cx, cy), ringR * 0.62, Paint()..color = _a(c.accent, 0.12 + 0.18 * pulse));
  const dirs = <Offset>[Offset(-1, 0), Offset(0, -1), Offset(1, 0), Offset(0, 1)];
  for (var lane = 0; lane < 4; lane++) {
    final press = c.pressAmount(lane);
    final ang = math.atan2(dirs[lane].dy, dirs[lane].dx);
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: ringR),
      ang - 0.42,
      0.84,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = c.unit * (5 + 2 * press)
        ..color = Color.lerp(_a(c.color, 0.8), c.accent, press)!,
    );
  }
  for (final n in notes) {
    final dt = n.note.timeUs - c.songUs;
    if (dt > c.look || dt < -350000) continue;
    final dir = dirs[n.note.lane % 4];
    if (c.hitDone(n)) {
      _burst(c, Offset(cx, cy) + dir * ringR, ringR * 0.22, n.judgement!, c.songUs - n.tapUs!);
      continue;
    }
    final k = dt / c.look;
    final dist = ringR + (maxR - ringR) * k;
    final p = Offset(cx, cy) + dir * dist;
    final miss = n.judgement == Judgement.miss && dt < -goodWindowUs;
    final fade = dt < 0 ? (1 + dt / 350000).clamp(0.0, 1.0) : (1 - k * 0.6);
    final col = miss ? _a(_missColor, c.opacity * fade) : _a(c.accent, fade);
    final s = ringR * 0.16 * (1.15 - 0.35 * k);
    final perp = Offset(-dir.dy, dir.dx);
    final chevron = Path()
      ..moveTo(p.dx + dir.dx * s - perp.dx * s, p.dy + dir.dy * s - perp.dy * s)
      ..lineTo(p.dx - dir.dx * s * 0.2, p.dy - dir.dy * s * 0.2)
      ..lineTo(p.dx + dir.dx * s + perp.dx * s, p.dy + dir.dy * s + perp.dy * s);
    canvas.drawPath(
      chevron,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = c.unit * 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = col,
    );
  }
}

void _catcher(_Ctx c) {
  final box = c.box;
  final canvas = c.canvas;
  const lanes = 3;
  final laneW = box.width / lanes;
  final hitY = box.bottom - box.height * 0.12;
  final travel = hitY - box.top;
  var paddleLane = 1.0;
  int? lastUs;
  int? prevLane;
  final taps = c.liveTaps ?? c.layer.taps;
  final moves = <(int, int)>[
    if (taps.isEmpty)
      for (final n in c.result.notes) (n.note.timeUs - 120000, n.note.lane)
    else
      for (final t in taps) (t.timeUs - 60000, t.lane),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  for (final m in moves) {
    if (m.$1 > c.songUs) break;
    prevLane = lastUs == null ? m.$2 : paddleLane.round();
    lastUs = m.$1;
    paddleLane = m.$2.toDouble();
  }
  if (lastUs != null && prevLane != null) {
    final k = _ease((c.songUs - lastUs) / 90000);
    paddleLane = prevLane + (paddleLane - prevLane) * k;
  }
  final sep = Paint()
    ..color = _a(c.color, 0.1)
    ..strokeWidth = c.unit * 0.7;
  for (var i = 1; i < lanes; i++) {
    canvas.drawLine(Offset(box.left + laneW * i, box.top), Offset(box.left + laneW * i, hitY), sep);
  }
  final r = math.min(laneW * 0.16, box.height * 0.04);
  for (final n in c.result.notes) {
    final dt = n.note.timeUs - c.songUs;
    if (dt > c.look || dt < -500000) continue;
    final x = box.left + laneW * (n.note.lane + 0.5);
    if (c.hitDone(n)) {
      _burst(c, Offset(x, hitY - r), r * 1.4, n.judgement!, c.songUs - n.tapUs!);
      continue;
    }
    final y = hitY - r - travel * dt / c.look;
    final miss = n.judgement == Judgement.miss && dt < -goodWindowUs;
    final fade = dt < 0 ? (1 + dt / 500000).clamp(0.0, 1.0) : 1.0;
    final col = miss ? _a(_missColor, c.opacity * fade) : _a(c.accent, fade);
    canvas.drawCircle(Offset(x, y), r, Paint()..color = col);
    canvas.drawCircle(Offset(x - r * 0.3, y - r * 0.3), r * 0.28, Paint()..color = _a(const Color(0xFFFFFFFF), 0.35 * fade * c.opacity));
  }
  final px = box.left + laneW * (paddleLane + 0.5);
  final pw = laneW * 0.7;
  final ph = math.max(c.unit * 6, box.height * 0.035);
  final paddle = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(px, hitY + ph / 2), width: pw, height: ph), Radius.circular(ph / 2));
  canvas.drawRRect(paddle.shift(Offset(0, c.unit * 2)), Paint()..color = _a(const Color(0xFF000000), 0.3 * c.opacity));
  canvas.drawRRect(paddle, Paint()..color = c.color);
  canvas.drawRRect(
    RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(px, hitY + ph * 0.35), width: pw * 0.8, height: ph * 0.25), Radius.circular(ph)),
    Paint()..color = c.accent,
  );
}

(int, int) _around(List<int> times, int now, int fallbackGap) {
  var prev = now - fallbackGap;
  var next = now + fallbackGap;
  for (var i = 0; i < times.length; i++) {
    if (times[i] > now) {
      next = times[i];
      if (i > 0) prev = times[i - 1];
      if (i == 0) prev = math.max(next - fallbackGap * 2, now - fallbackGap * 2);
      return (prev, next);
    }
  }
  if (times.isNotEmpty) prev = times.last;
  return (prev, math.max(next, prev + fallbackGap));
}

void _jump(_Ctx c) {
  final box = c.box;
  final canvas = c.canvas;
  final ground = box.bottom - box.height * 0.12;
  final radius = math.min(box.width, box.height) * 0.075;
  final times = c.actionTimes();
  final (b0, b1) = _around(times, c.songUs, 500000);
  final span = math.min(b1 - b0, 900000);
  final u = ((c.songUs - b0) / math.max(1, span)).clamp(0.0, 1.0);
  final lift = 4 * u * (1 - u) * box.height * 0.5 * math.min(1.0, span / 500000);
  final landing = c.songUs - b0 < 70000 ? 1 - (c.songUs - b0) / 70000 : 0.0;
  final squash = 1 - 0.24 * landing;
  canvas.drawLine(
    Offset(box.left, ground),
    Offset(box.right, ground),
    Paint()
      ..color = _a(c.color, 0.5)
      ..strokeWidth = c.unit * 1.4,
  );
  final cx = box.center.dx;
  for (final n in c.result.notes) {
    final dx = (n.note.timeUs - c.songUs) / c.look * (box.width / 2);
    if (dx.abs() > box.width / 2) continue;
    final p = Offset(cx + dx, ground + radius * 0.55);
    final miss = n.judgement == Judgement.miss && n.note.timeUs < c.songUs - goodWindowUs;
    final done = c.hitDone(n);
    final col = miss ? _a(_missColor, c.opacity) : (done ? _a(c.judgementColor(n.judgement!), 0.9) : _a(c.color, 0.7));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: p, width: radius * 0.5, height: radius * 0.24), Radius.circular(radius)),
      Paint()..color = col,
    );
    if (done) _burst(c, Offset(cx, ground), radius * 1.1, n.judgement!, c.songUs - n.tapUs!);
  }
  final ball = Offset(cx, ground - radius * squash - lift);
  canvas.drawOval(
    Rect.fromCenter(center: Offset(cx, ground + c.unit), width: radius * (1.8 - lift / box.height), height: radius * 0.32),
    Paint()..color = _a(const Color(0xFF000000), 0.3 * c.opacity),
  );
  canvas.drawOval(Rect.fromCenter(center: ball, width: radius * 2 / squash, height: radius * 2 * squash), Paint()..color = c.accent);
  canvas.drawCircle(ball + Offset(-radius * 0.35, -radius * 0.35), radius * 0.28, Paint()..color = _a(const Color(0xFFFFFFFF), 0.35 * c.opacity));
}

void _hop(_Ctx c) {
  final box = c.box;
  final canvas = c.canvas;
  final horizon = box.top + box.height * 0.06;
  final hitY = box.bottom - box.height * 0.2;
  final cx = box.center.dx;
  final notes = c.result.notes;
  double laneX(int i, double s) => (_h(7, i) - 0.5) * box.width * 0.55 * s;
  final tileW = box.width * 0.22;
  final tileH = box.height * 0.06;
  for (var i = notes.length - 1; i >= 0; i--) {
    final n = notes[i];
    final dt = n.note.timeUs - c.songUs;
    if (dt > c.look || dt < -300000) continue;
    final z = (dt / c.look).clamp(-0.4, 1.0);
    final s = z >= 0 ? _depthScale(z) : 1 + (-z) * 0.6;
    final y = z >= 0 ? _depthY(z, horizon, hitY) : hitY + (box.bottom - hitY) * (-z / 0.4);
    final x = cx + laneX(i, s);
    final miss = n.judgement == Judgement.miss && dt < -goodWindowUs;
    final done = c.hitDone(n);
    final fade = z < 0 ? (1 + z / 0.4).clamp(0.0, 1.0) : (0.3 + 0.7 * s);
    final top = miss ? _a(_missColor, c.opacity * fade) : _a(done ? c.accent : c.color, fade);
    final rect = Rect.fromCenter(center: Offset(x, y), width: tileW * s, height: tileH * s);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.shift(Offset(0, tileH * s * 0.45)), Radius.circular(tileH * s * 0.3)),
      Paint()..color = _a(const Color(0xFF000000), 0.35 * fade * c.opacity),
    );
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(tileH * s * 0.3)), Paint()..color = top);
    if (done) _burst(c, Offset(x, y), tileW * 0.3, n.judgement!, c.songUs - n.tapUs!);
  }
  final times = c.actionTimes();
  final (b0, b1) = _around(times, c.songUs, 450000);
  int indexAt(int t) {
    var best = 0;
    var bd = 1 << 40;
    for (var i = 0; i < notes.length; i++) {
      final d = (notes[i].note.timeUs - t).abs();
      if (d < bd) {
        bd = d;
        best = i;
      }
    }
    return best;
  }

  final i0 = notes.isEmpty ? 0 : indexAt(b0);
  final i1 = notes.isEmpty ? 0 : indexAt(b1);
  final u = ((c.songUs - b0) / math.max(1, b1 - b0)).clamp(0.0, 1.0);
  final x0 = cx + laneX(i0, 1);
  final x1 = cx + laneX(i1, 1);
  final bx = x0 + (x1 - x0) * u;
  final r = box.width * 0.045;
  final lift = 4 * u * (1 - u) * box.height * 0.3;
  final by = hitY - r - lift;
  canvas.drawOval(Rect.fromCenter(center: Offset(bx, hitY + c.unit), width: r * (2 - lift / box.height * 2), height: r * 0.4),
      Paint()..color = _a(const Color(0xFF000000), 0.3 * c.opacity));
  canvas.drawCircle(Offset(bx, by), r, Paint()..color = c.accent);
  canvas.drawCircle(Offset(bx - r * 0.35, by - r * 0.35), r * 0.3, Paint()..color = _a(const Color(0xFFFFFFFF), 0.4 * c.opacity));
}

void _runner(_Ctx c) {
  final box = c.box;
  final canvas = c.canvas;
  final ground = box.bottom - box.height * 0.2;
  final charX = box.left + box.width * 0.24;
  final size0 = math.min(box.width, box.height) * 0.1;
  final speed = box.width * 0.76 / c.look;
  canvas.drawLine(
    Offset(box.left, ground),
    Offset(box.right, ground),
    Paint()
      ..color = c.color
      ..strokeWidth = c.unit * 1.6,
  );
  final stripe = Paint()
    ..color = _a(c.color, 0.2)
    ..strokeWidth = c.unit;
  final step = box.width / 9;
  final off = (c.songUs * speed) % step;
  for (var x = box.left - off; x < box.right; x += step) {
    if (x < box.left) continue;
    canvas.drawLine(Offset(x, ground + box.height * 0.05), Offset(x - step * 0.3, ground + box.height * 0.12), stripe);
  }
  for (var i = 0; i < 3; i++) {
    final px = box.right - ((c.songUs * speed * 0.25 + i * box.width / 3) % (box.width * 1.1));
    canvas.drawCircle(Offset(px, box.top + box.height * (0.15 + 0.08 * i)), c.unit * (6 + 3 * i), Paint()..color = _a(c.color, 0.06));
  }
  var jump = 0.0;
  var trip = 0.0;
  for (final t in c.actionTimes()) {
    final d = c.songUs - t + 230000;
    if (d >= 0 && d <= 460000) {
      final k = d / 460000;
      jump = math.max(jump, 4 * k * (1 - k) * box.height * 0.34);
    }
  }
  for (final n in c.result.notes) {
    final dt = n.note.timeUs - c.songUs;
    final x = charX + dt * speed;
    if (x > box.right + size0 || x < box.left - size0) continue;
    final oh = box.height * (0.08 + 0.08 * n.note.strength);
    final miss = n.judgement == Judgement.miss && dt < -goodWindowUs;
    if (miss && dt > -400000) trip = math.max(trip, 1 + dt / 400000);
    final done = c.hitDone(n);
    final col = miss ? _a(_missColor, c.opacity) : (done ? _a(c.color, 0.45) : c.color);
    final rect = Rect.fromLTWH(x - size0 * 0.32, ground - oh, size0 * 0.64, oh);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(size0 * 0.14)), Paint()..color = col);
    canvas.drawRect(Rect.fromLTWH(rect.left, rect.top, rect.width, oh * 0.18), Paint()..color = _a(c.accent, done ? 0.4 : 0.8));
    if (done) _burst(c, Offset(charX, ground - size0 - jump), size0 * 0.7, n.judgement!, c.songUs - n.tapUs!);
  }
  final bodyH = size0 * (1 - 0.25 * trip);
  final body = Rect.fromLTWH(charX - size0 / 2, ground - bodyH - jump, size0, bodyH);
  canvas.drawOval(Rect.fromCenter(center: Offset(charX, ground + c.unit), width: size0 * (1.2 - jump / box.height), height: size0 * 0.22),
      Paint()..color = _a(const Color(0xFF000000), 0.3 * c.opacity));
  canvas.drawRRect(RRect.fromRectAndRadius(body, Radius.circular(size0 * 0.28)), Paint()..color = trip > 0 ? Color.lerp(c.accent, _a(_missColor, c.opacity), trip)! : c.accent);
  canvas.drawCircle(Offset(body.right - size0 * 0.28, body.top + size0 * 0.32), size0 * 0.1, Paint()..color = _a(const Color(0xFF101216), c.opacity));
  final legPhase = math.sin(c.songUs / 70000);
  final leg = Paint()
    ..color = c.accent
    ..strokeWidth = size0 * 0.14
    ..strokeCap = StrokeCap.round;
  if (jump < 1) {
    canvas.drawLine(Offset(charX - size0 * 0.18, body.bottom), Offset(charX - size0 * 0.18 + legPhase * size0 * 0.15, ground), leg);
    canvas.drawLine(Offset(charX + size0 * 0.18, body.bottom), Offset(charX + size0 * 0.18 - legPhase * size0 * 0.15, ground), leg);
  }
}

void _snake(_Ctx c) {
  final box = c.box;
  final canvas = c.canvas;
  final speed = box.height * 0.8 / c.look;
  final headScreenY = box.top + box.height * 0.68;
  final turns = c.actionTimes();
  final start = c.result.notes.isEmpty ? c.songUs - 4000000 : c.result.notes.first.note.timeUs - chartLeadInUs;
  Offset worldAt(int t) {
    var x = 0.0;
    var dir = 1.0;
    var prev = start;
    for (final tt in turns) {
      if (tt <= start) continue;
      if (tt >= t) break;
      x += dir * (tt - prev) * speed;
      dir = -dir;
      prev = tt;
    }
    x += dir * (t - prev) * speed;
    final limit = box.width * 0.42;
    final period = 4 * limit;
    var m = (x + limit) % period;
    if (m < 0) m += period;
    final folded = m < 2 * limit ? m - limit : 3 * limit - m;
    return Offset(folded, -(t - start) * speed);
  }

  final head = worldAt(c.songUs);
  Offset toScreen(Offset w) => Offset(box.center.dx + w.dx, headScreenY + (w.dy - head.dy));
  canvas.save();
  canvas.clipRect(box);
  final ideal = Paint()..color = _a(c.color, 0.5);
  for (final n in c.result.notes) {
    final dt = n.note.timeUs - c.songUs;
    if (dt < -1500000 || dt > c.look) continue;
    final p = toScreen(Offset(worldAt(n.note.timeUs).dx, -(n.note.timeUs - start) * speed));
    final miss = n.judgement == Judgement.miss && dt < -goodWindowUs;
    final done = c.hitDone(n);
    final r = c.unit * (done ? 3 : 4);
    final paint = miss ? (Paint()..color = _a(_missColor, c.opacity)) : (done ? (Paint()..color = _a(c.judgementColor(n.judgement!), 0.8)) : ideal);
    final diamond = Path()
      ..moveTo(p.dx, p.dy - r)
      ..lineTo(p.dx + r, p.dy)
      ..lineTo(p.dx, p.dy + r)
      ..lineTo(p.dx - r, p.dy)
      ..close();
    canvas.drawPath(diamond, paint);
    if (done) _burst(c, toScreen(worldAt(n.tapUs!)), c.unit * 8, n.judgement!, c.songUs - n.tapUs!);
  }
  final trail = Path();
  const stepUs = 20000;
  final from = math.max(start, c.songUs - 2400000);
  var first = true;
  for (var t = from; t <= c.songUs; t += stepUs) {
    final p = toScreen(worldAt(t));
    if (first) {
      trail.moveTo(p.dx, p.dy);
      first = false;
    } else {
      trail.lineTo(p.dx, p.dy);
    }
  }
  final hp = toScreen(head);
  trail.lineTo(hp.dx, hp.dy);
  canvas.drawPath(
    trail,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = c.unit * 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..shader = ui.Gradient.linear(Offset(hp.dx, box.bottom), hp, <Color>[_a(c.accent, 0), c.accent]),
  );
  canvas.drawCircle(hp, c.unit * 5.5, Paint()..color = c.color);
  canvas.drawCircle(hp, c.unit * 3, Paint()..color = c.accent);
  canvas.restore();
}

TextPainter _text(String text, double size, Color color, {FontWeight weight = FontWeight.w800, double spacing = 0}) {
  return TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Inter',
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: spacing,
        fontFeatures: const <ui.FontFeature>[ui.FontFeature.tabularFigures()],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
}

String judgementLabel(Judgement j) => switch (j) {
      Judgement.perfect => 'PERFECT',
      Judgement.great => 'GREAT',
      Judgement.good => 'GOOD',
      Judgement.miss => 'MISS',
    };

void _hud(_Ctx c) {
  final stats = c.result.statsAt(c.songUs);
  final box = c.box;
  final canvas = c.canvas;
  final fs = math.max(9.0, box.width * 0.045);
  final score = _text(stats.score.toString().padLeft(6, '0'), fs, c.color, spacing: fs * 0.05);
  score.paint(canvas, Offset(box.left + fs * 0.4, box.top + fs * 0.3));
  if (stats.judged > 0) {
    final acc = _text('${(stats.accuracy * 100).toStringAsFixed(1)}%', fs * 0.8, _a(c.color, 0.75), weight: FontWeight.w700);
    acc.paint(canvas, Offset(box.right - acc.width - fs * 0.4, box.top + fs * 0.35));
  }
  if (stats.combo >= 2) {
    final last = stats.last;
    final bump = last != null && last.judgement != Judgement.miss ? 1 - ((c.songUs - last.timeUs) / 150000).clamp(0.0, 1.0) : 0.0;
    final combo = _text('${stats.combo}', fs * (1.5 + 0.25 * bump), c.accent);
    final label = _text('COMBO', fs * 0.5, _a(c.color, 0.7), weight: FontWeight.w700, spacing: fs * 0.12);
    final y = box.top + fs * 0.2;
    combo.paint(canvas, Offset(box.center.dx - combo.width / 2, y));
    label.paint(canvas, Offset(box.center.dx - label.width / 2, y + combo.height * 0.92));
  }
  final last = stats.last;
  if (last != null) {
    final since = c.songUs - last.timeUs;
    if (since >= 0 && since < 450000) {
      final k = since / 450000;
      final pop = _text(judgementLabel(last.judgement), fs * (1.05 + 0.25 * (1 - _ease(k * 3))), _a(c.judgementColor(last.judgement), 1 - k * k),
          spacing: fs * 0.08);
      pop.paint(canvas, Offset(box.center.dx - pop.width / 2, box.top + box.height * 0.3 - k * fs * 0.6));
    }
  }
}
