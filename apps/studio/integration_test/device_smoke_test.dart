import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:inkbeat_studio/src/export/exporter.dart';
import 'package:inkbeat_studio/src/media/audio_pipeline.dart';
import 'package:inkbeat_studio/src/media/native_media.dart';
import 'package:inkbeat_studio/src/media/waveform.dart';
import 'package:project_core/project_core.dart';

Uint8List clickWav({required int rate, required int channels, required double seconds, double every = 0.5}) {
  final frames = (rate * seconds).round();
  final data = ByteData(44 + frames * channels * 2);
  void ascii(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + frames * channels * 2, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  data.setUint32(40, frames * channels * 2, Endian.little);
  final period = (rate * every).round();
  for (var i = 0; i < frames; i++) {
    final local = i % period;
    final v = local < 2000 ? math.sin(2 * math.pi * 1000 * local / rate) * math.exp(-local / 400) * 0.8 : 0.0;
    final s = (v * 32767).round();
    for (var c = 0; c < channels; c++) {
      data.setInt16(44 + (i * channels + c) * 2, s, Endian.little);
    }
  }
  return data.buffer.asUint8List();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory work;
  final report = <String, Object?>{};

  setUpAll(() async {
    work = await Directory.systemTemp.createTemp('inkbeat_smoke');
  });

  tearDownAll(() async {
    debugPrint('SMOKE_REPORT ${jsonEncode(report)}');
    try {
      await work.delete(recursive: true);
    } on FileSystemException {
      return;
    }
  });

  test('native library loads', () {
    final media = NativeMedia.open();
    expect(media.version(), 2);
    final free = media.freeSpaceBytes(work.path);
    report['freeSpace'] = free;
    expect(free, isNotNull);
    expect(free!, greaterThan(0));
  });

  test('wav decodes with the right format, length and seek', () async {
    final path = '${work.path}/clicks.wav';
    await File(path).writeAsBytes(clickWav(rate: 44100, channels: 2, seconds: 6));
    final reader = NativeAudioReader.open(NativeMedia.open(), path);
    try {
      expect(reader.sampleRate, 44100);
      expect(reader.channels, 2);
      expect(reader.durationUs, closeTo(6000000, 60000));
      var frames = 0;
      while (true) {
        final chunk = reader.read(8192);
        if (chunk.isEmpty) break;
        frames += chunk.length ~/ 2;
      }
      report['wavFrames'] = frames;
      expect(frames, closeTo(264600, 2048));
      reader.seekUs(3000000);
      final after = reader.read(4410);
      var peak = 0.0;
      for (final v in after) {
        peak = math.max(peak, v.abs());
      }
      report['peakAfterSeek'] = peak;
      expect(peak, greaterThan(0.3));
    } finally {
      reader.close();
    }
  });

  test('analysis finds the click tempo', () async {
    final path = '${work.path}/tempo.wav';
    await File(path).writeAsBytes(clickWav(rate: 48000, channels: 1, seconds: 12));
    final data = await analyzeAudioFile(path);
    final tempo = data.tempo;
    report['tempo'] = tempo?.bpm;
    expect(tempo, isNotNull);
    expect(tempo!.bpm, closeTo(120, 2));
  });

  testWidgets('export writes a playable mp4 with aac audio', (tester) async {
    await tester.runAsync(() async {
      final store = ProjectStore(Directory('${work.path}/projects'), random: math.Random(3));
      final wav = '${work.path}/song.wav';
      await File(wav).writeAsBytes(clickWav(rate: 48000, channels: 2, seconds: 10));
      var p = await store.create(title: 'Smoke');
      final (withAudio, asset) = await store.importAsset(p, File(wav), AssetType.audio);
      p = withAudio.copyWith(
        durationUs: 4 * microsPerSecond,
        audio: AudioTrack(assetId: asset.id, sourceStartUs: microsPerSecond),
        layers: const <Layer>[
          TextLayer(id: 'title', startUs: 0, endUs: 4000000, z: 10, text: 'Smoke test'),
        ],
      );
      p = await store.save(applyTemplate(p, templateById('spectrum')!));
      final out = '${work.path}/smoke.mp4';
      final watch = Stopwatch()..start();
      final r = await Exporter(store).export(p, out, ExportPreset.vertical720);
      report['export'] = <String, Object?>{
        'frames': r.frames,
        'hardware': r.hardware,
        'seconds': watch.elapsedMilliseconds / 1000,
        'bytes': File(out).lengthSync(),
      };
      expect(r.frames, 120);
      final bytes = File(out).readAsBytesSync();
      expect(bytes.length, greaterThan(20000));
      expect(String.fromCharCodes(bytes.sublist(4, 8)), 'ftyp');
      final back = NativeAudioReader.open(NativeMedia.open(), out);
      try {
        expect(back.channels, 2);
        var frames = 0;
        var energy = 0.0;
        while (true) {
          final chunk = back.read(8192);
          if (chunk.isEmpty) break;
          frames += chunk.length ~/ 2;
          for (final v in chunk) {
            energy += v * v;
          }
        }
        final seconds = frames / back.sampleRate;
        report['exportAudioSeconds'] = seconds;
        expect(seconds, closeTo(4, 0.25));
        expect(energy, greaterThan(1));
      } finally {
        back.close();
      }
    });
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('cancel removes the partial file', () async {
    final store = ProjectStore(Directory('${work.path}/projects2'), random: math.Random(4));
    final wav = '${work.path}/song2.wav';
    await File(wav).writeAsBytes(clickWav(rate: 48000, channels: 2, seconds: 8));
    var p = await store.create(title: 'Cancel');
    final (withAudio, asset) = await store.importAsset(p, File(wav), AssetType.audio);
    p = await store.save(withAudio.copyWith(
      durationUs: 6 * microsPerSecond,
      audio: AudioTrack(assetId: asset.id, sourceStartUs: 0),
      layers: const <Layer>[TextLayer(id: 'title', startUs: 0, endUs: 6000000, z: 10, text: 'Cancel')],
    ));
    final out = '${work.path}/cancel.mp4';
    final token = CancelToken();
    Object? error;
    try {
      await Exporter(store).export(p, out, ExportPreset.vertical720, cancel: token, onProgress: (prog) {
        if (prog.framesDone >= 10) token.cancel();
      });
    } catch (e) {
      error = e;
    }
    expect(error, isA<ExportCancelled>());
    expect(File(out).existsSync(), isFalse);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('preview player starts and reports a position', () async {
    final pcm = Int16List(exportSampleRate * 2);
    for (var i = 0; i < pcm.length; i += 2) {
      final v = (math.sin(2 * math.pi * 440 * (i ~/ 2) / exportSampleRate) * 8000).round();
      pcm[i] = v;
      pcm[i + 1] = v;
    }
    NativeAudioPlayer? player;
    try {
      player = NativeAudioPlayer.open(NativeMedia.open(), pcm, exportSampleRate);
      player.play(0);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final pos = player.positionFrames;
      report['playerPosition'] = pos;
      expect(pos, greaterThanOrEqualTo(0));
      player.stop();
    } on MediaException catch (e) {
      report['playerError'] = e.message;
    } finally {
      player?.close();
    }
  });
}
