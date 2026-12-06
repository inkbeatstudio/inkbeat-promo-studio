import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

Float32List clicks({required double bpm, required double seconds, int rate = 44100, double firstAt = 0.25}) {
  final out = Float32List((seconds * rate).round());
  final period = 60 / bpm;
  for (var t = firstAt; t < seconds; t += period) {
    final start = (t * rate).round();
    for (var i = 0; i < 400 && start + i < out.length; i++) {
      out[start + i] += math.sin(2 * math.pi * 1500 * i / rate) * math.exp(-i / 80) * 0.9;
    }
  }
  return out;
}

void main() {
  test('fft finds a pure tone in the right bin', () {
    final fft = Fft(1024);
    final re = Float64List(1024);
    final im = Float64List(1024);
    for (var i = 0; i < 1024; i++) {
      re[i] = math.sin(2 * math.pi * 64 * i / 1024);
    }
    fft.transform(re, im);
    var best = 0;
    var bestMag = 0.0;
    for (var k = 1; k < 512; k++) {
      final m = math.sqrt(re[k] * re[k] + im[k] * im[k]);
      if (m > bestMag) {
        bestMag = m;
        best = k;
      }
    }
    expect(best, 64);
    expect(bestMag, closeTo(512, 1));
  });

  test('features have the expected shape and range', () {
    final rate = 44100;
    final tone = Float32List(rate * 3);
    for (var i = 0; i < tone.length; i++) {
      tone[i] = 0.5 * math.sin(2 * math.pi * 100 * i / rate);
    }
    final f = computeFeatures(tone, rate);
    expect(f.frames, closeTo(300, 1));
    expect(f.bands.length, f.frames * featureBands);
    expect(f.bands.every((v) => v >= 0 && v <= 1), isTrue);
    final mid = f.frames ~/ 2;
    var low = 0.0;
    var high = 0.0;
    for (var b = 0; b < 8; b++) {
      low += f.bands[mid * featureBands + b];
    }
    for (var b = 24; b < 32; b++) {
      high += f.bands[mid * featureBands + b];
    }
    expect(low, greaterThan(high));
    expect(f.rmsAt(1500000), greaterThan(0.5));
    final back = AudioFeatures.fromBytes(f.toBytes())!;
    expect(back.frames, f.frames);
    expect(back.bands, f.bands);
    expect(back.onset, f.onset);
    expect(AudioFeatures.fromBytes(Uint8List(10)), isNull);
  });

  for (final bpm in <double>[90, 120, 128, 150]) {
    test('tempo of a $bpm BPM click track', () {
      final f = computeFeatures(clicks(bpm: bpm, seconds: 20), 44100);
      final t = estimateTempo(f)!;
      expect(t.bpm, closeTo(bpm, 1.5));
      expect(t.confidence, greaterThan(0.3));
      final period = 60 / bpm * microsPerSecond;
      final phase = (t.offsetUs - 250000) % period;
      final err = math.min(phase, period - phase);
      expect(err, lessThan(30000), reason: 'offset ${t.offsetUs}');
      final beats = t.beatsBetween(0, 5 * microsPerSecond);
      expect(beats.length, closeTo(5 * bpm / 60, 1));
    });
  }

  test('tempo needs at least a few seconds of audio', () {
    expect(estimateTempo(computeFeatures(clicks(bpm: 120, seconds: 2), 44100)), isNull);
  });

  test('tempo estimate round trips and rejects nonsense', () {
    const t = TempoEstimate(bpm: 123.5, confidence: 0.7, offsetUs: 12000, manual: true);
    final back = TempoEstimate.fromJson(t.toJson())!;
    expect(back.bpm, 123.5);
    expect(back.manual, isTrue);
    expect(TempoEstimate.fromJson(<String, Object?>{'bpm': 5, 'offsetUs': 0}), isNull);
  });

  test('hook finder prefers the loud repeated section', () {
    const rate = 22050;
    const seconds = 60;
    final x = Float32List(rate * seconds);
    final rnd = math.Random(1);
    for (var i = 0; i < x.length; i++) {
      final t = i / rate;
      final loud = t >= 30 && t < 46;
      final amp = loud ? 0.8 : 0.08;
      x[i] = amp * (math.sin(2 * math.pi * 220 * t) * 0.6 + (rnd.nextDouble() - 0.5) * 0.4);
    }
    final f = computeFeatures(x, rate);
    final hooks = findHooks(f, 15 * microsPerSecond);
    expect(hooks, isNotEmpty);
    expect(hooks.first.startUs, inInclusiveRange(29 * microsPerSecond, 32 * microsPerSecond));
    expect(hooks.first.energy, closeTo(1, 0.05));
    for (var i = 1; i < hooks.length; i++) {
      expect((hooks[i].startUs - hooks.first.startUs).abs(), greaterThanOrEqualTo(15 * microsPerSecond ~/ 2));
    }
    expect(findHooks(f, 90 * microsPerSecond).single.startUs, 0);
  });

  test('smoothing rises fast and falls slowly', () {
    final frames = 100;
    final bands = Float32List(frames * featureBands);
    for (var i = 10; i < 20; i++) {
      bands[i * featureBands] = 1;
    }
    final f = AudioFeatures(
      sampleRate: 44100,
      durationUs: microsPerSecond,
      frames: frames,
      bands: bands,
      rms: Float32List(frames),
      onset: Float32List(frames),
    );
    final s = smoothBands(f, attackMs: 10, releaseMs: 300);
    expect(s[12 * featureBands], greaterThan(0.8));
    expect(s[30 * featureBands], greaterThan(0.5));
    expect(s[90 * featureBands], lessThan(0.15));
  });

  test('visualizer layers and image masks round trip', () {
    const p = Project(
      id: 'v',
      title: 't',
      durationUs: 5 * microsPerSecond,
      assets: <Asset>[Asset(id: 'c', path: 'assets/c.png', type: AssetType.image)],
      layers: <Layer>[
        ImageLayer(id: 'cover', startUs: 0, endUs: 5 * microsPerSecond, z: 0, assetId: 'c', mask: ImageMask.circle),
        VisualizerLayer(id: 'v', startUs: 0, endUs: 5 * microsPerSecond, z: 1, style: VisualizerStyle.circle, bands: 64, color2: 0xFF102030),
      ],
    );
    expect(p.validate(), isEmpty);
    final back = decodeProject(encodeProject(p));
    expect(back.layers, p.layers);
    final bad = p.copyWith(layers: <Layer>[
      const VisualizerLayer(id: 'v', startUs: 0, endUs: 10, z: 0, bands: 500, sensitivity: 99),
    ]);
    expect(bad.validate().join(' '), allOf(contains('bands'), contains('sensitivity')));
  });
}
