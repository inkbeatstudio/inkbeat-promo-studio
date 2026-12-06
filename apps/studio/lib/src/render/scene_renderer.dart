import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:project_core/project_core.dart';

const String syncFlashLayerType = 'sync_flash';
const Color sceneBackground = Color(0xFF101216);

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

void paintFrame(ui.Canvas canvas, ui.Size size, Project project, int frame, SceneImages images) {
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
        if (image != null) _paintImage(canvas, size, image, l.fit, l.transform.at(l.localTime(timeUs)));
      case final TextLayer l:
        paintTextLayer(canvas, size, l, l.transform.at(l.localTime(timeUs)));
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

void _paintImage(ui.Canvas canvas, ui.Size size, ui.Image image, ImageFit fit, ResolvedTransform t) {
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

void paintTextLayer(ui.Canvas canvas, ui.Size size, TextLayer layer, ResolvedTransform t) {
  final a = layer.style;
  final raw = layer.text.trim();
  if (raw.isEmpty) return;
  final opacity = t.opacity.clamp(0.0, 1.0);
  if (opacity <= 0) return;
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
  final cx = t.x * size.width;
  final cy = t.y * size.height;
  var left = cx - panelW / 2;
  var top = cy - panelH / 2;
  if (t.scale == 1 && t.rotation == 0) {
    left = left.clamp(0.0, math.max(0.0, size.width - panelW));
    top = top.clamp(0.0, math.max(0.0, size.height - panelH));
  }
  final pivot = Offset(left + panelW / 2, top + panelH / 2);
  canvas.save();
  _applyTransform(canvas, pivot, t);
  if (opacity < 1) {
    canvas.saveLayer(Rect.fromLTWH(left - fontSize, top - fontSize, panelW + fontSize * 2, panelH + fontSize * 2),
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
  }
  if (box != null) {
    final panel = RRect.fromRectAndRadius(Rect.fromLTWH(left, top, panelW, panelH), Radius.circular(box.radius * fontSize));
    canvas.drawRRect(panel, Paint()..color = Color(box.color));
  }
  final origin = Offset(left + padH, top + padV);
  strokePainter?.paint(canvas, origin);
  fill.paint(canvas, origin);
  if (opacity < 1) canvas.restore();
  canvas.restore();
  fill.dispose();
  strokePainter?.dispose();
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

Future<Uint8List> renderFrameRgba(Project project, int frame, SceneImages images, int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  paintFrame(canvas, ui.Size(width.toDouble(), height.toDouble()), project, frame, images);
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
