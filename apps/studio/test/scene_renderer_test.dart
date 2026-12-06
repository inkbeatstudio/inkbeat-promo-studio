import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbeat_studio/src/render/scene_renderer.dart';
import 'package:project_core/project_core.dart';

Project syncProject({int offsetUs = 1000000}) => Project(
      id: 'p1',
      title: 't',
      canvas: const CanvasSpec(width: 64, height: 112, fps: FrameRate(30, 1)),
      durationUs: 5000000,
      layers: <Layer>[
        UnknownLayer(
          id: 'flash',
          startUs: 0,
          endUs: 5000000,
          z: 100,
          type: syncFlashLayerType,
          raw: <String, Object?>{'offsetUs': offsetUs, 'periodUs': 1000000},
        ),
      ],
    );

int pixel(Uint8List rgba, int width, int x, int y) => rgba[(y * width + x) * 4];

void main() {
  test('sync flash timing follows offset and period', () {
    final p = syncProject();
    final layer = p.layers.single as UnknownLayer;
    expect(syncFlashActive(p, layer, 29), isFalse);
    expect(syncFlashActive(p, layer, 30), isTrue);
    expect(syncFlashActive(p, layer, 32), isTrue);
    expect(syncFlashActive(p, layer, 33), isFalse);
    expect(syncFlashActive(p, layer, 60), isTrue);
    final half = syncProject(offsetUs: 500000);
    expect(syncFlashActive(half, half.layers.single as UnknownLayer, 15), isTrue);
    expect(syncFlashActive(half, half.layers.single as UnknownLayer, 14), isFalse);
  });

  test('static scene detection', () {
    expect(isStaticScene(syncProject()), isFalse);
    const title = Project(
      id: 'p2',
      title: 't',
      durationUs: 1000000,
      layers: const <Layer>[TextLayer(id: 'title', startUs: 0, endUs: 1000000, z: 1, text: 'A')],
    );
    expect(isStaticScene(title), isTrue);
  });

  testWidgets('frames render at the requested size with flash pixels', (tester) async {
    await tester.runAsync(() async {
      final p = syncProject();
      final images = SceneImages(<String, ui.Image>{});
      final dark = await renderFrameRgba(p, 0, images, 64, 112);
      final bright = await renderFrameRgba(p, 30, images, 64, 112);
      expect(dark.length, 64 * 112 * 4);
      expect(pixel(dark, 64, 10, 10), 0x10);
      expect(pixel(bright, 64, 10, 10), 0xFF);
    });
  });

  testWidgets('title renders inside the frame at small and large sizes', (tester) async {
    await tester.runAsync(() async {
      const p = Project(
        id: 'p3',
        title: 't',
        canvas: const CanvasSpec(width: 1080, height: 1920, fps: FrameRate(30, 1)),
        durationUs: 1000000,
        layers: const <Layer>[
          TextLayer(id: 'title', startUs: 0, endUs: 1000000, z: 1, text: 'Ніч у місті — дуже довга назва треку', transform: Transform2D(y: AnimatedValue(0.98))),
        ],
      );
      final images = SceneImages(<String, ui.Image>{});
      for (final size in <List<int>>[<int>[108, 192], <int>[360, 640]]) {
        final rgba = await renderFrameRgba(p, 0, images, size[0], size[1]);
        var lit = 0;
        for (var i = 0; i < rgba.length; i += 4) {
          if (rgba[i] > 0x80) lit++;
        }
        expect(lit, greaterThan(0), reason: 'text visible at ${size[0]}x${size[1]}');
        expect(pixel(rgba, size[0], 0, 0), 0x10);
      }
    });
  });
}
