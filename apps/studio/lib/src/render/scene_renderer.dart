import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:project_core/project_core.dart';

const String syncFlashLayerType = 'sync_flash';
const Color sceneBackground = Color(0xFF101216);
const Color titleColor = Color(0xFFF2F4F7);
const Color titlePanel = Color(0xCC101216);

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
        if (image != null) _paintImage(canvas, size, image, l.fit);
      case final TextLayer l:
        _paintText(canvas, size, l);
      case final UnknownLayer l:
        if (l.type == syncFlashLayerType && syncFlashActive(project, l, frame)) {
          canvas.drawRect(full, Paint()..color = const Color(0xFFFFFFFF));
        }
    }
  }
  canvas.restore();
}

void _paintImage(ui.Canvas canvas, ui.Size size, ui.Image image, ImageFit fit) {
  final iw = image.width.toDouble();
  final ih = image.height.toDouble();
  final scale = fit == ImageFit.cover
      ? math.max(size.width / iw, size.height / ih)
      : math.min(size.width / iw, size.height / ih);
  final dw = iw * scale;
  final dh = ih * scale;
  final dst = Rect.fromLTWH((size.width - dw) / 2, (size.height - dh) / 2, dw, dh);
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, iw, ih),
    dst,
    Paint()
      ..filterQuality = FilterQuality.high
      ..isAntiAlias = true,
  );
}

void _paintText(ui.Canvas canvas, ui.Size size, TextLayer layer) {
  final text = layer.text.trim();
  if (text.isEmpty) return;
  final fontSize = size.width * 0.072;
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: titleColor,
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: fontSize * 0.01,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    maxLines: 3,
    ellipsis: '…',
  );
  painter.layout(maxWidth: size.width * 0.84);
  final padH = fontSize * 0.6;
  final padV = fontSize * 0.4;
  final panelW = painter.width + padH * 2;
  final panelH = painter.height + padV * 2;
  var left = layer.x * size.width - panelW / 2;
  var top = layer.y * size.height - panelH / 2;
  left = left.clamp(0.0, math.max(0.0, size.width - panelW));
  top = top.clamp(0.0, math.max(0.0, size.height - panelH));
  final panel = RRect.fromRectAndRadius(Rect.fromLTWH(left, top, panelW, panelH), Radius.circular(fontSize * 0.35));
  canvas.drawRRect(panel, Paint()..color = titlePanel);
  painter.paint(canvas, Offset(left + padH, top + padV));
  painter.dispose();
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
