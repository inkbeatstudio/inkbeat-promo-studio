import 'dart:convert';

import 'animation.dart';
import 'lyrics.dart';
import 'model.dart';
import 'rhythm.dart';
import 'text_style.dart';
import 'time.dart';

class ProjectFormatException implements Exception {
  ProjectFormatException(this.errors);

  final List<String> errors;

  @override
  String toString() => 'ProjectFormatException: ${errors.join('; ')}';
}

class ProjectTooNewException implements Exception {
  ProjectTooNewException(this.schemaVersion);

  final int schemaVersion;

  @override
  String toString() =>
      'ProjectTooNewException: schema $schemaVersion is newer than supported $currentSchemaVersion';
}

typedef Migration = Map<String, Object?> Function(Map<String, Object?> json);

final Map<int, Migration> migrations = <int, Migration>{1: _migrateV1ToV2};

Map<String, Object?> _migrateV1ToV2(Map<String, Object?> json) {
  final out = Map<String, Object?>.of(json);
  final layers = json['layers'];
  if (layers is List<Object?>) {
    out['layers'] = <Object?>[
      for (final l in layers)
        if (l is Map<String, Object?> && l['type'] == 'text' && !l.containsKey('transform'))
          <String, Object?>{
            for (final e in l.entries)
              if (e.key != 'x' && e.key != 'y') e.key: e.value,
            'transform': <String, Object?>{'x': l['x'] ?? 0.5, 'y': l['y'] ?? 0.75},
          }
        else
          l,
    ];
  }
  out['schemaVersion'] = 2;
  return out;
}

const Set<String> _knownTopLevel = <String>{
  'schemaVersion', 'id', 'title', 'artist', 'canvas', 'durationUs', 'seed', 'assets', 'audio',
  'layers', 'lyrics', 'createdAt', 'updatedAt',
};

Project decodeProject(String source) {
  final Object? root;
  try {
    root = jsonDecode(source);
  } on FormatException catch (e) {
    throw ProjectFormatException(<String>['json: ${e.message}']);
  }
  if (root is! Map<String, Object?>) throw ProjectFormatException(<String>['root: must be an object']);
  return projectFromJson(root);
}

Project projectFromJson(Map<String, Object?> input) {
  var json = input;
  final version = json['schemaVersion'];
  if (version is! int) throw ProjectFormatException(<String>['schemaVersion: missing or not an integer']);
  if (version > currentSchemaVersion) throw ProjectTooNewException(version);
  if (version < 1) throw ProjectFormatException(<String>['schemaVersion: unsupported $version']);
  for (var v = version; v < currentSchemaVersion; v++) {
    final m = migrations[v];
    if (m == null) throw ProjectFormatException(<String>['schemaVersion: no migration from $v']);
    json = m(json);
  }
  final r = _Reader(json, '');
  final canvasR = r.object('canvas');
  final canvas = CanvasSpec(
    width: canvasR.integer('width'),
    height: canvasR.integer('height'),
    fps: FrameRate(canvasR.integer('fpsNumerator'), canvasR.integer('fpsDenominator')),
  );
  final assets = <Asset>[];
  for (final a in r.objects('assets')) {
    final typeName = a.string('type');
    final type = AssetType.values.where((t) => t.name == typeName).firstOrNull;
    if (type == null) a.fail('type', 'unknown asset type $typeName');
    assets.add(Asset(
      id: a.string('id'),
      path: a.string('path'),
      type: type ?? AssetType.audio,
      sha256: a.optString('sha256'),
      originalName: a.optString('originalName'),
      bytes: a.optInteger('bytes'),
    ));
  }
  AudioTrack? audio;
  if (json['audio'] != null) {
    final ar = r.object('audio');
    audio = AudioTrack(
      assetId: ar.string('assetId'),
      sourceStartUs: ar.optInteger('sourceStartUs') ?? 0,
      gain: ar.optNumber('gain') ?? 1.0,
    );
  }
  final layers = <Layer>[];
  for (final l in r.objects('layers')) {
    final type = l.string('type');
    final id = l.string('id');
    final startUs = l.integer('startUs');
    final endUs = l.integer('endUs');
    final z = l.optInteger('z') ?? 0;
    switch (type) {
      case 'image':
        final fitName = l.optString('fit') ?? 'cover';
        final fit = ImageFit.values.where((f) => f.name == fitName).firstOrNull;
        if (fit == null) l.fail('fit', 'unknown fit $fitName');
        layers.add(ImageLayer(
          id: id, startUs: startUs, endUs: endUs, z: z,
          assetId: l.string('assetId'), fit: fit ?? ImageFit.cover,
          mask: ImageMask.values.where((m) => m.name == (l.optString('mask') ?? 'none')).firstOrNull ?? ImageMask.none,
          blur: l.optNumber('blur') ?? 0,
          transform: Transform2D.fromJson(l.json['transform'], Transform2D.centered, (m) => l.fail('transform', m)),
        ));
      case 'text':
        layers.add(TextLayer(
          id: id, startUs: startUs, endUs: endUs, z: z,
          text: l.string('text'),
          transform: Transform2D.fromJson(l.json['transform'], Transform2D.title, (m) => l.fail('transform', m)),
          style: TextAppearance.fromJson(l.json['style'], (m) => l.fail('style', m)),
        ));
      case 'shape':
        final kindName = l.optString('kind') ?? 'rectangle';
        final kind = ShapeKind.values.where((k) => k.name == kindName).firstOrNull;
        if (kind == null) l.fail('kind', 'unknown shape $kindName');
        final c1 = parseColor(l.optString('color') ?? '#101216');
        if (c1 == null) l.fail('color', 'expected #RRGGBB or #AARRGGBB');
        final c2raw = l.optString('color2');
        final c2 = c2raw == null ? null : parseColor(c2raw);
        if (c2raw != null && c2 == null) l.fail('color2', 'expected #RRGGBB or #AARRGGBB');
        layers.add(ShapeLayer(
          id: id, startUs: startUs, endUs: endUs, z: z,
          kind: kind ?? ShapeKind.rectangle,
          width: l.optNumber('width') ?? 1,
          height: l.optNumber('height') ?? 1,
          radius: l.optNumber('radius') ?? 0,
          color: c1 ?? 0xFF101216,
          color2: c2,
          transform: Transform2D.fromJson(l.json['transform'], Transform2D.centered, (m) => l.fail('transform', m)),
        ));
      case 'visualizer':
        final styleName = l.optString('style') ?? 'bars';
        final vstyle = VisualizerStyle.values.where((v) => v.name == styleName).firstOrNull;
        if (vstyle == null) {
          layers.add(UnknownLayer(
            id: id, startUs: startUs, endUs: endUs, z: z, type: type, raw: Map<String, Object?>.of(l.json),
          ));
          break;
        }
        final vc1 = parseColor(l.optString('color') ?? '#F2F4F7');
        if (vc1 == null) l.fail('color', 'expected #RRGGBB or #AARRGGBB');
        final vc2raw = l.optString('color2');
        final vc2 = vc2raw == null ? null : parseColor(vc2raw);
        if (vc2raw != null && vc2 == null) l.fail('color2', 'expected #RRGGBB or #AARRGGBB');
        layers.add(VisualizerLayer(
          id: id, startUs: startUs, endUs: endUs, z: z,
          style: vstyle,
          bands: l.optInteger('bands') ?? 32,
          width: l.optNumber('width') ?? 0.8,
          height: l.optNumber('height') ?? 0.18,
          color: vc1 ?? 0xFFF2F4F7,
          color2: vc2,
          sensitivity: l.optNumber('sensitivity') ?? 1,
          attackMs: l.optNumber('attackMs') ?? 30,
          releaseMs: l.optNumber('releaseMs') ?? 220,
          thickness: l.optNumber('thickness') ?? 0.6,
          transform: Transform2D.fromJson(l.json['transform'], Transform2D.centered, (m) => l.fail('transform', m)),
        ));
      case 'lyrics':
        final modeName = l.optString('mode') ?? 'karaoke';
        final hl = parseColor(l.optString('highlight') ?? '#FFD166');
        if (hl == null) l.fail('highlight', 'expected #RRGGBB or #AARRGGBB');
        layers.add(LyricsLayer(
          id: id, startUs: startUs, endUs: endUs, z: z,
          lines: lyricsFromJson(l.json['lines'], (m) => l.fail('lines', m)),
          mode: LyricsMode.values.where((m) => m.name == modeName).firstOrNull ?? LyricsMode.karaoke,
          style: l.json.containsKey('style')
              ? TextAppearance.fromJson(l.json['style'], (m) => l.fail('style', m))
              : const TextAppearance(size: 0.04, box: null, shadow: TextShadow()),
          highlightColor: hl ?? 0xFFFFD166,
          showNext: l.json['showNext'] != false,
          transform: Transform2D.fromJson(l.json['transform'], const Transform2D(y: AnimatedValue(0.7)), (m) => l.fail('transform', m)),
        ));
      case 'effect':
        final kindName = l.optString('kind') ?? 'grain';
        final kind = EffectKind.values.where((k) => k.name == kindName).firstOrNull;
        if (kind == null) {
          layers.add(UnknownLayer(
            id: id, startUs: startUs, endUs: endUs, z: z, type: type, raw: Map<String, Object?>.of(l.json),
          ));
          break;
        }
        final fxc = parseColor(l.optString('color') ?? '#FFFFFF');
        if (fxc == null) l.fail('color', 'expected #RRGGBB or #AARRGGBB');
        layers.add(EffectLayer(
          id: id, startUs: startUs, endUs: endUs, z: z,
          kind: kind,
          intensity: l.optNumber('intensity') ?? 0.5,
          speed: l.optNumber('speed') ?? 1,
          color: fxc ?? 0xFFFFFFFF,
          seed: l.optInteger('seed') ?? 1,
          transform: Transform2D.fromJson(l.json['transform'], Transform2D.centered, (m) => l.fail('transform', m)),
        ));
      case 'rhythm':
        final gameName = l.optString('game') ?? 'tiles';
        final game = RhythmGame.values.where((g) => g.name == gameName).firstOrNull;
        if (game == null) {
          layers.add(UnknownLayer(
            id: id, startUs: startUs, endUs: endUs, z: z, type: type, raw: Map<String, Object?>.of(l.json),
          ));
          break;
        }
        final rc = parseColor(l.optString('color') ?? '#F2F4F7');
        final ra = parseColor(l.optString('accent') ?? '#FFD166');
        if (rc == null) l.fail('color', 'expected #RRGGBB or #AARRGGBB');
        if (ra == null) l.fail('accent', 'expected #RRGGBB or #AARRGGBB');
        layers.add(RhythmLayer(
          id: id, startUs: startUs, endUs: endUs, z: z,
          game: game,
          color: rc ?? 0xFFF2F4F7,
          accentColor: ra ?? 0xFFFFD166,
          lanes: l.optInteger('lanes') ?? 4,
          lookaheadMs: l.optNumber('lookaheadMs') ?? 1400,
          sensitivity: l.optNumber('sensitivity') ?? 0.5,
          width: l.optNumber('width') ?? 0.9,
          height: l.optNumber('height') ?? 0.6,
          transform: Transform2D.fromJson(l.json['transform'], Transform2D.centered, (m) => l.fail('transform', m)),
          taps: _decodeTaps(l.json['taps'], (m) => l.fail('taps', m)),
          showHud: l.json['showHud'] is bool ? l.json['showHud']! as bool : true,
        ));
      default:
        layers.add(UnknownLayer(
          id: id, startUs: startUs, endUs: endUs, z: z, type: type, raw: Map<String, Object?>.of(l.json),
        ));
    }
  }
  final extra = <String, Object?>{
    for (final e in json.entries)
      if (!_knownTopLevel.contains(e.key)) e.key: e.value,
  };
  if (json['lyrics'] != null) extra['lyrics'] = json['lyrics'];
  final project = Project(
    id: r.string('id'),
    title: r.optString('title') ?? '',
    artist: r.optString('artist') ?? '',
    canvas: canvas,
    durationUs: r.integer('durationUs'),
    seed: r.optInteger('seed') ?? 0,
    assets: List<Asset>.unmodifiable(assets),
    audio: audio,
    layers: List<Layer>.unmodifiable(layers),
    createdAt: r.optDate('createdAt'),
    updatedAt: r.optDate('updatedAt'),
    extra: Map<String, Object?>.unmodifiable(extra),
  );
  final errors = <String>[...r.errors, ...project.validate()];
  if (errors.isNotEmpty) throw ProjectFormatException(errors);
  return project;
}

Map<String, Object?> projectToJson(Project p) {
  final extra = Map<String, Object?>.of(p.extra);
  final lyrics = extra.remove('lyrics') ?? <Object?>[];
  return <String, Object?>{
    'schemaVersion': currentSchemaVersion,
    'id': p.id,
    'title': p.title,
    'artist': p.artist,
    'canvas': <String, Object?>{
      'width': p.canvas.width,
      'height': p.canvas.height,
      'fpsNumerator': p.canvas.fps.numerator,
      'fpsDenominator': p.canvas.fps.denominator,
    },
    'durationUs': p.durationUs,
    'seed': p.seed,
    'assets': <Object?>[
      for (final a in p.assets)
        <String, Object?>{
          'id': a.id,
          'path': a.path,
          'type': a.type.name,
          if (a.sha256 != null) 'sha256': a.sha256,
          if (a.originalName != null) 'originalName': a.originalName,
          if (a.bytes != null) 'bytes': a.bytes,
        },
    ],
    'audio': p.audio == null
        ? null
        : <String, Object?>{
            'assetId': p.audio!.assetId,
            'sourceStartUs': p.audio!.sourceStartUs,
            'gain': p.audio!.gain,
          },
    'layers': <Object?>[for (final l in p.layers) _layerToJson(l)],
    'lyrics': lyrics,
    if (p.createdAt != null) 'createdAt': p.createdAt!.toUtc().toIso8601String(),
    if (p.updatedAt != null) 'updatedAt': p.updatedAt!.toUtc().toIso8601String(),
    ...extra,
  };
}

Map<String, Object?> _layerToJson(Layer l) {
  final common = <String, Object?>{'id': l.id, 'startUs': l.startUs, 'endUs': l.endUs, 'z': l.z};
  return switch (l) {
    final ImageLayer i => <String, Object?>{
        'type': 'image',
        ...common,
        'assetId': i.assetId,
        'fit': i.fit.name,
        if (i.mask != ImageMask.none) 'mask': i.mask.name,
        if (i.blur > 0) 'blur': i.blur,
        'transform': i.transform.toJson(),
      },
    final TextLayer t => <String, Object?>{
        'type': 'text',
        ...common,
        'text': t.text,
        'transform': t.transform.toJson(),
        'style': t.style.toJson(),
      },
    final ShapeLayer sh => <String, Object?>{
        'type': 'shape',
        ...common,
        'kind': sh.kind.name,
        'width': sh.width,
        'height': sh.height,
        'radius': sh.radius,
        'color': colorToHex(sh.color),
        if (sh.color2 != null) 'color2': colorToHex(sh.color2!),
        'transform': sh.transform.toJson(),
      },
    final VisualizerLayer v => <String, Object?>{
        'type': 'visualizer',
        ...common,
        'style': v.style.name,
        'bands': v.bands,
        'width': v.width,
        'height': v.height,
        'color': colorToHex(v.color),
        if (v.color2 != null) 'color2': colorToHex(v.color2!),
        'sensitivity': v.sensitivity,
        'attackMs': v.attackMs,
        'releaseMs': v.releaseMs,
        'thickness': v.thickness,
        'transform': v.transform.toJson(),
      },
    final LyricsLayer ly => <String, Object?>{
        'type': 'lyrics',
        ...common,
        'mode': ly.mode.name,
        'highlight': colorToHex(ly.highlightColor),
        'showNext': ly.showNext,
        'style': ly.style.toJson(),
        'transform': ly.transform.toJson(),
        'lines': <Object?>[for (final line in ly.lines) line.toJson()],
      },
    final EffectLayer fx => <String, Object?>{
        'type': 'effect',
        ...common,
        'kind': fx.kind.name,
        'intensity': fx.intensity,
        'speed': fx.speed,
        'color': colorToHex(fx.color),
        'seed': fx.seed,
        'transform': fx.transform.toJson(),
      },
    final RhythmLayer r => <String, Object?>{
        'type': 'rhythm',
        ...common,
        'game': r.game.name,
        'color': colorToHex(r.color),
        'accent': colorToHex(r.accentColor),
        'lanes': r.lanes,
        'lookaheadMs': r.lookaheadMs,
        'sensitivity': r.sensitivity,
        'width': r.width,
        'height': r.height,
        'transform': r.transform.toJson(),
        'showHud': r.showHud,
        if (r.taps.isNotEmpty) 'taps': <List<int>>[for (final t in r.taps) <int>[t.timeUs, t.lane]],
      },
    final UnknownLayer u => <String, Object?>{...u.raw, ...common, 'type': u.type},
  };
}

String encodeProject(Project p) => const JsonEncoder.withIndent('  ').convert(projectToJson(p));

class _Reader {
  _Reader(this.json, this.prefix, [List<String>? errors]) : errors = errors ?? <String>[];

  final Map<String, Object?> json;
  final String prefix;
  final List<String> errors;

  String _k(String key) => prefix.isEmpty ? key : '$prefix.$key';

  void fail(String key, String message) => errors.add('${_k(key)}: $message');

  String string(String key) {
    final v = json[key];
    if (v is String) return v;
    fail(key, 'expected string');
    return '';
  }

  String? optString(String key) {
    final v = json[key];
    if (v == null || v is String) return v as String?;
    fail(key, 'expected string');
    return null;
  }

  int integer(String key) {
    final v = json[key];
    if (v is int) return v;
    if (v is double && v == v.truncateToDouble() && v.abs() < 9e15) return v.toInt();
    fail(key, 'expected integer');
    return 0;
  }

  int? optInteger(String key) => json[key] == null ? null : integer(key);

  double? optNumber(String key) {
    final v = json[key];
    if (v == null) return null;
    if (v is num) return v.toDouble();
    fail(key, 'expected number');
    return null;
  }

  DateTime? optDate(String key) {
    final s = optString(key);
    if (s == null) return null;
    final d = DateTime.tryParse(s);
    if (d == null) fail(key, 'expected ISO-8601 date');
    return d;
  }

  _Reader object(String key) {
    final v = json[key];
    if (v is Map<String, Object?>) return _Reader(v, _k(key), errors);
    fail(key, 'expected object');
    return _Reader(<String, Object?>{}, _k(key), errors);
  }

  List<_Reader> objects(String key) {
    final v = json[key];
    if (v == null) return <_Reader>[];
    if (v is! List<Object?>) {
      fail(key, 'expected array');
      return <_Reader>[];
    }
    final out = <_Reader>[];
    for (var i = 0; i < v.length; i++) {
      final item = v[i];
      if (item is Map<String, Object?>) {
        out.add(_Reader(item, '${_k(key)}[$i]', errors));
      } else {
        errors.add('${_k(key)}[$i]: expected object');
      }
    }
    return out;
  }
}

List<RhythmTap> _decodeTaps(Object? raw, void Function(String message) fail) {
  if (raw == null) return const <RhythmTap>[];
  if (raw is! List<Object?>) {
    fail('expected a list of [timeUs, lane]');
    return const <RhythmTap>[];
  }
  if (raw.length > maxRhythmTaps) {
    fail('at most $maxRhythmTaps taps');
    return const <RhythmTap>[];
  }
  final out = <RhythmTap>[];
  for (final item in raw) {
    if (item is List<Object?> && item.length == 2 && item[0] is int && item[1] is int) {
      out.add(RhythmTap(item[0]! as int, item[1]! as int));
    } else {
      fail('expected [timeUs, lane]');
      return const <RhythmTap>[];
    }
  }
  return List<RhythmTap>.unmodifiable(out);
}
