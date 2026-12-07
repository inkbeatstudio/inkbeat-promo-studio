import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:project_core/project_core.dart';

import '../media/audio_pipeline.dart';
import '../media/music_analysis.dart';
import '../media/native_media.dart';
import '../render/scene_renderer.dart';

enum ExportPhase { preparing, encoding, finalizing }

class ExportPreset {
  const ExportPreset(this.id, this.width, this.height, this.videoKbps);

  final String id;
  final int width;
  final int height;
  final int videoKbps;

  static const ExportPreset vertical1080 = ExportPreset('9x16-1080', 1080, 1920, 8000);
  static const ExportPreset vertical720 = ExportPreset('9x16-720', 720, 1280, 5000);
}

class ExportProgress {
  const ExportProgress(this.phase, this.framesDone, this.framesTotal);

  final ExportPhase phase;
  final int framesDone;
  final int framesTotal;

  double get fraction => framesTotal == 0 ? 0 : framesDone / framesTotal;
}

class ExportResult {
  const ExportResult({
    required this.path,
    required this.frames,
    required this.hardware,
    required this.elapsed,
    required this.clippedSamples,
    required this.audioEndedEarly,
  });

  final String path;
  final int frames;
  final bool hardware;
  final Duration elapsed;
  final int clippedSamples;
  final bool audioEndedEarly;
}

class ExportCancelled implements Exception {
  @override
  String toString() => 'Export cancelled';
}

class ExportFailed implements Exception {
  ExportFailed(this.message);

  final String message;

  @override
  String toString() => message;
}

class ExportNoSpace implements Exception {
  ExportNoSpace(this.requiredBytes, this.availableBytes);

  final int requiredBytes;
  final int availableBytes;

  @override
  String toString() => 'Not enough disk space: $requiredBytes bytes needed, $availableBytes available';
}

typedef FreeSpaceProbe = int? Function(String directory);

int? nativeFreeSpace(String directory) {
  try {
    return NativeMedia.open().freeSpaceBytes(directory);
  } on MediaException {
    return null;
  } on ArgumentError {
    return null;
  }
}

const int exportAudioKbps = 192;

int estimateExportBytes(ExportPreset preset, int durationUs) {
  final bitsPerSecond = (preset.videoKbps + exportAudioKbps) * 1000;
  final payload = bitsPerSecond / 8 * durationUs / 1e6;
  return (payload * 1.2).ceil() + 1024 * 1024;
}

String parentDirectoryOf(String path) {
  final idx = path.lastIndexOf(RegExp(r'[\\/]'));
  if (idx < 0) return '.';
  if (idx == 2 && path.length > 1 && path[1] == ':') return path.substring(0, 3);
  if (idx == 0) return path.substring(0, 1);
  return path.substring(0, idx);
}

class CancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

class _WorkerStart {
  const _WorkerStart({
    required this.reply,
    required this.outputPath,
    required this.audioPath,
    required this.audioStartUs,
    required this.gain,
    required this.frames,
    required this.audioFrames,
    required this.fpsNumerator,
    required this.fpsDenominator,
    required this.width,
    required this.height,
    required this.videoKbps,
    required this.preferHardware,
  });

  final SendPort reply;
  final String outputPath;
  final String audioPath;
  final int audioStartUs;
  final double gain;
  final int frames;
  final int audioFrames;
  final int fpsNumerator;
  final int fpsDenominator;
  final int width;
  final int height;
  final int videoKbps;
  final bool preferHardware;
}

class _Inbox {
  _Inbox(ReceivePort port) {
    _sub = port.listen((Object? message) {
      if (_waiters.isNotEmpty) {
        _waiters.removeFirst().complete(message);
      } else {
        _queue.add(message);
      }
    });
  }

  late final StreamSubscription<Object?> _sub;
  final Queue<Object?> _queue = Queue<Object?>();
  final Queue<Completer<Object?>> _waiters = Queue<Completer<Object?>>();

  Future<Object?> next() {
    if (_queue.isNotEmpty) return Future<Object?>.value(_queue.removeFirst());
    final c = Completer<Object?>();
    _waiters.add(c);
    return c.future;
  }

  Future<void> close() => _sub.cancel();
}

String _temporaryPathFor(String outputPath) {
  final sep = Platform.pathSeparator;
  final idx = outputPath.lastIndexOf(RegExp(r'[\\/]'));
  final dir = idx < 0 ? '.' : outputPath.substring(0, idx);
  final name = idx < 0 ? outputPath : outputPath.substring(idx + 1);
  return '$dir$sep.$name.part.mp4';
}

class Exporter {
  Exporter(this.store, {FreeSpaceProbe? freeSpace}) : _freeSpace = freeSpace ?? nativeFreeSpace;

  final ProjectStore store;
  final FreeSpaceProbe _freeSpace;

  Future<ExportResult> export(
    Project project,
    String outputPath,
    ExportPreset preset, {
    bool preferHardware = true,
    void Function(ExportProgress progress)? onProgress,
    CancelToken? cancel,
  }) async {
    final watch = Stopwatch()..start();
    final audio = project.audio;
    if (audio == null) throw ExportFailed('The project has no audio track.');
    final audioAsset = project.assetById(audio.assetId);
    if (audioAsset == null) throw ExportFailed('The audio file is missing from the project.');
    final audioFile = store.assetFile(project, audioAsset);
    if (!await audioFile.exists()) throw ExportFailed('The audio file is missing from the project folder.');
    final fps = project.canvas.fps;
    final frames = project.frameCount;
    if (frames <= 0) throw ExportFailed('The project duration is empty.');
    final durationUs = fps.frameStartUs(frames);
    final audioFrames = sampleIndexAtUs(durationUs, exportSampleRate);
    final needed = estimateExportBytes(preset, durationUs);
    final available = _freeSpace(parentDirectoryOf(outputPath));
    if (available != null && available < needed) throw ExportNoSpace(needed, available);
    onProgress?.call(ExportProgress(ExportPhase.preparing, 0, frames));

    final tempPath = _temporaryPathFor(outputPath);
    final images = await loadSceneImages(project, store, maxWidth: preset.width, maxHeight: preset.height);
    final features = await loadFeaturesForExport(store, project);
    final sceneAudio = features == null
        ? null
        : SceneAudio(features, tempo: TempoEstimate.fromJson(project.extra['tempo']) ?? estimateTempo(features));
    final port = ReceivePort();
    final errors = ReceivePort();
    final inbox = _Inbox(port);
    Isolate? isolate;
    SendPort? toWorker;
    var finished = false;
    var workerGone = false;
    Future<Map<String, Object?>> receive() async {
      final m = _asMap(await inbox.next());
      if (m['type'] == 'error' || m['type'] == 'aborted' || m['type'] == 'done') workerGone = true;
      return m;
    }
    try {
      errors.listen((Object? e) => port.sendPort.send(<String, Object?>{'type': 'error', 'message': '$e'}));
      isolate = await Isolate.spawn<_WorkerStart>(
        _encoderMain,
        _WorkerStart(
          reply: port.sendPort,
          outputPath: tempPath,
          audioPath: audioFile.path,
          audioStartUs: audio.sourceStartUs,
          gain: audio.gain,
          frames: frames,
          audioFrames: audioFrames,
          fpsNumerator: fps.numerator,
          fpsDenominator: fps.denominator,
          width: preset.width,
          height: preset.height,
          videoKbps: preset.videoKbps,
          preferHardware: preferHardware,
        ),
        onError: errors.sendPort,
      );
      final first = await inbox.next();
      if (first is! SendPort) throw ExportFailed(_describe(first));
      toWorker = first;
      final readyMap = await receive();
      if (readyMap['type'] != 'ready') throw ExportFailed(_describe(readyMap));
      final hardware = readyMap['hardware'] == true;
      final clipped = (readyMap['clipped'] as int?) ?? 0;
      final endedEarly = readyMap['ended'] == true;

      Uint8List? staticFrame;
      if (isStaticScene(project)) {
        staticFrame = await renderFrameRgba(project, 0, images, preset.width, preset.height, audio: sceneAudio);
      }
      var inFlight = 0;
      var done = 0;
      Future<void> awaitAck() async {
        final m = await receive();
        if (m['type'] != 'ack') throw ExportFailed(_describe(m));
        inFlight--;
        done++;
        if (done % 3 == 0 || done == frames) {
          onProgress?.call(ExportProgress(ExportPhase.encoding, done, frames));
        }
      }

      for (var n = 0; n < frames; n++) {
        if (cancel?.isCancelled ?? false) throw ExportCancelled();
        final rgba = staticFrame ?? await renderFrameRgba(project, n, images, preset.width, preset.height, audio: sceneAudio);
        toWorker.send(<String, Object?>{
          'type': 'frame',
          'index': n,
          'data': TransferableTypedData.fromList(<TypedData>[rgba]),
        });
        inFlight++;
        while (inFlight >= 3) {
          await awaitAck();
        }
      }
      while (inFlight > 0) {
        await awaitAck();
      }
      if (cancel?.isCancelled ?? false) throw ExportCancelled();
      onProgress?.call(ExportProgress(ExportPhase.finalizing, frames, frames));
      toWorker.send(<String, Object?>{'type': 'finish'});
      final end = await receive();
      if (end['type'] != 'done') throw ExportFailed(_describe(end));
      finished = true;
      final temp = File(tempPath);
      if (!await temp.exists() || await temp.length() == 0) throw ExportFailed('The encoder produced no file.');
      final target = File(outputPath);
      if (await target.exists()) await target.delete();
      await temp.rename(outputPath);
      watch.stop();
      return ExportResult(
        path: outputPath,
        frames: frames,
        hardware: hardware,
        elapsed: watch.elapsed,
        clippedSamples: clipped,
        audioEndedEarly: endedEarly,
      );
    } finally {
      if (!finished && toWorker != null && !workerGone) {
        toWorker.send(<String, Object?>{'type': 'abort'});
        for (var i = 0; i < 8; i++) {
          final m = await inbox.next().timeout(const Duration(seconds: 10), onTimeout: () => null);
          if (m == null) break;
          final map = _asMap(m);
          if (map['type'] == 'aborted' || map['type'] == 'error') break;
        }
      }
      isolate?.kill(priority: Isolate.beforeNextEvent);
      await inbox.close();
      port.close();
      errors.close();
      images.dispose();
      if (!finished) {
        final temp = File(tempPath);
        if (await temp.exists()) {
          try {
            await temp.delete();
          } on FileSystemException {
            await Future<void>.delayed(const Duration(milliseconds: 300));
            if (await temp.exists()) await temp.delete();
          }
        }
      }
    }
  }
}

Map<String, Object?> _asMap(Object? m) => m is Map<Object?, Object?> ? m.cast<String, Object?>() : <String, Object?>{'type': 'unknown', 'message': '$m'};

String _describe(Object? m) {
  final map = _asMap(m);
  return (map['message'] as String?) ?? 'Unexpected encoder response: $m';
}

Future<void> _encoderMain(_WorkerStart s) async {
  final inbox = ReceivePort();
  s.reply.send(inbox.sendPort);
  NativeVideoEncoder? encoder;
  try {
    final media = NativeMedia.open();
    final reader = NativeAudioReader.open(media, s.audioPath);
    TrimmedAudio audio;
    try {
      audio = loadTrimmedStereo48k(reader, startUs: s.audioStartUs, outFrames: s.audioFrames, gain: s.gain);
    } finally {
      reader.close();
    }
    NativeVideoEncoder open(bool hardware) => NativeVideoEncoder.open(
          media,
          path: s.outputPath,
          width: s.width,
          height: s.height,
          fpsNumerator: s.fpsNumerator,
          fpsDenominator: s.fpsDenominator,
          videoKbps: s.videoKbps,
          sampleRate: exportSampleRate,
          channels: exportChannels,
          audioKbps: 192,
          hardware: hardware,
        );
    NativeVideoEncoder enc;
    if (s.preferHardware) {
      try {
        enc = open(true);
      } on MediaException {
        enc = open(false);
      }
    } else {
      enc = open(false);
    }
    encoder = enc;
    final audioUpfront = Platform.isIOS;
    if (audioUpfront) {
      const chunk = exportSampleRate ~/ 10;
      for (var a = 0; a < s.audioFrames; a += chunk) {
        final n = math.min(chunk, s.audioFrames - a);
        enc.writeAudio(audio.pcm, a, n, (a * 10000000 * 2 + exportSampleRate) ~/ (exportSampleRate * 2));
      }
    }
    final fps = FrameRate(s.fpsNumerator, s.fpsDenominator);
    s.reply.send(<String, Object?>{
      'type': 'ready',
      'hardware': enc.hardware,
      'clipped': audio.clippedSamples,
      'ended': audio.sourceEnded,
    });
    await for (final Object? raw in inbox) {
      final m = _asMap(raw);
      switch (m['type']) {
        case 'frame':
          final n = m['index']! as int;
          final bytes = (m['data']! as TransferableTypedData).materialize().asUint8List();
          final t0 = fps.frameStartUs(n);
          final t1 = fps.frameStartUs(n + 1);
          final s0 = sampleIndexAtUs(t0, exportSampleRate);
          final s1 = n + 1 >= s.frames ? s.audioFrames : sampleIndexAtUs(t1, exportSampleRate);
          if (!audioUpfront && s1 > s0) {
            final apts = (s0 * 10000000 * 2 + exportSampleRate) ~/ (exportSampleRate * 2);
            enc.writeAudio(audio.pcm, s0, s1 - s0, apts);
          }
          enc.writeVideo(bytes, t0 * 10, (t1 - t0) * 10);
          s.reply.send(<String, Object?>{'type': 'ack', 'index': n});
        case 'finish':
          enc.finish();
          s.reply.send(<String, Object?>{'type': 'done'});
          inbox.close();
        case 'abort':
          enc.abort();
          s.reply.send(<String, Object?>{'type': 'aborted'});
          inbox.close();
      }
    }
  } catch (e) {
    encoder?.abort();
    s.reply.send(<String, Object?>{'type': 'error', 'message': '$e'});
    inbox.close();
  }
}
