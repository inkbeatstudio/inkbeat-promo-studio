import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:project_core/project_core.dart';

const String syncFlashLayerType = 'sync_flash';
const Color sceneBackground = Color(0xFF101216);

class SceneAudio {
  SceneAudio(this.features);

  final AudioFeatures features;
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
    if (layer is VisualizerLayer) return false;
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

void paintFrame(ui.Canvas canvas, ui.Size size, Project project, int frame, SceneImages images, {SceneAudio? audio}) {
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
        if (image != null) _paintImage(canvas, size, image, l.fit, l.transform.at(l.localTime(timeUs)), l.mask);
      case final TextLayer l:
        paintTextLayer(canvas, size, l, l.transform.at(l.localTime(timeUs)));
      case final ShapeLayer l:
        paintShapeLayer(canvas, size, l, l.transform.at(l.localTime(timeUs)));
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

void _paintImage(ui.Canvas canvas, ui.Size size, ui.Image image, ImageFit fit, ResolvedTransform t, ImageMask mask) {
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
      ..filterQuality = FilterQuality.high
      ..isAntiAlias = true
      ..color = Color.fromRGBO(255, 255, 255, opacity),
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
