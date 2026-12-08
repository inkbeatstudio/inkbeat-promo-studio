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

  testWidgets('visualizer bars follow the audio level', (tester) async {
    await tester.runAsync(() async {
      const frames = 300;
      AudioFeatures level(double v) => AudioFeatures(
            sampleRate: 22050,
            durationUs: 3 * microsPerSecond,
            frames: frames,
            bands: Float32List(frames * featureBands)..fillRange(0, frames * featureBands, v),
            rms: Float32List(frames)..fillRange(0, frames, v),
            onset: Float32List(frames),
          );
      const p = Project(
        id: 'viz',
        title: 't',
        canvas: CanvasSpec(width: 64, height: 112, fps: FrameRate(30, 1)),
        durationUs: 2 * microsPerSecond,
        layers: <Layer>[
          VisualizerLayer(
            id: 'v',
            startUs: 0,
            endUs: 2 * microsPerSecond,
            z: 1,
            bands: 8,
            width: 1,
            height: 0.5,
            color: 0xFFFFFFFF,
            attackMs: 0,
            releaseMs: 0,
            thickness: 1,
          ),
        ],
      );
      expect(isStaticScene(p), isFalse);
      final images = SceneImages(<String, ui.Image>{});
      final loud = await renderFrameRgba(p, 15, images, 64, 112, audio: SceneAudio(level(1)));
      final quiet = await renderFrameRgba(p, 15, images, 64, 112, audio: SceneAudio(level(0)));
      int lit(Uint8List rgba) {
        var n = 0;
        for (var i = 0; i < rgba.length; i += 4) {
          if (rgba[i] > 200) n++;
        }
        return n;
      }

      expect(lit(loud), greaterThan(lit(quiet) * 5));
      expect(pixel(loud, 64, 32, 40), greaterThan(200));
      expect(pixel(quiet, 64, 32, 40), lessThan(100));
    });
  });

  testWidgets('every rhythm game draws in auto mode, with a recorded run and live', (tester) async {
    await tester.runAsync(() async {
      final images = SceneImages(<String, ui.Image>{});
      for (final game in RhythmGame.values) {
        final lanes = rhythmLaneCount(game, 4);
        final taps = <RhythmTap>[for (var i = 0; i < 12; i++) RhythmTap(1000000 + i * 400000 + (i.isEven ? 20000 : 90000), i % lanes)];
        for (final recorded in <bool>[false, true]) {
          final p = Project(
            id: 'g',
            title: 't',
            canvas: const CanvasSpec(width: 180, height: 320, fps: FrameRate(30, 1)),
            durationUs: 6 * microsPerSecond,
            layers: <Layer>[
              RhythmLayer(
                id: 'game',
                startUs: 0,
                endUs: 6 * microsPerSecond,
                z: 1,
                game: game,
                width: 1,
                height: 0.9,
                color: 0xFFFFFFFF,
                accentColor: 0xFFFFD166,
                taps: recorded ? taps : const <RhythmTap>[],
              ),
            ],
          );
          expect(p.validate(), isEmpty, reason: game.name);
          var litTotal = 0;
          for (final frame in <int>[0, 30, 45, 60, 90, 150]) {
            final rgba = await renderFrameRgba(p, frame, images, 180, 320);
            for (var i = 0; i < rgba.length; i += 4) {
              if (rgba[i] > 160) litTotal++;
            }
          }
          expect(litTotal, greaterThan(0), reason: '${game.name} recorded=$recorded');
        }
        final live = Project(
          id: 'g',
          title: 't',
          canvas: const CanvasSpec(width: 180, height: 320, fps: FrameRate(30, 1)),
          durationUs: 6 * microsPerSecond,
          layers: <Layer>[RhythmLayer(id: 'game', startUs: 0, endUs: 6 * microsPerSecond, z: 1, game: game)],
        );
        final recorder = ui.PictureRecorder();
        paintFrame(ui.Canvas(recorder), const ui.Size(180, 320), live, 60, images,
            live: RhythmLive('game', taps.sublist(0, 4)), timeOverrideUs: 2100000, saver: true);
        recorder.endRecording().dispose();
      }
    });
  });
}
