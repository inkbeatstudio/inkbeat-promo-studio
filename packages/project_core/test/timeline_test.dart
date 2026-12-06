import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

const int s = microsPerSecond;

Project base() => const Project(
      id: 'p1',
      title: 'T',
      durationUs: 10 * s,
      assets: <Asset>[Asset(id: 'c1', path: 'assets/c.png', type: AssetType.image)],
      layers: <Layer>[
        ImageLayer(id: 'bg', startUs: 0, endUs: 10 * s, z: 0, assetId: 'c1'),
        TextLayer(id: 'title', startUs: 2 * s, endUs: 6 * s, z: 10, text: 'Hello'),
      ],
    );

void main() {
  group('easing and keyframes', () {
    test('easing curves hit their ends and stay monotonic', () {
      for (final e in Easing.values) {
        expect(applyEasing(e, 0), 0);
        expect(applyEasing(e, 1), 1);
        var last = -1.0;
        for (var i = 0; i <= 20; i++) {
          final v = applyEasing(e, i / 20);
          expect(v, greaterThanOrEqualTo(last));
          last = v;
        }
      }
      expect(applyEasing(Easing.hold, 0.99), 0);
      expect(applyEasing(Easing.easeInOut, 0.5), closeTo(0.5, 1e-9));
    });

    test('animated value interpolates between keys and holds outside', () {
      const v = AnimatedValue(0, <Keyframe>[
        Keyframe(0, 0, easing: Easing.linear),
        Keyframe(1000, 10, easing: Easing.hold),
        Keyframe(2000, 20),
      ]);
      expect(v.at(-5), 0);
      expect(v.at(500), 5);
      expect(v.at(1500), 10);
      expect(v.at(2000), 20);
      expect(v.at(99999), 20);
      expect(const AnimatedValue(3).at(123), 3);
    });

    test('keys replace at the same time and removing the last key freezes the value', () {
      var v = const AnimatedValue(1).withKey(const Keyframe(0, 1)).withKey(const Keyframe(100, 2));
      v = v.withKey(const Keyframe(100, 5));
      expect(v.keys.length, 2);
      expect(v.at(100), 5);
      v = v.withoutKeyAt(0).withoutKeyAt(100);
      expect(v.isAnimated, isFalse);
      expect(v.value, 5);
    });

    test('shifting keeps the visible motion when trimming', () {
      const v = AnimatedValue(0, <Keyframe>[Keyframe(0, 0, easing: Easing.linear), Keyframe(1000, 100, easing: Easing.linear)]);
      final trimmed = v.shifted(-250, durationUs: 500);
      expect(trimmed.at(0), closeTo(25, 1e-9));
      expect(trimmed.at(500), closeTo(75, 1e-9));
      expect(trimmed.keys.first.timeUs, 0);
      expect(trimmed.keys.last.timeUs, 500);
    });

    test('animated values round trip through json', () {
      const v = AnimatedValue(0.5, <Keyframe>[Keyframe(0, 0.2, easing: Easing.easeOut), Keyframe(900000, 0.8)]);
      final back = AnimatedValue.fromJson(jsonDecode(jsonEncode(v.toJson())), (m) => fail(m))!;
      expect(back, v);
      expect(AnimatedValue.fromJson(0.3, (m) => fail(m)), const AnimatedValue(0.3));
      final errors = <String>[];
      AnimatedValue.fromJson(<String, Object?>{'value': 1, 'keys': <Object?>[<Object?>[0, 1, 'bounce']]}, errors.add);
      expect(errors.single, contains('bounce'));
    });
  });

  group('timeline operations', () {
    test('move keeps duration and stays inside the project', () {
      final p = moveLayer(base(), 'title', 9 * s);
      final l = findLayer(p, 'title')!;
      expect(l.startUs, 6 * s);
      expect(l.endUs, 10 * s);
      expect(findLayer(moveLayer(base(), 'title', -5), 'title')!.startUs, 0);
    });

    test('trim respects one frame minimum and project bounds', () {
      var p = trimLayerStart(base(), 'title', 7 * s);
      final l = findLayer(p, 'title')!;
      expect(l.endUs - l.startUs, minLayerDurationUs(p));
      p = trimLayerEnd(base(), 'title', 50 * s);
      expect(findLayer(p, 'title')!.endUs, 10 * s);
      expect(p.validate(), isEmpty);
    });

    test('split creates two valid layers with continuous animation', () {
      var p = setLayerProperty(base(), 'title', TransformProperty.opacity, 2 * s, 0);
      p = toggleKeyframe(p, 'title', TransformProperty.opacity, 2 * s);
      p = setLayerProperty(p, 'title', TransformProperty.opacity, 6 * s, 1, easing: Easing.linear);
      final before = (findLayer(p, 'title')! as TextLayer).transform.opacity.at(2 * s);
      p = splitLayer(p, 'title', 4 * s);
      expect(p.validate(), isEmpty);
      final a = findLayer(p, 'title')! as TextLayer;
      final b = p.layers.whereType<TextLayer>().firstWhere((l) => l.id != 'title');
      expect(a.endUs, 4 * s);
      expect(b.startUs, 4 * s);
      expect(b.id, 'title-2');
      expect(a.transform.opacity.at(a.durationUs), closeTo(b.transform.opacity.at(0), 1e-9));
      expect(a.transform.opacity.at(2 * s), closeTo(before, 1e-9));
      expect(() => splitLayer(p, 'title', 2 * s), throwsA(isA<TimelineException>()));
    });

    test('keyframes are added only after the first key exists', () {
      var p = setLayerProperty(base(), 'title', TransformProperty.scale, 3 * s, 1.5);
      var t = findLayer(p, 'title')! as TextLayer;
      expect(t.transform.scale.isAnimated, isFalse);
      expect(t.transform.scale.value, 1.5);
      p = toggleKeyframe(p, 'title', TransformProperty.scale, 2 * s);
      p = setLayerProperty(p, 'title', TransformProperty.scale, 5 * s, 3);
      t = findLayer(p, 'title')! as TextLayer;
      expect(t.transform.scale.keys.map((k) => k.timeUs), <int>[0, 3 * s]);
      expect(hasKeyAt(p, 'title', TransformProperty.scale, 5 * s), isTrue);
      p = clearAnimation(p, 'title', TransformProperty.scale, 5 * s);
      expect((findLayer(p, 'title')! as TextLayer).transform.scale, const AnimatedValue(3));
    });

    test('stack order, duplicate and remove', () {
      var p = moveLayerInStack(base(), 'bg', 1);
      expect(p.layersByZ.map((l) => l.id), <String>['title', 'bg']);
      p = duplicateLayer(p, 'title');
      expect(p.layersByZ.last.id, 'title-2');
      p = removeLayer(p, 'title-2');
      expect(p.layers.length, 2);
      expect(uniqueLayerId(p, 'тайтл!'), 'layer');
    });

    test('snapping picks the nearest target within tolerance', () {
      final targets = snapTargets(base(), exclude: 'title', playheadUs: 3 * s);
      expect(targets, containsAll(<int>[0, 3 * s, 10 * s]));
      expect(snapTime(3 * s + 40000, targets, 50000), 3 * s);
      expect(snapTime(3 * s + 60000, targets, 50000), 3 * s + 60000);
    });

    test('stretching keeps full-length layers full and moves end keys', () {
      var p = toggleKeyframe(base(), 'bg', TransformProperty.scale, 0);
      p = setLayerProperty(p, 'bg', TransformProperty.scale, 10 * s, 1.2);
      final longer = stretchToDuration(p, 20 * s);
      final bg = findLayer(longer, 'bg')! as ImageLayer;
      expect(bg.endUs, 20 * s);
      expect(bg.transform.scale.keys.last.timeUs, 20 * s);
      expect(findLayer(longer, 'title')!.endUs, 6 * s);
      final shorter = stretchToDuration(p, 3 * s);
      expect(shorter.validate(), isEmpty);
      expect(findLayer(shorter, 'bg')!.endUs, 3 * s);
      expect(findLayer(shorter, 'title')!.endUs, 3 * s);
    });

    test('easing of the key under the playhead can be changed', () {
      var p = toggleKeyframe(base(), 'title', TransformProperty.opacity, 2 * s);
      p = setKeyEasing(p, 'title', 2 * s, Easing.hold);
      expect(keyEasingAt(p, 'title', 2 * s), Easing.hold);
      expect(keyEasingAt(p, 'title', 3 * s), isNull);
    });

    test('shapes round trip and validate', () {
      final p = addLayer(
        base(),
        const ShapeLayer(id: 'sh', startUs: 0, endUs: 10 * s, z: 5, kind: ShapeKind.ellipse, width: 0.5, height: 0.2, color: 0x80FF0000, color2: 0xFF0000FF),
      );
      expect(p.validate(), isEmpty);
      expect(decodeProject(encodeProject(p)).layers, p.layers);
      final bad = replaceLayer(p, (findLayer(p, 'sh')! as ShapeLayer).copyWith(width: 0, radius: 0.9));
      expect(bad.validate().join(' '), allOf(contains('width and height'), contains('radius')));
    });

    test('changing project duration keeps every layer valid', () {
      final p = setProjectDuration(base(), 3 * s);
      expect(p.validate(), isEmpty);
      expect(findLayer(p, 'title')!.endUs, 3 * s);
      expect(findLayer(p, 'bg')!.endUs, 3 * s);
    });
  });

  group('history', () {
    test('undo, redo and grouping', () {
      final h = History<int>(0);
      h.push(1);
      h.push(2, group: 'drag');
      h.push(3, group: 'drag');
      h.push(4, group: 'drag');
      expect(h.undoDepth, 2);
      expect(h.undo(), 1);
      expect(h.undo(), 0);
      expect(h.undo(), isNull);
      expect(h.redo(), 1);
      h.push(7);
      expect(h.canRedo, isFalse);
      expect(h.current, 7);
    });

    test('limit drops the oldest states', () {
      final h = History<int>(0, limit: 3);
      for (var i = 1; i <= 10; i++) {
        h.push(i);
      }
      expect(h.undoDepth, 3);
      h
        ..undo()
        ..undo()
        ..undo();
      expect(h.current, 7);
    });
  });

  group('schema v2', () {
    test('v1 text position migrates into the transform', () {
      final p = decodeProject(jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'id': 'old',
        'title': 'Old',
        'canvas': <String, Object?>{'width': 1080, 'height': 1920, 'fpsNumerator': 30, 'fpsDenominator': 1},
        'durationUs': 15 * s,
        'layers': <Object?>[
          <String, Object?>{'id': 'title', 'type': 'text', 'text': 'Old', 'startUs': 0, 'endUs': 15 * s, 'x': 0.3, 'y': 0.6},
        ],
      }));
      final t = p.layers.single as TextLayer;
      expect(t.x, 0.3);
      expect(t.y, 0.6);
      expect(t.style, TextAppearance.title);
      expect(projectToJson(p)['schemaVersion'], 2);
    });

    test('styles and animation round trip', () {
      var p = replaceLayer(
        base(),
        (findLayer(base(), 'title')! as TextLayer).copyWith(
          style: const TextAppearance(
            font: 'Montserrat',
            weight: 800,
            size: 0.06,
            color: 0xFFFFD166,
            align: TextAlignment.left,
            uppercase: true,
            stroke: TextStroke(color: 0xFF101010, width: 0.1),
            shadow: TextShadow(),
            box: null,
          ),
        ),
      );
      p = toggleKeyframe(p, 'title', TransformProperty.y, 2 * s);
      p = setLayerProperty(p, 'title', TransformProperty.y, 4 * s, 0.4);
      final back = decodeProject(encodeProject(p));
      expect(back.layers, p.layers);
      expect(encodeProject(back), encodeProject(p));
    });

    test('invalid style and transform values are reported', () {
      final bad = replaceLayer(
        base(),
        (findLayer(base(), 'title')! as TextLayer).copyWith(
          style: const TextAppearance(weight: 750, size: 2),
          transform: const Transform2D(opacity: AnimatedValue(1.5)),
        ),
      );
      final e = bad.validate().join(' ');
      expect(e, contains('style.weight'));
      expect(e, contains('style.size'));
      expect(e, contains('transform.opacity'));
    });

    test('colors parse and format', () {
      expect(parseColor('#FFD166'), 0xFFFFD166);
      expect(parseColor('#80FFD166'), 0x80FFD166);
      expect(parseColor('red'), isNull);
      expect(colorToHex(0xFFFFD166), '#FFD166');
      expect(colorToHex(0x80FFD166), '#80FFD166');
    });
  });
}
