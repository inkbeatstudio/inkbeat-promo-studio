import 'dart:math' as math;
import 'dart:typed_data';

import 'package:project_core/project_core.dart';

import 'audio_pipeline.dart';
import 'native_media.dart';

const int minimumAudioDurationUs = 1000000;

class WaveformData {
  const WaveformData({
    required this.durationUs,
    required this.sampleRate,
    required this.channels,
    required this.peaks,
    required this.bucketUs,
  });

  final int durationUs;
  final int sampleRate;
  final int channels;
  final Float32List peaks;
  final int bucketUs;

  int get buckets => peaks.length;
}

class AudioTooShort implements Exception {
  AudioTooShort(this.durationUs);

  final int durationUs;
}

class WaveformAccumulator {
  WaveformAccumulator(this.sampleRate, this.channels, {this.bucketsPerSecond = 50})
      : framesPerBucket = math.max(1, sampleRate ~/ bucketsPerSecond);

  final int sampleRate;
  final int channels;
  final int bucketsPerSecond;
  final int framesPerBucket;
  final List<double> _peaks = <double>[];
  double _current = 0;
  int _inBucket = 0;
  int frames = 0;

  void add(Float32List interleaved) {
    final n = interleaved.length ~/ channels;
    for (var i = 0; i < n; i++) {
      var m = 0.0;
      for (var c = 0; c < channels; c++) {
        final v = interleaved[i * channels + c].abs();
        if (v > m) m = v;
      }
      if (m > _current) _current = m;
      _inBucket++;
      if (_inBucket == framesPerBucket) {
        _peaks.add(_current);
        _current = 0;
        _inBucket = 0;
      }
    }
    frames += n;
  }

  WaveformData finish() {
    if (_inBucket > 0) _peaks.add(_current);
    final peaks = Float32List.fromList(_peaks);
    var max = 0.0;
    for (final p in peaks) {
      if (p > max) max = p;
    }
    if (max > 0) {
      for (var i = 0; i < peaks.length; i++) {
        peaks[i] = math.min(1.0, peaks[i] / max);
      }
    }
    return WaveformData(
      durationUs: usForSamples(frames, sampleRate),
      sampleRate: sampleRate,
      channels: channels,
      peaks: peaks,
      bucketUs: usForSamples(framesPerBucket, sampleRate),
    );
  }
}

WaveformData analyzeAudioFile(String path) {
  final media = NativeMedia.open();
  final reader = NativeAudioReader.open(media, path);
  try {
    final acc = WaveformAccumulator(reader.sampleRate, reader.channels);
    while (true) {
      final chunk = reader.read(8192);
      if (chunk.isEmpty) break;
      acc.add(chunk);
    }
    final data = acc.finish();
    if (data.durationUs < minimumAudioDurationUs) throw AudioTooShort(data.durationUs);
    return data;
  } finally {
    reader.close();
  }
}

Int16List decodeFragmentForPreview(String path, int startUs, int durationUs, double gain) {
  final media = NativeMedia.open();
  final reader = NativeAudioReader.open(media, path);
  try {
    final frames = sampleIndexAtUs(durationUs, exportSampleRate);
    return loadTrimmedStereo48k(reader, startUs: startUs, outFrames: frames, gain: gain).pcm;
  } finally {
    reader.close();
  }
}
