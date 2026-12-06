import 'dart:math' as math;
import 'dart:typed_data';

import 'package:project_core/project_core.dart';

const int exportSampleRate = 48000;
const int exportChannels = 2;

Float32List downmixToStereo(Float32List src, int channels) {
  if (channels <= 0) throw ArgumentError.value(channels, 'channels');
  if (channels == 2) return Float32List.fromList(src);
  final frames = src.length ~/ channels;
  final out = Float32List(frames * 2);
  if (channels == 1) {
    for (var i = 0; i < frames; i++) {
      out[i * 2] = src[i];
      out[i * 2 + 1] = src[i];
    }
    return out;
  }
  for (var i = 0; i < frames; i++) {
    var l = 0.0, r = 0.0;
    var nl = 0, nr = 0;
    for (var c = 0; c < channels; c++) {
      final v = src[i * channels + c];
      if (c.isEven) {
        l += v;
        nl++;
      } else {
        r += v;
        nr++;
      }
    }
    out[i * 2] = l / nl;
    out[i * 2 + 1] = nr > 0 ? r / nr : l / nl;
  }
  return out;
}

class StereoResampler {
  StereoResampler(this.fromRate, this.toRate) {
    if (fromRate <= 0 || toRate <= 0) throw ArgumentError('sample rates must be positive');
    final cutoff = math.min(1.0, toRate / fromRate) * 0.97;
    half = (_baseHalfTaps / cutoff).ceil();
    taps = half * 2;
    _table = Float64List((_phases + 1) * taps);
    for (var p = 0; p <= _phases; p++) {
      final frac = p / _phases;
      var sum = 0.0;
      for (var k = 0; k < taps; k++) {
        final x = (k - half + 1) - frac;
        final w = _blackman(x, half.toDouble());
        final v = cutoff * _sinc(cutoff * x) * w;
        _table[p * taps + k] = v;
        sum += v;
      }
      for (var k = 0; k < taps; k++) {
        _table[p * taps + k] /= sum;
      }
    }
  }

  static const int _phases = 1024;
  static const int _baseHalfTaps = 16;

  final int fromRate;
  final int toRate;
  late final int half;
  late final int taps;
  late final Float64List _table;

  bool get isIdentity => fromRate == toRate;

  static double _sinc(double x) {
    if (x.abs() < 1e-9) return 1.0;
    final px = math.pi * x;
    return math.sin(px) / px;
  }

  static double _blackman(double x, double h) {
    if (x <= -h || x >= h) return 0.0;
    final a = math.pi * x / h;
    return 0.42 + 0.5 * math.cos(a) + 0.08 * math.cos(2 * a);
  }

  Float32List process(Float32List stereo, {int startFrame = 0, required int outFrames}) {
    final inFrames = stereo.length ~/ 2;
    final out = Float32List(outFrames * 2);
    if (isIdentity) {
      for (var j = 0; j < outFrames; j++) {
        final i = startFrame + j;
        if (i < 0 || i >= inFrames) continue;
        out[j * 2] = stereo[i * 2];
        out[j * 2 + 1] = stereo[i * 2 + 1];
      }
      return out;
    }
    for (var j = 0; j < outFrames; j++) {
      final pos = j * fromRate;
      final i0 = startFrame + pos ~/ toRate;
      final fracPos = (pos % toRate) * _phases / toRate;
      final p = fracPos.floor();
      final a = fracPos - p;
      final row0 = p * taps;
      final row1 = row0 + taps;
      var l = 0.0, r = 0.0;
      final first = i0 - half + 1;
      for (var k = 0; k < taps; k++) {
        final idx = first + k;
        if (idx < 0 || idx >= inFrames) continue;
        final c = _table[row0 + k] + (_table[row1 + k] - _table[row0 + k]) * a;
        l += c * stereo[idx * 2];
        r += c * stereo[idx * 2 + 1];
      }
      out[j * 2] = l;
      out[j * 2 + 1] = r;
    }
    return out;
  }
}

class Pcm16Result {
  const Pcm16Result(this.samples, this.clippedSamples, this.peak);

  final Int16List samples;
  final int clippedSamples;
  final double peak;
}

Pcm16Result floatToPcm16(Float32List src, {double gain = 1.0}) {
  final out = Int16List(src.length);
  var clipped = 0;
  var peak = 0.0;
  for (var i = 0; i < src.length; i++) {
    var v = src[i] * gain;
    final a = v.abs();
    if (a > peak) peak = a;
    if (v > 1.0) {
      v = 1.0;
      clipped++;
    } else if (v < -1.0) {
      v = -1.0;
      clipped++;
    }
    out[i] = (v * 32767.0).round();
  }
  return Pcm16Result(out, clipped, peak);
}

abstract interface class AudioFrameSource {
  int get sampleRate;
  int get channels;
  void seekUs(int positionUs);
  Float32List read(int maxFrames);
}

class TrimmedAudio {
  const TrimmedAudio({required this.pcm, required this.frames, required this.clippedSamples, required this.peak,
      required this.sourceEnded});

  final Int16List pcm;
  final int frames;
  final int clippedSamples;
  final double peak;
  final bool sourceEnded;
}

TrimmedAudio loadTrimmedStereo48k(AudioFrameSource source, {required int startUs, required int outFrames, double gain = 1.0}) {
  final srcRate = source.sampleRate;
  final resampler = StereoResampler(srcRate, exportSampleRate);
  final srcStart = sampleIndexAtUs(startUs, srcRate);
  final pad = resampler.isIdentity ? 0 : resampler.half + 16;
  final seekFrame = srcStart - pad < 0 ? 0 : srcStart - pad;
  source.seekUs(usForSamples(seekFrame, srcRate));
  final offset = srcStart - seekFrame;
  final needed = offset + (outFrames * srcRate + exportSampleRate - 1) ~/ exportSampleRate + pad + 2;
  final chunks = <Float32List>[];
  var have = 0;
  var ended = false;
  while (have < needed) {
    final chunk = source.read(needed - have);
    if (chunk.isEmpty) {
      ended = true;
      break;
    }
    final stereo = downmixToStereo(chunk, source.channels);
    chunks.add(stereo);
    have += stereo.length ~/ 2;
  }
  final joined = Float32List(have * 2);
  var at = 0;
  for (final c in chunks) {
    joined.setRange(at, at + c.length, c);
    at += c.length;
  }
  final resampled = resampler.process(joined, startFrame: offset, outFrames: outFrames);
  final pcm = floatToPcm16(resampled, gain: gain);
  final shortfall = ended && have < offset + (outFrames * srcRate) ~/ exportSampleRate;
  return TrimmedAudio(
    pcm: pcm.samples,
    frames: outFrames,
    clippedSamples: pcm.clippedSamples,
    peak: pcm.peak,
    sourceEnded: shortfall,
  );
}
