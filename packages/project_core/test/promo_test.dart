import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

const int s = microsPerSecond;

List<int> readQrData(QrCode q) {
  final size = q.size;
  final function = List<bool>.filled(size * size, false);
  void mark(int x, int y) {
    if (x >= 0 && y >= 0 && x < size && y < size) function[y * size + x] = true;
  }

  for (var i = 0; i < size; i++) {
    mark(6, i);
    mark(i, 6);
  }
  for (final c in <List<int>>[<int>[3, 3], <int>[size - 4, 3], <int>[3, size - 4]]) {
    for (var dy = -4; dy <= 4; dy++) {
      for (var dx = -4; dx <= 4; dx++) {
        mark(c[0] + dx, c[1] + dy);
      }
    }
  }
  final align = <List<int>>[
    <int>[], <int>[6, 18], <int>[6, 22], <int>[6, 26], <int>[6, 30], <int>[6, 34], <int>[6, 22, 38], <int>[6, 24, 42], <int>[6, 26, 46], <int>[6, 28, 50],
  ][q.version - 1];
  for (var i = 0; i < align.length; i++) {
    for (var j = 0; j < align.length; j++) {
      if ((i == 0 && j == 0) || (i == 0 && j == align.length - 1) || (i == align.length - 1 && j == 0)) continue;
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          mark(align[i] + dx, align[j] + dy);
        }
      }
    }
  }
  for (var i = 0; i < 9; i++) {
    mark(8, i);
    mark(i, 8);
  }
  for (var i = 0; i < 8; i++) {
    mark(size - 1 - i, 8);
    mark(8, size - 1 - i);
  }
  if (q.version >= 7) {
    for (var i = 0; i < 18; i++) {
      mark(size - 11 + i % 3, i ~/ 3);
      mark(i ~/ 3, size - 11 + i % 3);
    }
  }
  bool maskBit(int x, int y) => switch (q.mask) {
        0 => (x + y) % 2 == 0,
        1 => y % 2 == 0,
        2 => x % 3 == 0,
        3 => (x + y) % 3 == 0,
        4 => (x ~/ 3 + y ~/ 2) % 2 == 0,
        5 => x * y % 2 + x * y % 3 == 0,
        6 => (x * y % 2 + x * y % 3) % 2 == 0,
        _ => ((x + y) % 2 + x * y % 3) % 2 == 0,
      };
  final bits = <int>[];
  for (var right = size - 1; right >= 1; right -= 2) {
    if (right == 6) right = 5;
    for (var vert = 0; vert < size; vert++) {
      for (var j = 0; j < 2; j++) {
        final x = right - j;
        final upward = ((right + 1) & 2) == 0;
        final y = upward ? size - 1 - vert : vert;
        if (function[y * size + x]) continue;
        bits.add((q.isDark(x, y) != maskBit(x, y)) ? 1 : 0);
      }
    }
  }
  final bytes = <int>[];
  for (var i = 0; i + 8 <= bits.length; i += 8) {
    var v = 0;
    for (var k = 0; k < 8; k++) {
      v = (v << 1) | bits[i + k];
    }
    bytes.add(v);
  }
  return bytes;
}

int readFormat(QrCode q) {
  var v = 0;
  final pos = <List<int>>[
    for (var i = 0; i <= 5; i++) <int>[8, i],
    <int>[8, 7],
    <int>[8, 8],
    <int>[7, 8],
    for (var i = 9; i < 15; i++) <int>[14 - i, 8],
  ];
  for (var i = 0; i < 15; i++) {
    if (q.isDark(pos[i][0], pos[i][1])) v |= 1 << i;
  }
  return v ^ 0x5412;
}

void main() {
  group('qr', () {
    test('reed-solomon matches the published HELLO WORLD 1-M example', () {
      final data = Uint8List.fromList(<int>[32, 91, 11, 120, 209, 114, 220, 77, 67, 64, 236, 17, 236, 17, 236, 17]);
      expect(rsRemainder(data, rsGenerator(10)), <int>[196, 35, 39, 119, 235, 215, 231, 226, 93, 23]);
    });

    test('structure, format bits and data round trip for several lengths', () {
      for (final text in <String>['https://inkbeat.app', 'Ніч у місті — слухай тут: https://example.com/track/12345?ref=qr', 'x' * 150]) {
        for (final mask in <int?>[null, 0, 3, 6]) {
          final q = QrCode.encode(text, forceMask: mask);
          expect(q.size, q.version * 4 + 17);
          if (mask != null) expect(q.mask, mask);
          for (final c in <List<int>>[<int>[0, 0], <int>[q.size - 7, 0], <int>[0, q.size - 7]]) {
            expect(q.isDark(c[0], c[1]), isTrue);
            expect(q.isDark(c[0] + 1, c[1] + 1), isFalse);
            expect(q.isDark(c[0] + 3, c[1] + 3), isTrue);
          }
          for (var i = 8; i < q.size - 8; i++) {
            expect(q.isDark(i, 6), i % 2 == 0);
          }
          expect(q.isDark(8, q.size - 8), isTrue);
          final format = readFormat(q);
          expect(format >> 10, q.mask);
          final payload = utf8.encode(text);
          final raw = readQrData(q);
          final blocks = <int>[1, 1, 1, 2, 2, 4, 4, 4, 5, 5][q.version - 1];
          if (blocks == 1) {
            expect(raw[0] >> 4, 4);
            final len = q.version < 10 ? ((raw[0] & 0xF) << 4) | (raw[1] >> 4) : 0;
            expect(len, payload.length);
            final decoded = <int>[];
            for (var k = 0; k < payload.length; k++) {
              decoded.add(((raw[1 + k] & 0xF) << 4) | (raw[2 + k] >> 4));
            }
            expect(decoded, payload);
          }
        }
      }
    });

    test('too long text is rejected', () {
      expect(() => QrCode.encode('x' * 400), throwsA(isA<QrException>()));
    });
  });

  group('marketing', () {
    final info = ReleaseInfoInput(title: 'Ніч у місті', artist: 'Ink Beat', link: 'https://example.com', releaseDate: DateTime(2026, 12, 19), genre: 'інді поп');

    test('descriptions are filled in both languages without placeholders', () {
      final drafts = generateDescriptions(info);
      expect(drafts.length, descriptionTemplates.length * 2);
      for (final d in drafts) {
        expect(d.text, isNot(contains('{')));
        expect(d.text, contains('Ніч у місті'));
      }
      final teaserUk = drafts.firstWhere((d) => d.id == 'teaser' && d.language == 'uk');
      expect(teaserUk.text, contains('19 грудня'));
      final releaseEn = drafts.firstWhere((d) => d.id == 'release' && d.language == 'en');
      expect(releaseEn.text, contains('https://example.com'));
      expect(buildHashtags(info, 'uk'), containsAll(<String>['#InkBeat', '#НічУМісті', '#ІндіПоп']));
    });

    test('post plan puts teasers before and posts after the release', () {
      final plan = buildPostPlan(info, release: DateTime(2026, 12, 19), videos: 6, teasersBefore: 2, everyDays: 2);
      expect(plan.length, 6);
      expect(plan.first.kind, PostKind.teaser);
      expect(plan.first.at, DateTime(2026, 12, 15, 18));
      expect(plan[2].kind, PostKind.release);
      expect(plan[2].at, DateTime(2026, 12, 19, 18));
      expect(plan.last.at, DateTime(2026, 12, 25, 18));
      expect(plan.map((p) => p.videoIndex), <int>[0, 1, 2, 3, 4, 5]);
      final csv = postPlanToCsv(plan);
      expect(csv.startsWith('\uFEFFdate,time,kind'), isTrue);
      expect(csv.split('\r\n').where((l) => l.startsWith('2026-')).length, greaterThanOrEqualTo(6));
      final ics = postPlanToIcs(plan, uidSeed: 'p1', now: DateTime.utc(2026, 12, 7));
      expect(ics, startsWith('BEGIN:VCALENDAR\r\n'));
      expect('BEGIN:VEVENT'.allMatches(ics).length, 6);
      expect(ics, contains('DTSTART:20261219T180000'));
      for (final line in ics.split('\r\n')) {
        expect(utf8.encode(line).length, lessThanOrEqualTo(75));
      }
      expect(ics.contains('\n') && !ics.contains(RegExp(r'[^\r]\n')), isTrue);
    });
  });

  group('campaign', () {
    test('plan picks distinct starts and rotates templates', () {
      final items = planCampaign(
        songDurationUs: 200 * s,
        count: 8,
        lengthsUs: <int>[15 * s, 30 * s],
        templateIds: <String>['minimal', 'cinematic', 'nope'],
        seed: 7,
      );
      expect(items.length, 8);
      expect(items.map((i) => i.templateId).toSet(), <String>{'minimal', 'cinematic'});
      for (final len in <int>[15 * s, 30 * s]) {
        final starts = items.where((i) => i.durationUs == len).map((i) => i.startUs).toList();
        for (var a = 0; a < starts.length; a++) {
          for (var b = a + 1; b < starts.length; b++) {
            expect((starts[a] - starts[b]).abs(), greaterThanOrEqualTo(len ~/ 3));
          }
        }
        expect(starts.every((v) => v >= 0 && v + len <= 200 * s), isTrue);
      }
      expect(planCampaign(songDurationUs: 10 * s, count: 1, lengthsUs: <int>[15 * s], templateIds: const <String>[], seed: 1).length, minCampaignSize);
    });

    test('plan json round trips and failed items can be retried', () {
      final plan = CampaignPlan(
        seed: 3,
        outputDir: 'D:/out',
        presetName: 'vertical1080',
        items: planCampaign(songDurationUs: 120 * s, count: 3, lengthsUs: <int>[15 * s], templateIds: <String>['poster'], seed: 3),
      );
      final failed = plan.withItem(plan.items[1].copyWith(status: CampaignStatus.failed, error: 'disk'));
      final back = CampaignPlan.fromJson(jsonDecode(jsonEncode(failed.toJson())))!;
      expect(back.failed, 1);
      expect(back.items[1].error, 'disk');
      final retry = back.retryFailed();
      expect(retry.failed, 0);
      expect(retry.items[1].status, CampaignStatus.pending);
      expect(CampaignPlan.fromJson(<String, Object?>{'seed': 1}), isNull);
    });

    test('variants and brand kit produce valid projects', () {
      final base = Project(
        id: 'p',
        title: 'T',
        artist: 'A',
        durationUs: 15 * s,
        assets: const <Asset>[Asset(id: 'a', path: 'assets/a.wav', type: AssetType.audio), Asset(id: 'c', path: 'assets/c.png', type: AssetType.image)],
        audio: const AudioTrack(assetId: 'a', sourceStartUs: 0),
        layers: <Layer>[
          ImageLayer(id: 'cover', startUs: 0, endUs: 15 * s, z: 0, assetId: 'c'),
          TextLayer(id: 'title', startUs: 0, endUs: 15 * s, z: 1, text: 'T'),
        ],
      );
      final v = campaignVariant(base, const CampaignItem(index: 0, startUs: 40 * s, durationUs: 30 * s, templateId: 'spectrum'));
      expect(v.durationUs, 30 * s);
      expect(v.audio!.sourceStartUs, 40 * s);
      expect(v.validate(), isEmpty);
      const kit = BrandKit(textColor: 0xFFFFFFFF, accentColor: 0xFF00FF88, backgroundColor: 0xFF000000, font: 'Oswald', handle: '@inkbeat');
      final branded = applyBrandKit(v, kit);
      expect(branded.validate(), isEmpty);
      expect((findLayer(branded, 'title')! as TextLayer).style.font, 'Oswald');
      expect(branded.layers.whereType<VisualizerLayer>().every((l) => l.color == 0xFF00FF88), isTrue);
      expect((findLayer(branded, 'handle')! as TextLayer).text, '@inkbeat');
      expect(BrandKit.fromJson(jsonDecode(jsonEncode(kit.toJson()))).accentColor, 0xFF00FF88);
    });
  });

  group('rhythm', () {
    test('onsets are found at clicks with spacing', () {
      const rate = 22050;
      final x = Float32List(rate * 6);
      for (var t = 0.5; t < 6; t += 0.5) {
        final start = (t * rate).round();
        for (var i = 0; i < 300 && start + i < x.length; i++) {
          x[start + i] = 0.9 * math.sin(2 * math.pi * 1200 * i / rate) * math.exp(-i / 60);
        }
      }
      final onsets = detectOnsets(computeFeatures(x, rate));
      expect(onsets.length, inInclusiveRange(9, 12));
      for (final o in onsets) {
        final nearest = (o.timeUs / 500000).round() * 500000;
        expect((o.timeUs - nearest).abs(), lessThan(40000));
        expect(o.centroid, inInclusiveRange(0, 1));
      }
    });

    test('rhythm layers round trip and validate', () {
      const p = Project(
        id: 'r',
        title: 't',
        durationUs: 5 * s,
        layers: <Layer>[RhythmLayer(id: 'game', startUs: 0, endUs: 5 * s, z: 0, game: RhythmGame.runner, lanes: 3)],
      );
      expect(p.validate(), isEmpty);
      expect(decodeProject(encodeProject(p)).layers, p.layers);
      final bad = p.copyWith(layers: <Layer>[const RhythmLayer(id: 'g', startUs: 0, endUs: 5, z: 0, lanes: 9)]);
      expect(bad.validate().join(' '), contains('lanes'));
    });
  });
}
