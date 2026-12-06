import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbeat_studio/src/media/audio_pipeline.dart';

class FakeSource implements AudioFrameSource {
  FakeSource(this.sampleRate, this.channels, this.data);

  @override
  final int sampleRate;
  @override
  final int channels;
  final Float32List data;
  int _pos = 0;
  int seeks = 0;

  @override
  void seekUs(int positionUs) {
    seeks++;
    _pos = (positionUs * sampleRate * 2 + 1000000) ~/ 2000000;
  }

  @override
  Float32List read(int maxFrames) {
    final frames = data.length ~/ channels;
    final n = math.min(math.min(maxFrames, 4096), frames - _pos);
    if (n <= 0) return Float32List(0);
    final out = Float32List.sublistView(data, _pos * channels, (_pos + n) * channels);
    _pos += n;
    return Float32List.fromList(out);
  }
}

Float32List clickTrack(int rate, double seconds, {int channels = 1}) {
  final frames = (rate * seconds).round();
  final out = Float32List(frames * channels);
  final click = rate * 15 ~/ 1000;
  for (var s = 1; s < seconds; s++) {
    final start = s * rate;
    for (var i = 0; i < click && start + i < frames; i++) {
      final env = math.pow(math.sin(math.pi * i / click), 0.25).toDouble();
      final v = 0.8 * env * math.sin(2 * math.pi * 1000 * i / rate);
      for (var c = 0; c < channels; c++) {
        out[(start + i) * channels + c] = v;
      }
    }
  }
  return out;
}

List<double> onsetsMs(Int16List pcm, int rate) {
  var peak = 0;
  for (var i = 0; i < pcm.length; i += 2) {
    if (pcm[i].abs() > peak) peak = pcm[i].abs();
  }
  final thr = peak * 0.3;
  final out = <double>[];
  var last = -rate;
  for (var i = 0; i < pcm.length ~/ 2; i++) {
    if (pcm[i * 2].abs() > thr) {
      if (i - last >= rate ~/ 4) out.add(1000.0 * i / rate);
      last = i;
    }
  }
  return out;
}

void main() {
  test('mono and multichannel downmix', () {
    expect(downmixToStereo(Float32List.fromList(<double>[0.1, 0.2]), 1), <double>[0.1, 0.1, 0.2, 0.2].map((v) => closeTo(v, 1e-6)).toList());
    final six = downmixToStereo(Float32List.fromList(<double>[1, 0, 1, 0, 1, 0]), 6);
    expect(six[0], closeTo(1.0, 1e-6));
    expect(six[1], closeTo(0.0, 1e-6));
  });

  test('resampler preserves DC, amplitude and length', () {
    final r = StereoResampler(44100, 48000);
    final dc = Float32List(4410 * 2)..fillRange(0, 4410 * 2, 0.5);
    final out = r.process(dc, outFrames: 4000);
    expect(out.length, 8000);
    expect(out[4000], closeTo(0.5, 1e-4));
    final sine = Float32List(4410 * 2);
    for (var i = 0; i < 4410; i++) {
      final v = 0.5 * math.sin(2 * math.pi * 1000 * i / 44100);
      sine[i * 2] = v;
      sine[i * 2 + 1] = v;
    }
    final so = r.process(sine, outFrames: 4000);
    var peak = 0.0;
    for (var i = 1000; i < 7000; i++) {
      peak = math.max(peak, so[i].abs());
    }
    expect(peak, closeTo(0.5, 0.005));
  });

  test('downsampling removes content above the new Nyquist frequency', () {
    final r = StereoResampler(96000, 48000);
    final tone = Float32List(9600 * 2);
    for (var i = 0; i < 9600; i++) {
      final v = 0.5 * math.sin(2 * math.pi * 30000 * i / 96000);
      tone[i * 2] = v;
      tone[i * 2 + 1] = v;
    }
    final out = r.process(tone, outFrames: 4000);
    var peak = 0.0;
    for (var i = 1000; i < 7000; i++) {
      peak = math.max(peak, out[i].abs());
    }
    expect(peak, lessThan(0.001));
  });

  test('identity resampling copies samples with offset', () {
    final r = StereoResampler(48000, 48000);
    final src = Float32List.fromList(<double>[1, 2, 3, 4, 5, 6]);
    expect(r.process(src, startFrame: 1, outFrames: 3), Float32List.fromList(<double>[3, 4, 5, 6, 0, 0]));
  });

  test('pcm16 conversion clamps and counts clipping', () {
    final r = floatToPcm16(Float32List.fromList(<double>[0.5, 1.5, -2.0, 0]), gain: 1.0);
    expect(r.samples, <int>[16384, 32767, -32767, 0]);
    expect(r.clippedSamples, 2);
    expect(r.peak, closeTo(2.0, 1e-6));
  });

  for (final rate in <int>[48000, 44100]) {
    test('trim keeps clicks sample accurate at $rate Hz', () {
      final src = FakeSource(rate, 1, clickTrack(rate, 12));
      final clip = loadTrimmedStereo48k(src, startUs: 2500000, outFrames: 5 * 48000);
      expect(clip.pcm.length, 5 * 48000 * 2);
      expect(clip.sourceEnded, isFalse);
      final onsets = onsetsMs(clip.pcm, 48000);
      expect(onsets.length, 5);
      for (var i = 0; i < onsets.length; i++) {
        expect(onsets[i], closeTo(500.0 + i * 1000.0, 0.3), reason: 'click $i');
      }
    });
  }

  test('trim past the end pads with silence and reports it', () {
    final src = FakeSource(48000, 2, clickTrack(48000, 3, channels: 2));
    final clip = loadTrimmedStereo48k(src, startUs: 2000000, outFrames: 3 * 48000);
    expect(clip.pcm.length, 3 * 48000 * 2);
    expect(clip.sourceEnded, isTrue);
    expect(clip.pcm.sublist(48000 * 2).every((v) => v == 0), isTrue);
  });

  test('gain is applied', () {
    final src = FakeSource(48000, 1, Float32List(48000)..fillRange(0, 48000, 0.25));
    final clip = loadTrimmedStereo48k(src, startUs: 0, outFrames: 1000, gain: 2.0);
    expect(clip.pcm[500], 16384);
  });
}
