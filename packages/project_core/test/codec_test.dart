import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

Map<String, Object?> baseJson() => <String, Object?>{
      'schemaVersion': 1,
      'id': 'p1',
      'title': 'Ніч у місті',
      'artist': 'InkBeat',
      'canvas': <String, Object?>{'width': 1080, 'height': 1920, 'fpsNumerator': 30, 'fpsDenominator': 1},
      'durationUs': 15000000,
      'seed': 7,
      'assets': <Object?>[
        <String, Object?>{'id': 'a1', 'path': 'assets/song.wav', 'type': 'audio'},
        <String, Object?>{'id': 'c1', 'path': 'assets/cover.png', 'type': 'image'},
      ],
      'audio': <String, Object?>{'assetId': 'a1', 'sourceStartUs': 30000000, 'gain': 1},
      'layers': <Object?>[
        <String, Object?>{'id': 'bg', 'type': 'image', 'assetId': 'c1', 'startUs': 0, 'endUs': 15000000, 'z': 0, 'fit': 'cover'},
        <String, Object?>{'id': 'title', 'type': 'text', 'text': 'Ніч', 'startUs': 0, 'endUs': 15000000, 'z': 1, 'x': 0.5, 'y': 0.75},
      ],
      'lyrics': <Object?>[],
    };

Project decodeMap(Map<String, Object?> m) => decodeProject(jsonEncode(m));

List<String> errorsOf(Map<String, Object?> m) {
  try {
    decodeMap(m);
    return <String>[];
  } on ProjectFormatException catch (e) {
    return e.errors;
  }
}

void main() {
  test('blueprint example project decodes', () {
    final p = decodeProject(File('../../spec/project.example.json').readAsStringSync());
    expect(p.id, 'demo');
    expect(p.canvas, CanvasSpec.vertical1080);
    expect(p.frameCount, 450);
    expect(p.audio!.assetId, 'audio1');
    expect(p.layers.length, 2);
    expect(p.layers.whereType<ImageLayer>().single.fit, ImageFit.cover);
  });

  test('round trip is lossless', () {
    final p = decodeMap(baseJson());
    final again = decodeProject(encodeProject(p));
    expect(encodeProject(again), encodeProject(p));
    expect(again.audio, p.audio);
    expect(again.layers, p.layers);
    expect(again.assets, p.assets);
  });

  test('dates and optional asset fields round trip', () {
    final m = baseJson();
    m['createdAt'] = '2026-12-06T17:00:00.000Z';
    (m['assets']! as List<Object?>)[0] = <String, Object?>{
      'id': 'a1', 'path': 'assets/song.wav', 'type': 'audio',
      'sha256': 'a' * 64, 'originalName': 'Ніч у місті.wav', 'bytes': 1234,
    };
    final p = decodeMap(m);
    expect(p.createdAt, DateTime.utc(2026, 12, 6, 17));
    expect(p.assets.first.originalName, 'Ніч у місті.wav');
    final again = decodeProject(encodeProject(p));
    expect(again.assets.first, p.assets.first);
    expect(again.createdAt, p.createdAt);
  });

  test('unknown layers and top-level fields are preserved', () {
    final m = baseJson();
    (m['layers']! as List<Object?>).add(<String, Object?>{
      'id': 'viz', 'type': 'visualizer', 'startUs': 0, 'endUs': 1000, 'z': 5, 'style': 'bars',
    });
    m['futureField'] = <String, Object?>{'k': 1};
    final p = decodeMap(m);
    final viz = p.layers.whereType<UnknownLayer>().single;
    expect(viz.type, 'visualizer');
    final out = projectToJson(p);
    expect(out['futureField'], <String, Object?>{'k': 1});
    final layers = (out['layers']! as List<Object?>).cast<Map<String, Object?>>();
    expect(layers.last['style'], 'bars');
  });

  test('schema version handling', () {
    final missing = baseJson()..remove('schemaVersion');
    expect(errorsOf(missing).single, contains('schemaVersion'));
    expect(() => decodeMap(baseJson()..['schemaVersion'] = 99), throwsA(isA<ProjectTooNewException>()));
    expect(errorsOf(baseJson()..['schemaVersion'] = 0).single, contains('unsupported'));
  });

  test('invalid documents report every problem', () {
    expect(errorsOf(<String, Object?>{})..sort(), isNotEmpty);
    expect(() => decodeProject('{broken'), throwsA(isA<ProjectFormatException>()));
    expect(() => decodeProject('[1,2]'), throwsA(isA<ProjectFormatException>()));

    final odd = baseJson()..['canvas'] = <String, Object?>{'width': 1079, 'height': 1920, 'fpsNumerator': 30, 'fpsDenominator': 1};
    expect(errorsOf(odd).join(), contains('canvas.width'));

    final unsafe = baseJson();
    (unsafe['assets']! as List<Object?>)[1] = <String, Object?>{'id': 'c1', 'path': 'assets/../../evil.png', 'type': 'image'};
    expect(errorsOf(unsafe).join(), contains('unsafe path'));

    final wrongRef = baseJson()..['audio'] = <String, Object?>{'assetId': 'c1'};
    expect(errorsOf(wrongRef).join(), contains('audio.assetId'));

    final badLayer = baseJson();
    (badLayer['layers']! as List<Object?>)[1] = <String, Object?>{
      'id': 'title', 'type': 'text', 'text': 'x', 'startUs': 10, 'endUs': 5, 'x': 3, 'y': 0.5,
    };
    final e = errorsOf(badLayer).join(' ');
    expect(e, contains('startUs < endUs'));
    expect(e, contains('transform.x'));

    final dup = baseJson();
    (dup['assets']! as List<Object?>).add(<String, Object?>{'id': 'a1', 'path': 'assets/x.wav', 'type': 'audio'});
    expect(errorsOf(dup).join(), contains('duplicate id a1'));

    final wrongType = baseJson()..['durationUs'] = 'long';
    expect(errorsOf(wrongType).join(), contains('durationUs'));
  });

  test('audio is optional for a fresh project', () {
    final m = baseJson()..remove('audio');
    expect(decodeMap(m).audio, isNull);
  });

  test('safe asset paths', () {
    expect(isSafeRelativeAssetPath('assets/abc.wav'), isTrue);
    expect(isSafeRelativeAssetPath('assets/sub/abc.wav'), isTrue);
    for (final bad in <String>['', '/etc/passwd', 'C:/x.wav', 'assets\\x.wav', 'assets/../x', 'other/x.wav', 'assets//x', 'assets/./x']) {
      expect(isSafeRelativeAssetPath(bad), isFalse, reason: bad);
    }
  });
}
