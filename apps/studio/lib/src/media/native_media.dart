import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'audio_pipeline.dart';

final class IbAudioInfo extends Struct {
  @Int32()
  external int sampleRate;

  @Int32()
  external int channels;

  @Int64()
  external int durationUs;

  @Int32()
  external int compressed;
}

class MediaException implements Exception {
  MediaException(this.message);

  final String message;

  @override
  String toString() => message;
}

class NativeMedia {
  NativeMedia._(this._lib);

  static String get libraryName {
    if (Platform.isAndroid) return 'libinkbeat_media.so';
    if (Platform.isIOS) return '(process)';
    return 'inkbeat_media.dll';
  }

  static NativeMedia? _cached;

  static NativeMedia open() {
    final cached = _cached;
    if (cached != null) return cached;
    try {
      final lib = Platform.isIOS ? DynamicLibrary.process() : DynamicLibrary.open(libraryName);
      return _cached = NativeMedia._(lib);
    } on ArgumentError catch (e) {
      throw MediaException('Cannot load $libraryName: $e');
    }
  }

  final DynamicLibrary _lib;

  late final int Function() version = _lib.lookupFunction<Int32 Function(), int Function()>('ib_version');

  late final Pointer<Uint8> Function() _lastError =
      _lib.lookupFunction<Pointer<Uint8> Function(), Pointer<Uint8> Function()>('ib_last_error');

  late final Pointer<Void> Function(int) _alloc =
      _lib.lookupFunction<Pointer<Void> Function(Int64), Pointer<Void> Function(int)>('ib_alloc');

  late final void Function(Pointer<Void>) _free =
      _lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('ib_free');

  late final int Function(Pointer<Uint8>) _freeSpace =
      _lib.lookupFunction<Int64 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('ib_free_space');

  int? freeSpaceBytes(String directory) {
    final p = _utf8Path(directory);
    try {
      final v = _freeSpace(p);
      return v < 0 ? null : v;
    } finally {
      _free(p.cast<Void>());
    }
  }

  late final Pointer<Void> Function(Pointer<Uint8>, Pointer<IbAudioInfo>) _audioOpen = _lib.lookupFunction<
      Pointer<Void> Function(Pointer<Uint8>, Pointer<IbAudioInfo>),
      Pointer<Void> Function(Pointer<Uint8>, Pointer<IbAudioInfo>)>('ib_audio_open');

  late final int Function(Pointer<Void>, Pointer<Float>, int) _audioRead = _lib.lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Float>, Int32),
      int Function(Pointer<Void>, Pointer<Float>, int)>('ib_audio_read');

  late final int Function(Pointer<Void>, int) _audioSeek =
      _lib.lookupFunction<Int32 Function(Pointer<Void>, Int64), int Function(Pointer<Void>, int)>('ib_audio_seek');

  late final void Function(Pointer<Void>) _audioClose =
      _lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('ib_audio_close');

  late final Pointer<Void> Function(Pointer<Uint8>, int, int, int, int, int, int, int, int, int) _encoderOpen =
      _lib.lookupFunction<
          Pointer<Void> Function(Pointer<Uint8>, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32),
          Pointer<Void> Function(Pointer<Uint8>, int, int, int, int, int, int, int, int, int)>('ib_encoder_open');

  late final int Function(Pointer<Void>, Pointer<Uint8>, int, int, int) _encoderVideo = _lib.lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Uint8>, Int32, Int64, Int64),
      int Function(Pointer<Void>, Pointer<Uint8>, int, int, int)>('ib_encoder_video');

  late final int Function(Pointer<Void>, Pointer<Int16>, int, int) _encoderAudio = _lib.lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Int16>, Int32, Int64),
      int Function(Pointer<Void>, Pointer<Int16>, int, int)>('ib_encoder_audio');

  late final int Function(Pointer<Void>) _encoderFinish =
      _lib.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('ib_encoder_finish');

  late final void Function(Pointer<Void>) _encoderAbort =
      _lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('ib_encoder_abort');

  late final Pointer<Void> Function(Pointer<Int16>, int, int, int) _playerOpen = _lib.lookupFunction<
      Pointer<Void> Function(Pointer<Int16>, Int32, Int32, Int32),
      Pointer<Void> Function(Pointer<Int16>, int, int, int)>('ib_player_open');

  late final int Function(Pointer<Void>, int) _playerPlay =
      _lib.lookupFunction<Int32 Function(Pointer<Void>, Int32), int Function(Pointer<Void>, int)>('ib_player_play');

  late final int Function(Pointer<Void>) _playerStop =
      _lib.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('ib_player_stop');

  late final int Function(Pointer<Void>) _playerPosition =
      _lib.lookupFunction<Int64 Function(Pointer<Void>), int Function(Pointer<Void>)>('ib_player_position');

  late final int Function(Pointer<Void>) _playerIsPlaying =
      _lib.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('ib_player_is_playing');

  late final void Function(Pointer<Void>) _playerClose =
      _lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('ib_player_close');

  String lastError() {
    final p = _lastError();
    if (p.address == 0) return '';
    final bytes = <int>[];
    for (var i = 0; i < 4096; i++) {
      final b = p[i];
      if (b == 0) break;
      bytes.add(b);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  Pointer<Uint8> _allocBytes(int size) {
    final p = _alloc(size);
    if (p.address == 0) throw MediaException('Out of native memory ($size bytes)');
    return p.cast<Uint8>();
  }

  Pointer<Uint8> _utf8Path(String path) {
    final encoded = utf8.encode(path);
    final p = _allocBytes(encoded.length + 1);
    final view = p.asTypedList(encoded.length + 1);
    view.setAll(0, encoded);
    view[encoded.length] = 0;
    return p;
  }
}

class NativeAudioReader implements AudioFrameSource {
  NativeAudioReader._(this._media, this._handle, this.sampleRate, this.channels, this.durationUs, this.compressed)
      : _buffer = _media._allocBytes(_chunkFrames * channels * 4).cast<Float>();

  static const int _chunkFrames = 8192;

  static NativeAudioReader open(NativeMedia media, String path) {
    final pathPtr = media._utf8Path(path);
    final info = media._allocBytes(sizeOf<IbAudioInfo>()).cast<IbAudioInfo>();
    try {
      final handle = media._audioOpen(pathPtr, info);
      if (handle.address == 0) throw MediaException(media.lastError());
      final ref = info.ref;
      return NativeAudioReader._(media, handle, ref.sampleRate, ref.channels, ref.durationUs, ref.compressed != 0);
    } finally {
      media._free(pathPtr.cast<Void>());
      media._free(info.cast<Void>());
    }
  }

  final NativeMedia _media;
  Pointer<Void> _handle;
  final Pointer<Float> _buffer;
  @override
  final int sampleRate;
  @override
  final int channels;
  final int durationUs;
  final bool compressed;

  bool get isClosed => _handle.address == 0;

  @override
  void seekUs(int positionUs) {
    _ensureOpen();
    if (_media._audioSeek(_handle, positionUs) != 0) throw MediaException(_media.lastError());
  }

  @override
  Float32List read(int maxFrames) {
    _ensureOpen();
    final want = maxFrames < _chunkFrames ? maxFrames : _chunkFrames;
    final got = _media._audioRead(_handle, _buffer, want);
    if (got < 0) throw MediaException(_media.lastError());
    return Float32List.fromList(_buffer.asTypedList(got * channels));
  }

  void close() {
    if (isClosed) return;
    _media._audioClose(_handle);
    _media._free(_buffer.cast<Void>());
    _handle = Pointer<Void>.fromAddress(0);
  }

  void _ensureOpen() {
    if (isClosed) throw StateError('audio reader is closed');
  }
}

class NativeVideoEncoder {
  NativeVideoEncoder._(this._media, this._handle, this.width, this.height, this.channels, this.sampleRate, this.hardware)
      : _frame = _media._allocBytes(width * height * 4),
        _pcm = _media._allocBytes(_maxAudioFrames * (channels == 0 ? 1 : channels) * 2).cast<Int16>();

  static const int _maxAudioFrames = 48000;

  static NativeVideoEncoder open(
    NativeMedia media, {
    required String path,
    required int width,
    required int height,
    required int fpsNumerator,
    required int fpsDenominator,
    required int videoKbps,
    required int sampleRate,
    required int channels,
    required int audioKbps,
    required bool hardware,
  }) {
    final pathPtr = media._utf8Path(path);
    try {
      final handle = media._encoderOpen(pathPtr, width, height, fpsNumerator, fpsDenominator, videoKbps, sampleRate,
          channels, audioKbps, hardware ? 1 : 0);
      if (handle.address == 0) throw MediaException(media.lastError());
      return NativeVideoEncoder._(media, handle, width, height, channels, sampleRate, hardware);
    } finally {
      media._free(pathPtr.cast<Void>());
    }
  }

  final NativeMedia _media;
  Pointer<Void> _handle;
  final Pointer<Uint8> _frame;
  final Pointer<Int16> _pcm;
  final int width;
  final int height;
  final int channels;
  final int sampleRate;
  final bool hardware;

  bool get isClosed => _handle.address == 0;

  void writeVideo(Uint8List rgba, int pts100ns, int duration100ns) {
    _ensureOpen();
    final size = width * height * 4;
    if (rgba.length < size) throw ArgumentError('frame has ${rgba.length} bytes, expected $size');
    _frame.asTypedList(size).setRange(0, size, rgba);
    if (_media._encoderVideo(_handle, _frame, width * 4, pts100ns, duration100ns) != 0) {
      throw MediaException(_media.lastError());
    }
  }

  void writeAudio(Int16List interleaved, int startFrame, int frames, int pts100ns) {
    _ensureOpen();
    var offset = 0;
    while (offset < frames) {
      final n = (frames - offset) < _maxAudioFrames ? frames - offset : _maxAudioFrames;
      final start = (startFrame + offset) * channels;
      _pcm.asTypedList(n * channels).setRange(0, n * channels, interleaved, start);
      final pts = pts100ns + (offset * 10000000 * 2 + sampleRate) ~/ (sampleRate * 2);
      if (_media._encoderAudio(_handle, _pcm, n, pts) != 0) throw MediaException(_media.lastError());
      offset += n;
    }
  }

  void finish() {
    _ensureOpen();
    final rc = _media._encoderFinish(_handle);
    _release();
    if (rc != 0) throw MediaException(_media.lastError());
  }

  void abort() {
    if (isClosed) return;
    _media._encoderAbort(_handle);
    _release();
  }

  void _release() {
    _handle = Pointer<Void>.fromAddress(0);
    _media._free(_frame.cast<Void>());
    _media._free(_pcm.cast<Void>());
  }

  void _ensureOpen() {
    if (isClosed) throw StateError('encoder is closed');
  }
}

class NativeAudioPlayer {
  NativeAudioPlayer._(this._media, this._handle, this.frames, this.sampleRate);

  static NativeAudioPlayer open(NativeMedia media, Int16List interleavedStereo, int sampleRate) {
    final frames = interleavedStereo.length ~/ 2;
    if (frames <= 0) throw MediaException('Nothing to play');
    final buffer = media._allocBytes(interleavedStereo.length * 2).cast<Int16>();
    try {
      buffer.asTypedList(interleavedStereo.length).setAll(0, interleavedStereo);
      final handle = media._playerOpen(buffer, frames, sampleRate, 2);
      if (handle.address == 0) throw MediaException(media.lastError());
      return NativeAudioPlayer._(media, handle, frames, sampleRate);
    } finally {
      media._free(buffer.cast<Void>());
    }
  }

  final NativeMedia _media;
  Pointer<Void> _handle;
  final int frames;
  final int sampleRate;

  bool get isClosed => _handle.address == 0;

  void play(int startFrame) {
    if (isClosed) throw StateError('player is closed');
    if (_media._playerPlay(_handle, startFrame) != 0) throw MediaException(_media.lastError());
  }

  void stop() {
    if (!isClosed) _media._playerStop(_handle);
  }

  int get positionFrames => isClosed ? -1 : _media._playerPosition(_handle);

  bool get isPlaying => !isClosed && _media._playerIsPlaying(_handle) != 0;

  void close() {
    if (isClosed) return;
    _media._playerClose(_handle);
    _handle = Pointer<Void>.fromAddress(0);
  }
}
