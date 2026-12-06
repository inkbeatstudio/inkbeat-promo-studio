import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

Project project(int durationUs, {bool cover = true, String artist = 'InkBeat'}) => Project(
      id: 'p',
      title: 'Ніч у місті',
      artist: artist,
      durationUs: durationUs,
      assets: <Asset>[if (cover) const Asset(id: 'c1', path: 'assets/c.png', type: AssetType.image)],
      layers: <Layer>[
        if (cover) ImageLayer(id: 'cover', startUs: 0, endUs: durationUs, z: 0, assetId: 'c1'),
        TextLayer(id: 'title', startUs: 0, endUs: durationUs, z: 10, text: 'Ніч у місті'),
        const UnknownLayer(id: 'future', startUs: 0, endUs: 1000, z: 99, type: 'future', raw: <String, Object?>{}),
      ],
    );

void main() {
  test('there are fourteen templates with unique ids', () {
    expect(projectTemplates.length, 14);
    expect(projectTemplates.map((t) => t.id).toSet().length, 14);
    expect(templateById('cinematic'), isNotNull);
    expect(templateById('nope'), isNull);
  });

  for (final t in projectTemplates) {
    test('template ${t.id} produces valid projects', () {
      for (final d in <int>[microsPerSecond, templatePreviewDurationUs, 15 * microsPerSecond, 60 * microsPerSecond]) {
        for (final cover in <bool>[true, false]) {
          for (final artist in <String>['', 'InkBeat']) {
            final p = applyTemplate(project(d, cover: cover, artist: artist), t, label: 'Новий трек');
            expect(p.validate(), isEmpty, reason: '${t.id} d=$d cover=$cover artist=$artist');
            expect(p.extra[templateExtraKey], t.id);
            final title = p.layers.whereType<TextLayer>().firstWhere((l) => l.id == 'title');
            expect(title.text, 'Ніч у місті');
            expect(p.layers.any((l) => l is ImageLayer && l.assetId == 'c1'), cover);
            expect(p.layers.whereType<UnknownLayer>().single.id, 'future');
            expect(p.layers.any((l) => l.id == artistLayerId), artist.isNotEmpty);
            for (final l in p.layers) {
              expect(l.startUs, 0);
              if (l is! UnknownLayer) expect(l.endUs, d);
            }
            final back = decodeProject(encodeProject(p));
            expect(back.layers.where((l) => l is! UnknownLayer).toList(), p.layers.where((l) => l is! UnknownLayer).toList());
          }
        }
      }
    });
  }

  test('templates animate something so the video is not static', () {
    for (final t in projectTemplates) {
      final p = applyTemplate(project(15 * microsPerSecond), t);
      final animated = p.layers.any((l) => transformOf(l)?.isAnimated ?? false);
      expect(animated, isTrue, reason: t.id);
    }
  });

  test('applying a template twice keeps the same cover and title', () {
    final once = applyTemplate(project(10 * microsPerSecond), templateById('poster')!);
    final twice = applyTemplate(once, templateById('teaser')!);
    expect(twice.layers.whereType<ImageLayer>().single.assetId, 'c1');
    expect(jsonEncode(projectToJson(twice)), contains('Ніч у місті'));
  });
}
