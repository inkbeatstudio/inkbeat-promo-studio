import 'animation.dart';
import 'lyrics.dart';
import 'rhythm.dart';
import 'text_style.dart';
import 'time.dart';

const int currentSchemaVersion = 2;
const int maxDurationUs = 15 * 60 * microsPerSecond;
const int maxTextLength = 200;

enum AssetType { audio, image, video }

enum ImageFit { cover, contain }

enum ImageMask { none, circle, rounded }

enum VisualizerStyle { bars, mirror, circle, wave, pulse, progress }

enum LyricsMode { line, karaoke, words }

enum EffectKind { grain, rain, snow, fog, lightLeak, vignette, dust }

enum RhythmGame { tiles, jump, runner, lanes, hop, ring, snake, catcher }

class CanvasSpec {
  const CanvasSpec({required this.width, required this.height, required this.fps});

  final int width;
  final int height;
  final FrameRate fps;

  static const CanvasSpec vertical1080 = CanvasSpec(width: 1080, height: 1920, fps: FrameRate.fps30);

  CanvasSpec copyWith({int? width, int? height, FrameRate? fps}) =>
      CanvasSpec(width: width ?? this.width, height: height ?? this.height, fps: fps ?? this.fps);

  @override
  bool operator ==(Object other) =>
      other is CanvasSpec && other.width == width && other.height == height && other.fps == fps;

  @override
  int get hashCode => Object.hash(width, height, fps);
}

class Asset {
  const Asset({
    required this.id,
    required this.path,
    required this.type,
    this.sha256,
    this.originalName,
    this.bytes,
  });

  final String id;
  final String path;
  final AssetType type;
  final String? sha256;
  final String? originalName;
  final int? bytes;

  @override
  bool operator ==(Object other) =>
      other is Asset &&
      other.id == id &&
      other.path == path &&
      other.type == type &&
      other.sha256 == sha256 &&
      other.originalName == originalName &&
      other.bytes == bytes;

  @override
  int get hashCode => Object.hash(id, path, type, sha256, originalName, bytes);
}

class AudioTrack {
  const AudioTrack({required this.assetId, this.sourceStartUs = 0, this.gain = 1.0});

  final String assetId;
  final int sourceStartUs;
  final double gain;

  AudioTrack copyWith({String? assetId, int? sourceStartUs, double? gain}) => AudioTrack(
        assetId: assetId ?? this.assetId,
        sourceStartUs: sourceStartUs ?? this.sourceStartUs,
        gain: gain ?? this.gain,
      );

  @override
  bool operator ==(Object other) =>
      other is AudioTrack && other.assetId == assetId && other.sourceStartUs == sourceStartUs && other.gain == gain;

  @override
  int get hashCode => Object.hash(assetId, sourceStartUs, gain);
}

sealed class Layer {
  const Layer({required this.id, required this.startUs, required this.endUs, required this.z});

  final String id;
  final int startUs;
  final int endUs;
  final int z;

  int get durationUs => endUs - startUs;

  bool activeAt(int timeUs) => timeUs >= startUs && timeUs < endUs;

  int localTime(int timeUs) => timeUs - startUs;
}

class ImageLayer extends Layer {
  const ImageLayer({
    required super.id,
    required super.startUs,
    required super.endUs,
    required super.z,
    required this.assetId,
    this.fit = ImageFit.cover,
    this.transform = Transform2D.centered,
    this.mask = ImageMask.none,
    this.blur = 0,
  });

  final String assetId;
  final ImageFit fit;
  final Transform2D transform;
  final ImageMask mask;
  final double blur;

  ImageLayer copyWith({
    String? id,
    String? assetId,
    ImageFit? fit,
    int? startUs,
    int? endUs,
    int? z,
    Transform2D? transform,
    ImageMask? mask,
    double? blur,
  }) =>
      ImageLayer(
        id: id ?? this.id,
        startUs: startUs ?? this.startUs,
        endUs: endUs ?? this.endUs,
        z: z ?? this.z,
        assetId: assetId ?? this.assetId,
        fit: fit ?? this.fit,
        transform: transform ?? this.transform,
        mask: mask ?? this.mask,
        blur: blur ?? this.blur,
      );

  @override
  bool operator ==(Object other) =>
      other is ImageLayer &&
      other.id == id &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.z == z &&
      other.assetId == assetId &&
      other.fit == fit &&
      other.transform == transform &&
      other.mask == mask &&
      other.blur == blur;

  @override
  int get hashCode => Object.hash(id, startUs, endUs, z, assetId, fit, transform, mask, blur);
}

class TextLayer extends Layer {
  const TextLayer({
    required super.id,
    required super.startUs,
    required super.endUs,
    required super.z,
    required this.text,
    this.transform = Transform2D.title,
    this.style = TextAppearance.title,
  });

  final String text;
  final Transform2D transform;
  final TextAppearance style;

  double get x => transform.x.value;
  double get y => transform.y.value;

  TextLayer copyWith({
    String? id,
    String? text,
    double? x,
    double? y,
    int? startUs,
    int? endUs,
    int? z,
    Transform2D? transform,
    TextAppearance? style,
  }) {
    var t = transform ?? this.transform;
    if (x != null) t = t.withProperty(AnimProperty.x, t.x.withValue(x));
    if (y != null) t = t.withProperty(AnimProperty.y, t.y.withValue(y));
    return TextLayer(
      id: id ?? this.id,
      startUs: startUs ?? this.startUs,
      endUs: endUs ?? this.endUs,
      z: z ?? this.z,
      text: text ?? this.text,
      transform: t,
      style: style ?? this.style,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TextLayer &&
      other.id == id &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.z == z &&
      other.text == text &&
      other.transform == transform &&
      other.style == style;

  @override
  int get hashCode => Object.hash(id, startUs, endUs, z, text, transform, style);
}

enum ShapeKind { rectangle, ellipse }

class ShapeLayer extends Layer {
  const ShapeLayer({
    required super.id,
    required super.startUs,
    required super.endUs,
    required super.z,
    this.kind = ShapeKind.rectangle,
    this.width = 1,
    this.height = 1,
    this.radius = 0,
    this.color = 0xFF101216,
    this.color2,
    this.transform = Transform2D.centered,
  });

  final ShapeKind kind;
  final double width;
  final double height;
  final double radius;
  final int color;
  final int? color2;
  final Transform2D transform;

  ShapeLayer copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? z,
    ShapeKind? kind,
    double? width,
    double? height,
    double? radius,
    int? color,
    int? color2,
    bool clearColor2 = false,
    Transform2D? transform,
  }) =>
      ShapeLayer(
        id: id ?? this.id,
        startUs: startUs ?? this.startUs,
        endUs: endUs ?? this.endUs,
        z: z ?? this.z,
        kind: kind ?? this.kind,
        width: width ?? this.width,
        height: height ?? this.height,
        radius: radius ?? this.radius,
        color: color ?? this.color,
        color2: clearColor2 ? null : (color2 ?? this.color2),
        transform: transform ?? this.transform,
      );

  @override
  bool operator ==(Object other) =>
      other is ShapeLayer &&
      other.id == id &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.z == z &&
      other.kind == kind &&
      other.width == width &&
      other.height == height &&
      other.radius == radius &&
      other.color == color &&
      other.color2 == color2 &&
      other.transform == transform;

  @override
  int get hashCode => Object.hash(id, startUs, endUs, z, kind, width, height, radius, color, color2, transform);
}

class VisualizerLayer extends Layer {
  const VisualizerLayer({
    required super.id,
    required super.startUs,
    required super.endUs,
    required super.z,
    this.style = VisualizerStyle.bars,
    this.bands = 32,
    this.width = 0.8,
    this.height = 0.18,
    this.color = 0xFFF2F4F7,
    this.color2,
    this.sensitivity = 1,
    this.attackMs = 30,
    this.releaseMs = 220,
    this.thickness = 0.6,
    this.transform = Transform2D.centered,
  });

  static const int minBands = 4;
  static const int maxBands = 96;

  final VisualizerStyle style;
  final int bands;
  final double width;
  final double height;
  final int color;
  final int? color2;
  final double sensitivity;
  final double attackMs;
  final double releaseMs;
  final double thickness;
  final Transform2D transform;

  VisualizerLayer copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? z,
    VisualizerStyle? style,
    int? bands,
    double? width,
    double? height,
    int? color,
    int? color2,
    bool clearColor2 = false,
    double? sensitivity,
    double? attackMs,
    double? releaseMs,
    double? thickness,
    Transform2D? transform,
  }) =>
      VisualizerLayer(
        id: id ?? this.id,
        startUs: startUs ?? this.startUs,
        endUs: endUs ?? this.endUs,
        z: z ?? this.z,
        style: style ?? this.style,
        bands: bands ?? this.bands,
        width: width ?? this.width,
        height: height ?? this.height,
        color: color ?? this.color,
        color2: clearColor2 ? null : (color2 ?? this.color2),
        sensitivity: sensitivity ?? this.sensitivity,
        attackMs: attackMs ?? this.attackMs,
        releaseMs: releaseMs ?? this.releaseMs,
        thickness: thickness ?? this.thickness,
        transform: transform ?? this.transform,
      );

  @override
  bool operator ==(Object other) =>
      other is VisualizerLayer &&
      other.id == id &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.z == z &&
      other.style == style &&
      other.bands == bands &&
      other.width == width &&
      other.height == height &&
      other.color == color &&
      other.color2 == color2 &&
      other.sensitivity == sensitivity &&
      other.attackMs == attackMs &&
      other.releaseMs == releaseMs &&
      other.thickness == thickness &&
      other.transform == transform;

  @override
  int get hashCode => Object.hash(id, startUs, endUs, z, style, bands, width, height, color, color2, sensitivity,
      attackMs, releaseMs, thickness, transform);
}

class LyricsLayer extends Layer {
  const LyricsLayer({
    required super.id,
    required super.startUs,
    required super.endUs,
    required super.z,
    this.lines = const <LyricLine>[],
    this.mode = LyricsMode.karaoke,
    this.style = const TextAppearance(size: 0.04, box: null, shadow: TextShadow()),
    this.highlightColor = 0xFFFFD166,
    this.showNext = true,
    this.transform = const Transform2D(y: AnimatedValue(0.7)),
  });

  final List<LyricLine> lines;
  final LyricsMode mode;
  final TextAppearance style;
  final int highlightColor;
  final bool showNext;
  final Transform2D transform;

  LyricsLayer copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? z,
    List<LyricLine>? lines,
    LyricsMode? mode,
    TextAppearance? style,
    int? highlightColor,
    bool? showNext,
    Transform2D? transform,
  }) =>
      LyricsLayer(
        id: id ?? this.id,
        startUs: startUs ?? this.startUs,
        endUs: endUs ?? this.endUs,
        z: z ?? this.z,
        lines: lines ?? this.lines,
        mode: mode ?? this.mode,
        style: style ?? this.style,
        highlightColor: highlightColor ?? this.highlightColor,
        showNext: showNext ?? this.showNext,
        transform: transform ?? this.transform,
      );

  @override
  bool operator ==(Object other) {
    if (other is! LyricsLayer ||
        other.id != id ||
        other.startUs != startUs ||
        other.endUs != endUs ||
        other.z != z ||
        other.mode != mode ||
        other.style != style ||
        other.highlightColor != highlightColor ||
        other.showNext != showNext ||
        other.transform != transform ||
        other.lines.length != lines.length) {
      return false;
    }
    for (var i = 0; i < lines.length; i++) {
      if (other.lines[i] != lines[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(id, startUs, endUs, z, mode, style, highlightColor, showNext, transform, Object.hashAll(lines));
}

class EffectLayer extends Layer {
  const EffectLayer({
    required super.id,
    required super.startUs,
    required super.endUs,
    required super.z,
    this.kind = EffectKind.grain,
    this.intensity = 0.5,
    this.speed = 1,
    this.color = 0xFFFFFFFF,
    this.seed = 1,
    this.transform = Transform2D.centered,
  });

  final EffectKind kind;
  final double intensity;
  final double speed;
  final int color;
  final int seed;
  final Transform2D transform;

  EffectLayer copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? z,
    EffectKind? kind,
    double? intensity,
    double? speed,
    int? color,
    int? seed,
    Transform2D? transform,
  }) =>
      EffectLayer(
        id: id ?? this.id,
        startUs: startUs ?? this.startUs,
        endUs: endUs ?? this.endUs,
        z: z ?? this.z,
        kind: kind ?? this.kind,
        intensity: intensity ?? this.intensity,
        speed: speed ?? this.speed,
        color: color ?? this.color,
        seed: seed ?? this.seed,
        transform: transform ?? this.transform,
      );

  @override
  bool operator ==(Object other) =>
      other is EffectLayer &&
      other.id == id &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.z == z &&
      other.kind == kind &&
      other.intensity == intensity &&
      other.speed == speed &&
      other.color == color &&
      other.seed == seed &&
      other.transform == transform;

  @override
  int get hashCode => Object.hash(id, startUs, endUs, z, kind, intensity, speed, color, seed, transform);
}

class RhythmLayer extends Layer {
  const RhythmLayer({
    required super.id,
    required super.startUs,
    required super.endUs,
    required super.z,
    this.game = RhythmGame.tiles,
    this.color = 0xFFF2F4F7,
    this.accentColor = 0xFFFFD166,
    this.lanes = 4,
    this.lookaheadMs = 1400,
    this.sensitivity = 0.5,
    this.width = 0.9,
    this.height = 0.6,
    this.transform = Transform2D.centered,
    this.taps = const <RhythmTap>[],
    this.showHud = true,
  });

  final RhythmGame game;
  final int color;
  final int accentColor;
  final int lanes;
  final double lookaheadMs;
  final double sensitivity;
  final double width;
  final double height;
  final Transform2D transform;
  final List<RhythmTap> taps;
  final bool showHud;

  bool get recorded => taps.isNotEmpty;

  RhythmLayer copyWith({
    String? id,
    int? startUs,
    int? endUs,
    int? z,
    RhythmGame? game,
    int? color,
    int? accentColor,
    int? lanes,
    double? lookaheadMs,
    double? sensitivity,
    double? width,
    double? height,
    Transform2D? transform,
    List<RhythmTap>? taps,
    bool? showHud,
  }) =>
      RhythmLayer(
        id: id ?? this.id,
        startUs: startUs ?? this.startUs,
        endUs: endUs ?? this.endUs,
        z: z ?? this.z,
        game: game ?? this.game,
        color: color ?? this.color,
        accentColor: accentColor ?? this.accentColor,
        lanes: lanes ?? this.lanes,
        lookaheadMs: lookaheadMs ?? this.lookaheadMs,
        sensitivity: sensitivity ?? this.sensitivity,
        width: width ?? this.width,
        height: height ?? this.height,
        transform: transform ?? this.transform,
        taps: taps ?? this.taps,
        showHud: showHud ?? this.showHud,
      );

  @override
  bool operator ==(Object other) =>
      other is RhythmLayer &&
      other.showHud == showHud &&
      _sameTaps(other.taps, taps) &&
      other.id == id &&
      other.startUs == startUs &&
      other.endUs == endUs &&
      other.z == z &&
      other.game == game &&
      other.color == color &&
      other.accentColor == accentColor &&
      other.lanes == lanes &&
      other.lookaheadMs == lookaheadMs &&
      other.sensitivity == sensitivity &&
      other.width == width &&
      other.height == height &&
      other.transform == transform;

  @override
  int get hashCode =>
      Object.hash(id, startUs, endUs, z, game, color, accentColor, lanes, lookaheadMs, sensitivity, width, height, transform,
          showHud, Object.hashAll(taps));
}

bool _sameTaps(List<RhythmTap> a, List<RhythmTap> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class UnknownLayer extends Layer {
  const UnknownLayer({
    required super.id,
    required super.startUs,
    required super.endUs,
    required super.z,
    required this.type,
    required this.raw,
  });

  final String type;
  final Map<String, Object?> raw;

  UnknownLayer copyWith({String? id, int? startUs, int? endUs, int? z}) => UnknownLayer(
        id: id ?? this.id,
        startUs: startUs ?? this.startUs,
        endUs: endUs ?? this.endUs,
        z: z ?? this.z,
        type: type,
        raw: raw,
      );
}

class Project {
  const Project({
    required this.id,
    required this.title,
    this.artist = '',
    this.canvas = CanvasSpec.vertical1080,
    required this.durationUs,
    this.seed = 0,
    this.assets = const <Asset>[],
    this.audio,
    this.layers = const <Layer>[],
    this.createdAt,
    this.updatedAt,
    this.extra = const <String, Object?>{},
  });

  final String id;
  final String title;
  final String artist;
  final CanvasSpec canvas;
  final int durationUs;
  final int seed;
  final List<Asset> assets;
  final AudioTrack? audio;
  final List<Layer> layers;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final Map<String, Object?> extra;

  int get frameCount => canvas.fps.frameCountFor(durationUs);

  bool get archived => extra['archived'] == true;

  Project withId(String newId) => Project(
        id: newId,
        title: title,
        artist: artist,
        canvas: canvas,
        durationUs: durationUs,
        seed: seed,
        assets: assets,
        audio: audio,
        layers: layers,
        createdAt: createdAt,
        updatedAt: updatedAt,
        extra: extra,
      );

  Project withExtra(String key, Object? value) {
    final next = Map<String, Object?>.of(extra);
    if (value == null) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    return Project(
      id: id,
      title: title,
      artist: artist,
      canvas: canvas,
      durationUs: durationUs,
      seed: seed,
      assets: assets,
      audio: audio,
      layers: layers,
      createdAt: createdAt,
      updatedAt: updatedAt,
      extra: Map<String, Object?>.unmodifiable(next),
    );
  }

  int get alignedDurationUs => canvas.fps.alignedDurationUs(durationUs);

  Asset? assetById(String id) {
    for (final a in assets) {
      if (a.id == id) return a;
    }
    return null;
  }

  List<Layer> get layersByZ {
    final sorted = List<Layer>.of(layers);
    sorted.sort((a, b) => a.z.compareTo(b.z));
    return sorted;
  }

  Project copyWith({
    String? title,
    String? artist,
    CanvasSpec? canvas,
    int? durationUs,
    int? seed,
    List<Asset>? assets,
    AudioTrack? audio,
    bool clearAudio = false,
    List<Layer>? layers,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      Project(
        id: id,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        canvas: canvas ?? this.canvas,
        durationUs: durationUs ?? this.durationUs,
        seed: seed ?? this.seed,
        assets: assets ?? this.assets,
        audio: clearAudio ? null : (audio ?? this.audio),
        layers: layers ?? this.layers,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        extra: extra,
      );

  List<String> validate() {
    final errors = <String>[];
    if (id.isEmpty || !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) {
      errors.add('id: must be 1-64 characters [A-Za-z0-9_-]');
    }
    if (title.length > maxTextLength) errors.add('title: longer than $maxTextLength characters');
    if (artist.length > maxTextLength) errors.add('artist: longer than $maxTextLength characters');
    if (canvas.width < 16 || canvas.width > 4096 || canvas.width.isOdd) {
      errors.add('canvas.width: must be an even number 16..4096');
    }
    if (canvas.height < 16 || canvas.height > 4096 || canvas.height.isOdd) {
      errors.add('canvas.height: must be an even number 16..4096');
    }
    if (!canvas.fps.isValid) errors.add('canvas.fps: invalid frame rate ${canvas.fps}');
    if (durationUs <= 0 || durationUs > maxDurationUs) {
      errors.add('durationUs: must be 1..$maxDurationUs');
    }
    final ids = <String>{};
    for (final a in assets) {
      if (!ids.add(a.id)) errors.add('assets: duplicate id ${a.id}');
      if (!isSafeRelativeAssetPath(a.path)) errors.add('assets.${a.id}.path: unsafe path');
      if (a.sha256 != null && !RegExp(r'^[0-9a-f]{64}$').hasMatch(a.sha256!)) {
        errors.add('assets.${a.id}.sha256: must be 64 lowercase hex characters');
      }
      if (a.bytes != null && a.bytes! < 0) errors.add('assets.${a.id}.bytes: negative');
    }
    final audio = this.audio;
    if (audio != null) {
      final a = assetById(audio.assetId);
      if (a == null || a.type != AssetType.audio) {
        errors.add('audio.assetId: must reference an audio asset');
      }
      if (audio.sourceStartUs < 0) errors.add('audio.sourceStartUs: negative');
      if (audio.gain.isNaN || audio.gain < 0 || audio.gain > 4) errors.add('audio.gain: must be 0..4');
    }
    final layerIds = <String>{};
    for (final l in layers) {
      if (!layerIds.add(l.id)) errors.add('layers: duplicate id ${l.id}');
      if (l.startUs < 0 || l.endUs <= l.startUs) errors.add('layers.${l.id}: requires 0 <= startUs < endUs');
      switch (l) {
        case final ImageLayer img:
          final a = assetById(img.assetId);
          if (a == null || a.type != AssetType.image) {
            errors.add('layers.${img.id}.assetId: must reference an image asset');
          }
          errors.addAll(img.transform.validate('layers.${img.id}.transform', img.durationUs));
          if (img.blur.isNaN || img.blur < 0 || img.blur > 1) errors.add('layers.${img.id}.blur: must be 0..1');
        case final TextLayer t:
          if (t.text.length > maxTextLength) errors.add('layers.${t.id}.text: too long');
          errors.addAll(t.transform.validate('layers.${t.id}.transform', t.durationUs));
          errors.addAll(t.style.validate('layers.${t.id}.style'));
        case final ShapeLayer sh:
          if (sh.width.isNaN || sh.width <= 0 || sh.width > 3 || sh.height.isNaN || sh.height <= 0 || sh.height > 3) {
            errors.add('layers.${sh.id}: width and height must be 0..3');
          }
          if (sh.radius.isNaN || sh.radius < 0 || sh.radius > 0.5) errors.add('layers.${sh.id}.radius: must be 0..0.5');
          errors.addAll(sh.transform.validate('layers.${sh.id}.transform', sh.durationUs));
        case final VisualizerLayer v:
          if (v.bands < VisualizerLayer.minBands || v.bands > VisualizerLayer.maxBands) {
            errors.add('layers.${v.id}.bands: must be ${VisualizerLayer.minBands}..${VisualizerLayer.maxBands}');
          }
          if (v.width.isNaN || v.width <= 0 || v.width > 3 || v.height.isNaN || v.height <= 0 || v.height > 3) {
            errors.add('layers.${v.id}: width and height must be 0..3');
          }
          if (v.sensitivity.isNaN || v.sensitivity < 0.1 || v.sensitivity > 5) errors.add('layers.${v.id}.sensitivity: 0.1..5');
          if (v.attackMs.isNaN || v.attackMs < 0 || v.attackMs > 2000 || v.releaseMs.isNaN || v.releaseMs < 0 || v.releaseMs > 5000) {
            errors.add('layers.${v.id}: attack 0..2000 ms, release 0..5000 ms');
          }
          if (v.thickness.isNaN || v.thickness < 0.05 || v.thickness > 1) errors.add('layers.${v.id}.thickness: 0.05..1');
          errors.addAll(v.transform.validate('layers.${v.id}.transform', v.durationUs));
        case final LyricsLayer ly:
          errors.addAll(validateLyrics('layers.${ly.id}.lines', ly.lines));
          errors.addAll(ly.style.validate('layers.${ly.id}.style'));
          errors.addAll(ly.transform.validate('layers.${ly.id}.transform', ly.durationUs));
        case final EffectLayer fx:
          if (fx.intensity.isNaN || fx.intensity < 0 || fx.intensity > 1) errors.add('layers.${fx.id}.intensity: must be 0..1');
          if (fx.speed.isNaN || fx.speed < 0 || fx.speed > 5) errors.add('layers.${fx.id}.speed: must be 0..5');
          if (fx.seed < 0 || fx.seed > 0x7fffffff) errors.add('layers.${fx.id}.seed: must be 0..2147483647');
          errors.addAll(fx.transform.validate('layers.${fx.id}.transform', fx.durationUs));
        case final RhythmLayer r:
          if (r.lanes < 2 || r.lanes > 6) errors.add('layers.${r.id}.lanes: must be 2..6');
          if (r.lookaheadMs.isNaN || r.lookaheadMs < 300 || r.lookaheadMs > 5000) errors.add('layers.${r.id}.lookaheadMs: 300..5000');
          if (r.sensitivity.isNaN || r.sensitivity < 0 || r.sensitivity > 1) errors.add('layers.${r.id}.sensitivity: 0..1');
          if (r.width.isNaN || r.width <= 0 || r.width > 2 || r.height.isNaN || r.height <= 0 || r.height > 2) {
            errors.add('layers.${r.id}: width and height must be 0..2');
          }
          errors.addAll(r.transform.validate('layers.${r.id}.transform', r.durationUs));
          errors.addAll(validateRhythmTaps('layers.${r.id}.taps', r.taps, rhythmLaneCount(r.game, r.lanes)));
        case UnknownLayer():
          break;
      }
    }
    return errors;
  }
}

bool isSafeRelativeAssetPath(String path) {
  if (path.isEmpty || path.length > 260) return false;
  if (path.contains('\\') || path.contains(':') || path.startsWith('/')) return false;
  if (!path.startsWith('assets/')) return false;
  for (final part in path.split('/')) {
    if (part.isEmpty || part == '.' || part == '..') return false;
  }
  return !path.codeUnits.any((c) => c < 32);
}
