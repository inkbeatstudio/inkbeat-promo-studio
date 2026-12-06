import 'dart:isolate';

import '../media/audio_pipeline.dart';
import '../media/native_media.dart';
import '../media/waveform.dart';

class PreviewPlayer {
  NativeMedia? _media;
  NativeAudioPlayer? _player;
  String? _key;
  int _durationUs = 0;

  bool get isPlaying => _player?.isPlaying ?? false;

  int? get positionUs {
    final p = _player;
    if (p == null) return null;
    final f = p.positionFrames;
    if (f < 0) return null;
    final us = (f * 1000000) ~/ exportSampleRate;
    return us > _durationUs ? _durationUs : us;
  }

  Future<void> play({required String path, required int startUs, required int durationUs, required double gain}) async {
    final key = '$path|$startUs|$durationUs|$gain';
    if (_key != key || _player == null) {
      stop();
      _player?.close();
      _player = null;
      final pcm = await Isolate.run(() => decodeFragmentForPreview(path, startUs, durationUs, gain));
      final media = _media ??= NativeMedia.open();
      _player = NativeAudioPlayer.open(media, pcm, exportSampleRate);
      _key = key;
      _durationUs = durationUs;
    }
    _player!.play(0);
  }

  void stop() => _player?.stop();

  void dispose() {
    _player?.close();
    _player = null;
    _key = null;
  }
}
