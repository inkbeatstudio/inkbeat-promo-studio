import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show TextSelection;
import 'package:project_core/project_core.dart';

const String syncFlashLayerType = 'sync_flash';
const Color sceneBackground = Color(0xFF101216);

class SceneAudio {
  SceneAudio(this.features, {this.tempo});

  final AudioFeatures features;
  final TempoEstimate? tempo;
  List<OnsetEvent>? _onsets;

  List<OnsetEvent> get onsets => _onsets ??= detectOnsets(features);
  final Map<String, Float32List> _smoothed = <String, Float32List>{};

  Float32List smoothed(double attackMs, double releaseMs) => _smoothed.putIfAbsent(
        '${attackMs.round()}|${releaseMs.round()}',
        () => smoothBands(features, attackMs: attackMs, releaseMs: releaseMs),
      );

  double bandValue(Float32List data, double band, int songUs) {
    final f = features;
    if (f.frames == 0) return 0;
    final pos = (songUs * featureRate / microsPerSecond).clamp(0.0, (f.frames - 1).toDouble());
    final i0 = pos.floor();
    final i1 = math.min(f.frames - 1, i0 + 1);
    final ft = pos - i0;
    final b = band.clamp(0.0, featureBands - 1.0);
    final b0 = b.floor();
    final b1 = math.min(featureBands - 1, b0 + 1);
    final fb = b - b0;
    double at(int i, int k) => data[i * featureBands + k];
    final a = at(i0, b0) * (1 - fb) + at(i0, b1) * fb;
    final c = at(i1, b0) * (1 - fb) + at(i1, b1) * fb;
    return a * (1 - ft) + c * ft;
  }
}

class SceneImages {
  SceneImages(this.byAssetId);

  final Map<String, ui.Image> byAssetId;

  void dispose() {
    for (final image in byAssetId.values) {
      image.dispose();
    }
    byAssetId.clear();
  }
}

bool isStaticScene(Project project) {
  for (final layer in project.layers) {
    if (layer is UnknownLayer) return false;
    if (layer.startUs > 0 || layer.endUs < project.durationUs) return false;
    if (layer is VisualizerLayer || layer is LyricsLayer || layer is EffectLayer || layer is RhythmLayer) return false;
    if (transformOf(layer)?.isAnimated ?? false) return false;
  }
  return true;
}

Future<SceneImages> loadSceneImages(Project project, ProjectStore store, {int? maxWidth, int? maxHeight}) async {
  final out = <String, ui.Image>{};
  final targetW = maxWidth ?? project.canvas.width;
  final targetH = maxHeight ?? project.canvas.height;
  for (final layer in project.layers.whereType<ImageLayer>()) {
    if (out.containsKey(layer.assetId)) continue;
    final asset = project.assetById(layer.assetId);
    if (asset == null) continue;
    final bytes = await store.assetFile(project, asset).readAsBytes();
    out[layer.assetId] = await decodeImageForCanvas(bytes, targetW, targetH);
  }
  return SceneImages(out);
}

Future<ui.Image> decodeImageForCanvas(Uint8List bytes, int canvasWidth, int canvasHeight) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  try {
    final w = descriptor.width;
    final h = descriptor.height;
    final scale = math.min(1.0, math.max(canvasWidth / w, canvasHeight / h));
    final codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (w * scale).round()),
      targetHeight: math.max(1, (h * scale).round()),
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  } finally {
    descriptor.dispose();
    buffer.dispose();
  }
}

Future<ui.Image> decodeImageFile(File file, int canvasWidth, int canvasHeight) async =>
    decodeImageForCanvas(await file.readAsBytes(), canvasWidth, canvasHeight);

void paintFrame(ui.Canvas canvas, ui.Size size, Project project, int frame, SceneImages images,
    {SceneAudio? audio, bool saver = false}) {
  final timeUs = project.canvas.fps.frameStartUs(frame);
  final full = Offset.zero & size;
  canvas.save();
  canvas.clipRect(full);
  canvas.drawRect(full, Paint()..color = sceneBackground);
  for (final layer in project.layersByZ) {
    if (!layer.activeAt(timeUs)) continue;
    switch (layer) {
      case final ImageLayer l:
        final image = images.byAssetId[l.assetId];
        if (image != null) {
          _paintImage(canvas, size, image, l.fit, l.transform.at(l.localTime(timeUs)), l.mask, l.blur, saver: saver);
        }
      case final TextLayer l:
        paintTextLayer(canvas, size, l, l.transform.at(l.localTime(timeUs)));
      case final ShapeLayer l:
        paintShapeLayer(canvas, size, l, l.transform.at(l.localTime(timeUs)));
      case final LyricsLayer l:
        paintLyrics(canvas, size, l, l.transform.at(l.localTime(timeUs)), (project.audio?.sourceStartUs ?? 0) + timeUs);
      case final EffectLayer l:
        paintEffect(canvas, size, l, l.transform.at(l.localTime(timeUs)), l.localTime(timeUs), saver: saver);
      case final RhythmLayer l:
        paintRhythm(canvas, size, l, l.transform.at(l.localTime(timeUs)), (project.audio?.sourceStartUs ?? 0) + timeUs, audio);
      case final VisualizerLayer l:
        paintVisualizer(canvas, size, l, l.transform.at(l.localTime(timeUs)), l.localTime(timeUs),
            (project.audio?.sourceStartUs ?? 0) + timeUs, audio);
      case final UnknownLayer l:
        if (l.type == syncFlashLayerType && syncFlashActive(project, l, frame)) {
          canvas.drawRect(full, Paint()..color = const Color(0xFFFFFFFF));
        }
    }
  }
  canvas.restore();
}

void _applyTransform(ui.Canvas canvas, ui.Offset pivot, ResolvedTransform t) {
  canvas.translate(pivot.dx, pivot.dy);
  if (t.rotation != 0) canvas.rotate(t.rotation * math.pi / 180);
  if (t.scale != 1) canvas.scale(t.scale);
  canvas.translate(-pivot.dx, -pivot.dy);
}

void _paintImage(ui.Canvas canvas, ui.Size size, ui.Image image, ImageFit fit, ResolvedTransform t, ImageMask mask, double blur,
    {bool saver = false}) {
  final opacity = t.opacity.clamp(0.0, 1.0);
  if (opacity <= 0) return;
  final iw = image.width.toDouble();
  final ih = image.height.toDouble();
  final scale = fit == ImageFit.cover
      ? math.max(size.width / iw, size.height / ih)
      : math.min(size.width / iw, size.height / ih);
  final dw = iw * scale;
  final dh = ih * scale;
  final cx = t.x * size.width;
  final cy = t.y * size.height;
  final dst = Rect.fromLTWH(cx - dw / 2, cy - dh / 2, dw, dh);
  canvas.save();
  _applyTransform(canvas, Offset(cx, cy), t);
  switch (mask) {
    case ImageMask.none:
      break;
    case ImageMask.circle:
      final r = math.min(math.min(dw, dh), math.min(size.width, size.height) / math.max(t.scale, 0.05)) / 2;
      canvas.clipPath(Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r)));
    case ImageMask.rounded:
      final vis = dst.intersect(Rect.fromCenter(center: Offset(cx, cy), width: size.width / math.max(t.scale, 0.05), height: size.height / math.max(t.scale, 0.05)));
      canvas.clipRRect(RRect.fromRectAndRadius(vis, Radius.circular(math.min(vis.width, vis.height) * 0.06)));
  }
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, iw, ih),
    dst,
    Paint()
      ..filterQuality = saver ? FilterQuality.low : FilterQuality.high
      ..isAntiAlias = true
      ..color = Color.fromRGBO(255, 255, 255, opacity)
      ..imageFilter = blur > 0 && !saver
          ? ui.ImageFilter.blur(
              sigmaX: blur * math.min(size.width, size.height) / 25 / math.max(t.scale, 0.05),
              sigmaY: blur * math.min(size.width, size.height) / 25 / math.max(t.scale, 0.05),
            )
          : null,
  );
  canvas.restore();
}

void paintShapeLayer(ui.Canvas canvas, ui.Size size, ShapeLayer layer, ResolvedTransform t) {
  final opacity = t.opacity.clamp(0.0, 1.0);
  if (opacity <= 0) return;
  final w = layer.width * size.width;
  final h = layer.height * size.height;
  final cx = t.x * size.width;
  final cy = t.y * size.height;
  final rect = Rect.fromCenter(center: Offset(cx, cy), width: w, height: h);
  final paint = Paint()..isAntiAlias = true;
  final c2 = layer.color2;
  if (c2 == null) {
    paint.color = Color(layer.color).withValues(alpha: Color(layer.color).a * opacity);
  } else {
    paint.shader = ui.Gradient.linear(
      rect.topCenter,
      rect.bottomCenter,
      <Color>[
        Color(layer.color).withValues(alpha: Color(layer.color).a * opacity),
        Color(c2).withValues(alpha: Color(c2).a * opacity),
      ],
    );
  }
  canvas.save();
  _applyTransform(canvas, Offset(cx, cy), t);
  switch (layer.kind) {
    case ShapeKind.rectangle:
      final r = layer.radius * math.min(w, h);
      if (r <= 0) {
        canvas.drawRect(rect, paint);
      } else {
        canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)), paint);
      }
    case ShapeKind.ellipse:
      canvas.drawOval(rect, paint);
  }
  canvas.restore();
}

double _shape(double v, double sensitivity) {
  final x = ((v - 0.2) / 0.8).clamp(0.0, 1.0);
  return (math.pow(x, 1.3) * sensitivity).clamp(0.0, 1.0).toDouble();
}

Color _withOpacity(int argb, double opacity) {
  final c = Color(argb);
  return c.withValues(alpha: c.a * opacity);
}

void paintVisualizer(
  ui.Canvas canvas,
  ui.Size size,
  VisualizerLayer layer,
  ResolvedTransform t,
  int localUs,
  int songUs,
  SceneAudio? audio,
) {
  final opacity = t.opacity.clamp(0.0, 1.0);
  if (opacity <= 0) return;
  final w = layer.width * size.width;
  final h = layer.height * size.height;
  final c = Offset(t.x * size.width, t.y * size.height);
  final box = Rect.fromCenter(center: c, width: w, height: h);
  final n = layer.bands;
  final smoothed = audio?.smoothed(layer.attackMs, layer.releaseMs);
  double value(int i) {
    if (audio == null || smoothed == null) return 0.08 + 0.05 * (1 + math.sin(i * 1.7)) / 2;
    final band = n <= 1 ? 0.0 : i * (featureBands - 1) / (n - 1);
    return _shape(audio.bandValue(smoothed, band, songUs), layer.sensitivity);
  }

  final color = _withOpacity(layer.color, opacity);
  final color2 = layer.color2 == null ? null : _withOpacity(layer.color2!, opacity);
  canvas.save();
  _applyTransform(canvas, c, t);
  switch (layer.style) {
    case VisualizerStyle.bars:
    case VisualizerStyle.mirror:
      final paint = Paint()..isAntiAlias = true;
      if (color2 != null) {
        paint.shader = ui.Gradient.linear(box.bottomCenter, box.topCenter, <Color>[color, color2]);
      } else {
        paint.color = color;
      }
      final slot = w / n;
      final barW = math.max(1.0, slot * layer.thickness);
      for (var i = 0; i < n; i++) {
        final v = value(i);
        final bh = math.max(barW, v * h);
        final x = box.left + slot * (i + 0.5) - barW / 2;
        final r = layer.style == VisualizerStyle.bars
            ? Rect.fromLTWH(x, box.bottom - bh, barW, bh)
            : Rect.fromLTWH(x, c.dy - bh / 2, barW, bh);
        canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(barW / 2)), paint);
      }
    case VisualizerStyle.circle:
      final radius = math.min(w, h) / 2;
      final r0 = radius * 0.64;
      final maxLen = radius * 0.36;
      final stroke = math.max(1.0, 2 * math.pi * r0 / n * layer.thickness);
      final paint = Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke
        ..color = color;
      for (var i = 0; i < n; i++) {
        final v = value(i);
        final a = -math.pi / 2 + 2 * math.pi * i / n;
        final dir = Offset(math.cos(a), math.sin(a));
        final len = math.max(stroke * 0.5, v * maxLen);
        if (color2 != null) paint.color = Color.lerp(color, color2, v) ?? color;
        canvas.drawLine(c + dir * r0, c + dir * (r0 + len), paint);
      }
    case VisualizerStyle.wave:
      const points = 96;
      const spanUs = 2 * microsPerSecond;
      final top = <Offset>[];
      final bottom = <Offset>[];
      final minAmp = math.max(1.0, h * 0.02 * layer.thickness);
      for (var j = 0; j < points; j++) {
        final x = box.left + w * j / (points - 1);
        final at = songUs - ((1 - j / (points - 1)) * spanUs).round();
        final raw = audio == null ? 0.15 + 0.1 * math.sin(j * 0.4) : audio.features.rmsAt(at);
        final amp = math.max(minAmp, (raw * layer.sensitivity).clamp(0.0, 1.0) * h / 2);
        top.add(Offset(x, c.dy - amp));
        bottom.add(Offset(x, c.dy + amp));
      }
      final path = Path()..moveTo(top.first.dx, top.first.dy);
      for (final p in top.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      for (final p in bottom.reversed) {
        path.lineTo(p.dx, p.dy);
      }
      path.close();
      final paint = Paint()..isAntiAlias = true;
      if (color2 != null) {
        paint.shader = ui.Gradient.linear(box.centerLeft, box.centerRight, <Color>[color2, color]);
      } else {
        paint.color = color;
      }
      canvas.drawPath(path, paint);
    case VisualizerStyle.pulse:
      var bass = 0.0;
      for (var i = 0; i < 4; i++) {
        bass += audio == null || smoothed == null ? 0.3 : _shape(audio.bandValue(smoothed, i.toDouble(), songUs), layer.sensitivity);
      }
      bass /= 4;
      final radius = math.min(w, h) / 2 * (0.7 + 0.3 * bass);
      final paint = Paint()..isAntiAlias = true;
      if (color2 != null) {
        paint.shader = ui.Gradient.radial(c, radius, <Color>[color, color2]);
      } else {
        paint.color = color;
      }
      canvas.drawCircle(c, radius, paint);
    case VisualizerStyle.progress:
      final bh = math.max(2.0, h);
      final track = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w, height: bh), Radius.circular(bh / 2));
      canvas.drawRRect(track, Paint()..color = color.withValues(alpha: color.a * 0.3));
      final frac = layer.durationUs <= 0 ? 0.0 : (localUs / layer.durationUs).clamp(0.0, 1.0);
      if (frac > 0) {
        final fill = RRect.fromRectAndRadius(
          Rect.fromLTWH(c.dx - w / 2, c.dy - bh / 2, math.max(bh, w * frac), bh),
          Radius.circular(bh / 2),
        );
        canvas.drawRRect(fill, Paint()..color = color2 ?? color);
      }
  }
  canvas.restore();
}

double _hash01(int seed, int i, int k) {
  var x = (seed * 73856093) ^ (i * 19349663) ^ (k * 83492791);
  x &= 0x7fffffff;
  x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
  x ^= x >> 16;
  return (x & 0xffffff) / 0x1000000;
}

double _frac(double v) => v - v.floorToDouble();

void paintEffect(ui.Canvas canvas, ui.Size size, EffectLayer fx, ResolvedTransform t, int localUs, {bool saver = false}) {
  final density = saver ? 0.45 : 1.0;
  final opacity = (t.opacity * fx.intensity).clamp(0.0, 1.0);
  if (opacity <= 0 && fx.kind != EffectKind.grain) return;
  final w = size.width;
  final h = size.height;
  final sec = localUs / microsPerSecond * fx.speed;
  final base = Color(fx.color);
  final unit = math.max(1.0, math.min(w, h) / 540);
  switch (fx.kind) {
    case EffectKind.grain:
      final frame = localUs ~/ 41667;
      final count = (fx.intensity * 1800 * density * (w * h) / (1080 * 1920)).round().clamp(0, 6000);
      if (count == 0) return;
      final light = Float32List(count * 2);
      final dark = Float32List(count * 2);
      for (var i = 0; i < count; i++) {
        light[i * 2] = _hash01(fx.seed + frame, i, 1) * w;
        light[i * 2 + 1] = _hash01(fx.seed + frame, i, 2) * h;
        dark[i * 2] = _hash01(fx.seed + frame, i, 3) * w;
        dark[i * 2 + 1] = _hash01(fx.seed + frame, i, 4) * h;
      }
      final a = 0.22 * fx.intensity * t.opacity;
      canvas.drawRawPoints(ui.PointMode.points, light, Paint()
        ..strokeWidth = unit * 1.4
        ..color = Color.fromRGBO(255, 255, 255, a));
      canvas.drawRawPoints(ui.PointMode.points, dark, Paint()
        ..strokeWidth = unit * 1.4
        ..color = Color.fromRGBO(0, 0, 0, a));
    case EffectKind.rain:
      final count = ((40 + 260 * fx.intensity) * density).round();
      final paint = Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = unit * 1.6
        ..color = base.withValues(alpha: base.a * 0.45 * t.opacity);
      for (var i = 0; i < count; i++) {
        final v = 0.8 + 0.6 * _hash01(fx.seed, i, 2);
        final y = _frac(_hash01(fx.seed, i, 1) + sec * v * 1.3);
        final x = _frac(_hash01(fx.seed, i, 0) + y * 0.12);
        final len = h * (0.025 + 0.035 * _hash01(fx.seed, i, 3));
        final p = Offset(x * w, y * h);
        canvas.drawLine(p, p - Offset(len * 0.12, len), paint);
      }
    case EffectKind.snow:
      final count = ((30 + 220 * fx.intensity) * density).round();
      final paint = Paint()..isAntiAlias = true;
      for (var i = 0; i < count; i++) {
        final r = _hash01(fx.seed, i, 2);
        final y = _frac(_hash01(fx.seed, i, 1) + sec * 0.07 * (0.5 + r));
        final x = _frac(_hash01(fx.seed, i, 0) + 0.015 * math.sin(sec * 1.3 + i));
        paint.color = base.withValues(alpha: base.a * (0.45 + 0.45 * r) * t.opacity);
        canvas.drawCircle(Offset(x * w, y * h), unit * (1.2 + 3.2 * r), paint);
      }
    case EffectKind.dust:
      final count = ((12 + 70 * fx.intensity) * density).round();
      final paint = Paint()..isAntiAlias = true;
      for (var i = 0; i < count; i++) {
        final r = _hash01(fx.seed, i, 2);
        final x = _frac(_hash01(fx.seed, i, 0) + sec * 0.012 * (r - 0.5));
        final y = _frac(_hash01(fx.seed, i, 1) - sec * 0.01 * (0.3 + r));
        final tw = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(sec * 2.2 + i * 1.7));
        paint.color = base.withValues(alpha: base.a * tw * t.opacity);
        canvas.drawCircle(Offset(x * w, y * h), unit * (0.8 + 1.8 * r), paint);
      }
    case EffectKind.fog:
      for (var i = 0; i < 6; i++) {
        final cx = (_frac(_hash01(fx.seed, i, 0) + sec * 0.012 * (0.5 + _hash01(fx.seed, i, 3))) * 1.6 - 0.3) * w;
        final cy = (0.25 + 0.7 * _hash01(fx.seed, i, 1)) * h;
        final radius = (0.45 + 0.4 * _hash01(fx.seed, i, 2)) * w;
        final c = Offset(cx, cy);
        canvas.drawCircle(
          c,
          radius,
          Paint()
            ..shader = ui.Gradient.radial(c, radius, <Color>[
              base.withValues(alpha: base.a * 0.28 * opacity),
              base.withValues(alpha: 0),
            ]),
        );
      }
    case EffectKind.lightLeak:
      for (var i = 0; i < 3; i++) {
        final phase = sec * 0.05 * (0.6 + 0.4 * _hash01(fx.seed, i, 3)) + _hash01(fx.seed, i, 0);
        final cx = (math.sin(phase * 2 * math.pi) * 0.6 + 0.5) * w;
        final cy = (0.15 + 0.7 * _hash01(fx.seed, i, 1)) * h;
        final radius = (0.5 + 0.4 * _hash01(fx.seed, i, 2)) * w;
        final pulse = 0.6 + 0.4 * math.sin(sec * 0.7 + i * 2.1);
        final c = Offset(cx, cy);
        canvas.drawCircle(
          c,
          radius,
          Paint()
            ..blendMode = BlendMode.screen
            ..shader = ui.Gradient.radial(c, radius, <Color>[
              base.withValues(alpha: base.a * 0.45 * opacity * pulse),
              base.withValues(alpha: 0),
            ]),
        );
      }
    case EffectKind.vignette:
      final rect = Offset.zero & size;
      final radius = math.sqrt(w * w + h * h) / 2;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(
            rect.center,
            radius,
            <Color>[const Color(0x00000000), const Color(0x00000000), Color.fromRGBO(0, 0, 0, 0.9 * opacity)],
            <double>[0, 0.55, 1],
          ),
      );
  }
}

List<OnsetEvent> _demoOnsets(int fromUs, int toUs) {
  final out = <OnsetEvent>[];
  const step = 500000;
  for (var t = (fromUs ~/ step) * step; t <= toUs; t += step) {
    out.add(OnsetEvent(t, 0.8, _hash01(7, t ~/ step, 1)));
  }
  return out;
}

Iterable<OnsetEvent> _onsetsBetween(SceneAudio? audio, int fromUs, int toUs, double minStrength) {
  if (audio == null) return _demoOnsets(fromUs, toUs);
  return audio.onsets.where((o) => o.timeUs >= fromUs && o.timeUs <= toUs && o.strength >= minStrength);
}

List<int> _beatsAround(SceneAudio? audio, int fromUs, int toUs) {
  final tempo = audio?.tempo;
  if (tempo != null) return tempo.beatsBetween(fromUs, toUs);
  if (audio != null) return audio.onsets.where((o) => o.strength >= 0.4 && o.timeUs >= fromUs && o.timeUs < toUs).map((o) => o.timeUs).toList();
  final out = <int>[];
  for (var t = (fromUs ~/ 500000) * 500000; t < toUs; t += 500000) {
    if (t >= fromUs) out.add(t);
  }
  return out;
}

void paintRhythm(ui.Canvas canvas, ui.Size size, RhythmLayer layer, ResolvedTransform t, int songUs, SceneAudio? audio) {
  final opacity = t.opacity.clamp(0.0, 1.0);
  if (opacity <= 0) return;
  final w = layer.width * size.width;
  final h = layer.height * size.height;
  final c = Offset(t.x * size.width, t.y * size.height);
  final box = Rect.fromCenter(center: c, width: w, height: h);
  final look = (layer.lookaheadMs * 1000).round();
  final minStrength = (0.6 - 0.5 * layer.sensitivity).clamp(0.05, 1.0);
  final color = _withOpacity(layer.color, opacity);
  final accent = _withOpacity(layer.accentColor, opacity);
  canvas.save();
  _applyTransform(canvas, c, t);
  switch (layer.game) {
    case RhythmGame.tiles:
      final lanes = layer.lanes;
      final laneW = w / lanes;
      final hitY = box.bottom - h * 0.12;
      final travel = hitY - box.top;
      final line = Paint()
        ..color = color.withValues(alpha: color.a * 0.18)
        ..strokeWidth = math.max(1.0, w / 400);
      for (var i = 1; i < lanes; i++) {
        final x = box.left + laneW * i;
        canvas.drawLine(Offset(x, box.top), Offset(x, box.bottom), line);
      }
      canvas.drawLine(Offset(box.left, hitY), Offset(box.right, hitY), Paint()
        ..color = accent
        ..strokeWidth = math.max(2.0, h / 150));
      final tileH = h * 0.06;
      final tile = Paint()..isAntiAlias = true;
      for (final o in _onsetsBetween(audio, songUs - 250000, songUs + look, minStrength)) {
        final lane = (o.centroid * lanes).floor().clamp(0, lanes - 1);
        final dt = o.timeUs - songUs;
        final x = box.left + laneW * lane + laneW * 0.07;
        if (dt >= 0) {
          final y = hitY - travel * dt / look;
          tile.color = Color.lerp(color, accent, (1 - dt / look).clamp(0.0, 1.0) * 0.4) ?? color;
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y - tileH, laneW * 0.86, tileH), Radius.circular(tileH * 0.25)), tile);
        } else {
          final a = (1 + dt / 250000).clamp(0.0, 1.0);
          tile.color = accent.withValues(alpha: accent.a * a);
          final grow = 1 + (1 - a) * 0.4;
          final r = Rect.fromCenter(center: Offset(x + laneW * 0.43, hitY - tileH / 2), width: laneW * 0.86 * grow, height: tileH * grow);
          canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(tileH * 0.25)), tile);
        }
      }
    case RhythmGame.jump:
      final ground = box.bottom - h * 0.1;
      final radius = math.min(w, h) * 0.07;
      final beats = _beatsAround(audio, songUs - 4 * microsPerSecond, songUs + look + 4 * microsPerSecond);
      var b0 = songUs - 500000;
      var b1 = songUs + 500000;
      for (var i = 0; i < beats.length - 1; i++) {
        if (beats[i] <= songUs && songUs < beats[i + 1]) {
          b0 = beats[i];
          b1 = beats[i + 1];
          break;
        }
      }
      final u = ((songUs - b0) / math.max(1, b1 - b0)).clamp(0.0, 1.0);
      final lift = 4 * u * (1 - u) * h * 0.55;
      final squash = u < 0.08 || u > 0.92 ? 0.78 : 1.0;
      canvas.drawLine(Offset(box.left, ground), Offset(box.right, ground), Paint()
        ..color = color.withValues(alpha: color.a * 0.5)
        ..strokeWidth = math.max(2.0, h / 160));
      final dot = Paint()..color = accent;
      for (final b in beats) {
        final dx = (b - songUs) / look * (w / 2);
        if (dx.abs() > w / 2) continue;
        canvas.drawCircle(Offset(c.dx + dx, ground + radius * 0.6), radius * 0.18, dot);
      }
      final ballCenter = Offset(c.dx, ground - radius * squash - lift);
      canvas.drawOval(
        Rect.fromCenter(center: ballCenter, width: radius * 2 / squash, height: radius * 2 * squash),
        Paint()..color = accent,
      );
      canvas.drawOval(
        Rect.fromCenter(center: Offset(c.dx, ground + 2), width: radius * (1.6 - lift / h), height: radius * 0.3),
        Paint()..color = const Color(0x55000000),
      );
    case RhythmGame.runner:
      final ground = box.bottom - h * 0.2;
      final charX = box.left + w * 0.25;
      final size0 = math.min(w, h) * 0.09;
      final speed = w * 0.75 / look;
      final stripe = Paint()
        ..color = color.withValues(alpha: color.a * 0.25)
        ..strokeWidth = math.max(1.5, h / 200);
      canvas.drawLine(Offset(box.left, ground), Offset(box.right, ground), Paint()
        ..color = color
        ..strokeWidth = math.max(2.0, h / 150));
      final stripeStep = w / 8;
      final offset = (songUs * speed) % stripeStep;
      for (var x = box.left - offset; x < box.right; x += stripeStep) {
        if (x < box.left) continue;
        canvas.drawLine(Offset(x, ground + h * 0.05), Offset(x - stripeStep * 0.3, ground + h * 0.12), stripe);
      }
      var jump = 0.0;
      final obstacle = Paint()..color = color;
      for (final o in _onsetsBetween(audio, songUs - 600000, songUs + look, minStrength)) {
        final dt = o.timeUs - songUs;
        final x = charX + dt * speed;
        if (x > box.right || x < box.left - size0) continue;
        final oh = h * (0.07 + 0.09 * o.strength);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x - size0 * 0.35, ground - oh, size0 * 0.7, oh), Radius.circular(size0 * 0.12)),
          obstacle,
        );
        if (dt.abs() < 260000) {
          final uu = ((dt + 260000) / 520000).clamp(0.0, 1.0);
          final k = 1 - uu;
          jump = math.max(jump, 4 * k * (1 - k) * h * 0.32);
        }
      }
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(charX - size0 / 2, ground - size0 - jump, size0, size0),
          Radius.circular(size0 * 0.25),
        ),
        Paint()..color = accent,
      );
  }
  canvas.restore();
}

List<(int, int)> _wordRanges(String text, List<LyricWord> words, bool upper) {
  final hay = text;
  final out = <(int, int)>[];
  var cursor = 0;
  for (final w in words) {
    final needle = upper ? w.text.toUpperCase() : w.text;
    var at = hay.indexOf(needle, cursor);
    if (at < 0) at = cursor;
    final end = math.min(hay.length, at + needle.length);
    out.add((at, end));
    cursor = end;
  }
  return out;
}

void paintLyrics(ui.Canvas canvas, ui.Size size, LyricsLayer layer, ResolvedTransform t, int songUs) {
  final idx = activeLyricIndex(layer.lines, songUs);
  if (idx == null) return;
  final line = layer.lines[idx];
  final a = layer.style;
  final upper = a.uppercase;
  final text = upper ? line.text.toUpperCase() : line.text;
  if (text.isEmpty) return;
  const fadeUs = 150000;
  final fadeIn = ((songUs - line.startUs) / fadeUs).clamp(0.0, 1.0);
  final fadeOut = ((line.endUs - songUs) / fadeUs).clamp(0.0, 1.0);
  final opacity = (t.opacity * math.min(fadeIn, fadeOut)).clamp(0.0, 1.0);
  if (opacity <= 0) return;
  final fontSize = a.size * size.height;
  final baseStyle = textStyleFor(a, size.height);
  final words = line.effectiveWords();
  final ranges = _wordRanges(text, words, upper);
  TextSpan span;
  if (layer.mode == LyricsMode.words && words.isNotEmpty) {
    final children = <TextSpan>[];
    var cursor = 0;
    for (var i = 0; i < ranges.length; i++) {
      final (s0, e0) = ranges[i];
      if (s0 > cursor) children.add(TextSpan(text: text.substring(cursor, s0)));
      final shown = words[i].startUs <= songUs;
      children.add(TextSpan(text: text.substring(s0, e0), style: shown ? null : const TextStyle(color: Color(0x00000000), shadows: <Shadow>[])));
      cursor = e0;
    }
    if (cursor < text.length) children.add(TextSpan(text: text.substring(cursor)));
    span = TextSpan(style: baseStyle, children: children);
  } else {
    span = TextSpan(text: text, style: baseStyle);
  }
  final maxW = math.max(1.0, size.width * a.maxWidth);
  final painter = TextPainter(text: span, textAlign: _align(a.align), textDirection: TextDirection.ltr, maxLines: 3, ellipsis: '…')
    ..layout(maxWidth: maxW);
  final center = Offset(t.x * size.width, t.y * size.height);
  final origin = center - Offset(painter.width / 2, painter.height / 2);
  canvas.save();
  _applyTransform(canvas, center, t);
  canvas.saveLayer(Rect.fromCenter(center: center, width: size.width * 2, height: size.height), Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
  final box = a.box;
  if (box != null) {
    final padV = box.padding * fontSize;
    final panel = Rect.fromLTWH(origin.dx - padV * 1.5, origin.dy - padV, painter.width + padV * 3, painter.height + padV * 2);
    canvas.drawRRect(RRect.fromRectAndRadius(panel, Radius.circular(box.radius * fontSize)), Paint()..color = Color(box.color));
  }
  painter.paint(canvas, origin);
  if (layer.mode == LyricsMode.karaoke && words.isNotEmpty) {
    final clip = Path();
    for (var i = 0; i < ranges.length; i++) {
      final w = words[i];
      if (w.startUs > songUs) break;
      final (s0, e0) = ranges[i];
      if (e0 <= s0) continue;
      final f = w.endUs <= songUs ? 1.0 : ((songUs - w.startUs) / math.max(1, w.endUs - w.startUs)).clamp(0.0, 1.0);
      for (final b in painter.getBoxesForSelection(TextSelection(baseOffset: s0, extentOffset: e0))) {
        clip.addRect(Rect.fromLTRB(origin.dx + b.left, origin.dy + b.top - fontSize * 0.2, origin.dx + b.left + (b.right - b.left) * f,
            origin.dy + b.bottom + fontSize * 0.2));
      }
    }
    final hl = TextPainter(
      text: TextSpan(text: text, style: textStyleFor(a.copyWith(color: layer.highlightColor), size.height, withShadow: false)),
      textAlign: _align(a.align),
      textDirection: TextDirection.ltr,
      maxLines: 3,
      ellipsis: '…',
    )..layout(maxWidth: maxW);
    canvas.save();
    canvas.clipPath(clip);
    hl.paint(canvas, origin);
    canvas.restore();
    hl.dispose();
  }
  if (layer.showNext && idx + 1 < layer.lines.length) {
    final next = layer.lines[idx + 1];
    final nextText = upper ? next.text.toUpperCase() : next.text;
    final np = TextPainter(
      text: TextSpan(text: nextText, style: textStyleFor(a.copyWith(size: a.size * 0.75), size.height)),
      textAlign: _align(a.align),
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: maxW);
    final nextOrigin = Offset(center.dx - np.width / 2, origin.dy + painter.height + fontSize * 0.5);
    canvas.saveLayer(Rect.fromLTWH(nextOrigin.dx - 4, nextOrigin.dy - 4, np.width + 8, np.height + 8), Paint()..color = const Color(0x73000000));
    np.paint(canvas, nextOrigin);
    canvas.restore();
    np.dispose();
  }
  canvas.restore();
  canvas.restore();
  painter.dispose();
}

TextAlign _align(TextAlignment a) => switch (a) {
      TextAlignment.left => TextAlign.left,
      TextAlignment.center => TextAlign.center,
      TextAlignment.right => TextAlign.right,
    };

FontWeight _weight(int w) => FontWeight.values[((w ~/ 100) - 1).clamp(0, FontWeight.values.length - 1)];

TextStyle textStyleFor(TextAppearance a, double frameHeight, {Paint? foreground, bool withShadow = true}) {
  final fontSize = a.size * frameHeight;
  final sh = a.shadow;
  return TextStyle(
    fontFamily: a.font,
    fontSize: fontSize,
    fontWeight: _weight(a.weight),
    fontStyle: a.italic ? FontStyle.italic : FontStyle.normal,
    height: a.lineHeight,
    letterSpacing: fontSize * a.letterSpacing,
    color: foreground == null ? Color(a.color) : null,
    foreground: foreground,
    shadows: withShadow && sh != null
        ? <Shadow>[
            Shadow(
              color: Color(sh.color),
              blurRadius: sh.blur * fontSize,
              offset: Offset(sh.dx * fontSize, sh.dy * fontSize),
            ),
          ]
        : null,
  );
}

class TextLayout {
  TextLayout(this.fill, this.stroke, this.panel, this.origin, this.fontSize);

  final TextPainter fill;
  final TextPainter? stroke;
  final Rect panel;
  final Offset origin;
  final double fontSize;

  void dispose() {
    fill.dispose();
    stroke?.dispose();
  }
}

TextLayout? layoutTextLayer(ui.Size size, TextLayer layer, ResolvedTransform t) {
  final a = layer.style;
  final raw = layer.text.trim();
  if (raw.isEmpty) return null;
  final text = a.uppercase ? raw.toUpperCase() : raw;
  final fontSize = a.size * size.height;
  TextPainter painterFor(TextStyle style) => TextPainter(
        text: TextSpan(text: text, style: style),
        textAlign: _align(a.align),
        textDirection: TextDirection.ltr,
        maxLines: 4,
        ellipsis: '…',
      )..layout(maxWidth: math.max(1.0, size.width * a.maxWidth));
  final fill = painterFor(textStyleFor(a, size.height));
  final stroke = a.stroke;
  final strokePainter = stroke == null || stroke.width <= 0
      ? null
      : painterFor(textStyleFor(
          a,
          size.height,
          withShadow: false,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke.width * fontSize
            ..strokeJoin = StrokeJoin.round
            ..color = Color(stroke.color),
        ));
  final box = a.box;
  final padV = box == null ? 0.0 : box.padding * fontSize;
  final padH = padV * 1.5;
  final panelW = fill.width + padH * 2;
  final panelH = fill.height + padV * 2;
  var left = t.x * size.width - panelW / 2;
  var top = t.y * size.height - panelH / 2;
  if (t.scale == 1 && t.rotation == 0) {
    left = left.clamp(0.0, math.max(0.0, size.width - panelW));
    top = top.clamp(0.0, math.max(0.0, size.height - panelH));
  }
  return TextLayout(fill, strokePainter, Rect.fromLTWH(left, top, panelW, panelH), Offset(left + padH, top + padV), fontSize);
}

void paintTextLayer(ui.Canvas canvas, ui.Size size, TextLayer layer, ResolvedTransform t) {
  final opacity = t.opacity.clamp(0.0, 1.0);
  if (opacity <= 0) return;
  final lay = layoutTextLayer(size, layer, t);
  if (lay == null) return;
  final box = layer.style.box;
  final panel = lay.panel;
  final fontSize = lay.fontSize;
  canvas.save();
  _applyTransform(canvas, panel.center, t);
  if (opacity < 1) {
    canvas.saveLayer(panel.inflate(fontSize), Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
  }
  if (box != null) {
    canvas.drawRRect(RRect.fromRectAndRadius(panel, Radius.circular(box.radius * fontSize)), Paint()..color = Color(box.color));
  }
  lay.stroke?.paint(canvas, lay.origin);
  lay.fill.paint(canvas, lay.origin);
  if (opacity < 1) canvas.restore();
  canvas.restore();
  lay.dispose();
}

Rect _scaled(Rect r, Offset pivot, double scale) => Rect.fromCenter(
      center: pivot + (r.center - pivot) * scale,
      width: r.width * scale,
      height: r.height * scale,
    );

Rect? layerBounds(ui.Size size, Layer layer, int timeUs, SceneImages images) {
  if (!layer.activeAt(timeUs)) return null;
  final local = layer.localTime(timeUs);
  switch (layer) {
    case final ImageLayer l:
      final image = images.byAssetId[l.assetId];
      if (image == null) return null;
      final t = l.transform.at(local);
      final iw = image.width.toDouble();
      final ih = image.height.toDouble();
      final scale = l.fit == ImageFit.cover
          ? math.max(size.width / iw, size.height / ih)
          : math.min(size.width / iw, size.height / ih);
      final c = Offset(t.x * size.width, t.y * size.height);
      final full = _scaled(Rect.fromCenter(center: c, width: iw * scale, height: ih * scale), c, t.scale);
      if (l.mask == ImageMask.circle) {
        final side = math.min(math.min(full.width, full.height), math.min(size.width, size.height));
        return Rect.fromCenter(center: c, width: side, height: side);
      }
      return full;
    case final TextLayer l:
      final t = l.transform.at(local);
      final lay = layoutTextLayer(size, l, t);
      if (lay == null) return null;
      final r = _scaled(lay.panel, lay.panel.center, t.scale);
      lay.dispose();
      return r;
    case final ShapeLayer l:
      final t = l.transform.at(local);
      final c = Offset(t.x * size.width, t.y * size.height);
      return _scaled(Rect.fromCenter(center: c, width: l.width * size.width, height: l.height * size.height), c, t.scale);
    case final LyricsLayer l:
      final t = l.transform.at(local);
      final c = Offset(t.x * size.width, t.y * size.height);
      return _scaled(Rect.fromCenter(center: c, width: l.style.maxWidth * size.width, height: l.style.size * size.height * 2.6), c, t.scale);
    case EffectLayer():
      return Offset.zero & size;
    case final RhythmLayer l:
      final t = l.transform.at(local);
      final c = Offset(t.x * size.width, t.y * size.height);
      return _scaled(Rect.fromCenter(center: c, width: l.width * size.width, height: l.height * size.height), c, t.scale);
    case final VisualizerLayer l:
      final t = l.transform.at(local);
      final c = Offset(t.x * size.width, t.y * size.height);
      return _scaled(Rect.fromCenter(center: c, width: l.width * size.width, height: l.height * size.height), c, t.scale);
    case UnknownLayer():
      return null;
  }
}

String? hitTestLayer(ui.Size size, Project project, int timeUs, Offset point, SceneImages images) {
  final layers = project.layersByZ.reversed;
  for (final l in layers) {
    final r = layerBounds(size, l, timeUs, images);
    if (r == null) continue;
    if (l is EffectLayer) continue;
    if ((l is ImageLayer && l.mask == ImageMask.none) || (l is ShapeLayer && l.width >= 0.98 && l.height >= 0.98)) {
      if (r.contains(point)) return l.id;
      continue;
    }
    if (r.inflate(6).contains(point)) return l.id;
  }
  return null;
}

int _firstFrameAtOrAfter(FrameRate fps, int timeUs) {
  final f = fps.frameAtUs(timeUs);
  return fps.frameStartUs(f) >= timeUs ? f : f + 1;
}

bool syncFlashActive(Project project, UnknownLayer layer, int frame) {
  final fps = project.canvas.fps;
  final period = (layer.raw['periodUs'] as num?)?.toInt() ?? microsPerSecond;
  final offset = (layer.raw['offsetUs'] as num?)?.toInt() ?? microsPerSecond;
  final length = (layer.raw['frames'] as num?)?.toInt() ?? 3;
  if (period <= 0) return false;
  final t = fps.frameStartUs(frame);
  if (t < offset) return false;
  final k = (t - offset) ~/ period;
  for (final event in <int>[k, k - 1]) {
    if (event < 0) continue;
    final start = _firstFrameAtOrAfter(fps, offset + event * period);
    if (frame >= start && frame < start + length) return true;
  }
  return false;
}

Future<Uint8List> renderFrameRgba(Project project, int frame, SceneImages images, int width, int height, {SceneAudio? audio}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  paintFrame(canvas, ui.Size(width.toDouble(), height.toDouble()), project, frame, images, audio: audio);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) throw StateError('frame readback failed');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    image.dispose();
  }
}
