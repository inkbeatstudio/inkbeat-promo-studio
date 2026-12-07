import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:inkbeat_studio/src/export/exporter.dart';
import 'package:inkbeat_studio/src/media/music_analysis.dart';
import 'package:inkbeat_studio/src/render/scene_renderer.dart';
import 'package:project_core/project_core.dart';

const String fixturesDir = String.fromEnvironment('INKBEAT_FIXTURES');
const String outDir = String.fromEnvironment('INKBEAT_E2E_OUT');

String inFixtures(String name) => '$fixturesDir${Platform.pathSeparator}$name';
String inOut(String name) => '$outDir${Platform.pathSeparator}$name';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late ProjectStore store;
  late Exporter exporter;
  final report = <String, Object?>{};

  setUpAll(() {
    if (fixturesDir.isEmpty || outDir.isEmpty) {
      fail('Run via tools/e2e_export.ps1 (INKBEAT_FIXTURES and INKBEAT_E2E_OUT must be defined)');
    }
    root = Directory(inOut('projects'))..createSync(recursive: true);
    store = ProjectStore(root, random: Random(7));
    exporter = Exporter(store);
  });

  tearDownAll(() {
    File(inOut('e2e_report.json')).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
  });

  Future<Project> syncProject(String audioName, {required int startUs, required int durationUs, required int offsetUs}) async {
    var p = await store.create(title: '');
    final (withAudio, asset) = await store.importAsset(p, File(inFixtures(audioName)), AssetType.audio);
    p = withAudio.copyWith(
      durationUs: durationUs,
      audio: AudioTrack(assetId: asset.id, sourceStartUs: startUs),
      layers: <Layer>[
        UnknownLayer(
          id: 'flash',
          startUs: 0,
          endUs: durationUs,
          z: 100,
          type: syncFlashLayerType,
          raw: <String, Object?>{'offsetUs': offsetUs, 'periodUs': microsPerSecond},
        ),
      ],
    );
    return store.save(p);
  }

  Future<void> run(WidgetTester tester, String name, Future<Map<String, Object?>> Function() body) async {
    await tester.runAsync(() async {
      try {
        report[name] = await body();
      } catch (e) {
        report[name] = <String, Object?>{'ok': false, 'error': '$e'};
        rethrow;
      }
    });
  }

  Map<String, Object?> describe(ExportResult r, ExportPreset preset, int durationUs) => <String, Object?>{
        'ok': true,
        'path': r.path,
        'width': preset.width,
        'height': preset.height,
        'durationUs': durationUs,
        'frames': r.frames,
        'hardware': r.hardware,
        'seconds': r.elapsed.inMilliseconds / 1000.0,
        'clippedSamples': r.clippedSamples,
        'audioEndedEarly': r.audioEndedEarly,
      };

  testWidgets('sync 1080x1920 30 s from 48 kHz WAV', (tester) async {
    await run(tester, 'sync_1080_30s', () async {
      final p = await syncProject('sync_click_48k_stereo_30s.wav', startUs: 0, durationUs: 30 * microsPerSecond, offsetUs: microsPerSecond);
      final r = await exporter.export(p, inOut('sync_1080_30s.mp4'), ExportPreset.vertical1080, preferHardware: false);
      return describe(r, ExportPreset.vertical1080, 30 * microsPerSecond);
    });
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('sync 1080x1920 60 s from 48 kHz WAV, hardware preferred', (tester) async {
    await run(tester, 'sync_1080_60s', () async {
      final p = await syncProject('sync_click_48k_stereo_60s.wav', startUs: 0, durationUs: 60 * microsPerSecond, offsetUs: microsPerSecond);
      final r = await exporter.export(p, inOut('sync_1080_60s.mp4'), ExportPreset.vertical1080, preferHardware: true);
      return describe(r, ExportPreset.vertical1080, 60 * microsPerSecond);
    });
  }, timeout: const Timeout(Duration(minutes: 15)));

  testWidgets('trimmed 44.1 kHz mono to 720x1280 15 s, Unicode output name', (tester) async {
    await run(tester, 'trim_720_15s', () async {
      final p = await syncProject('sync_click_44.1k_mono_30s.wav', startUs: 5500000, durationUs: 15 * microsPerSecond, offsetUs: 500000);
      final r = await exporter.export(p, inOut('Ніч у місті — 720p.mp4'), ExportPreset.vertical720, preferHardware: true);
      return describe(r, ExportPreset.vertical720, 15 * microsPerSecond);
    });
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('cover and title from MP3, 1080x1920 15 s', (tester) async {
    await run(tester, 'cover_title_mp3_15s', () async {
      var p = await store.create(title: 'Ніч у місті');
      final (a, audio) = await store.importAsset(p, File(inFixtures('sync_click_44.1k_stereo_30s.mp3')), AssetType.audio);
      final (b, cover) = await store.importAsset(a, File(inFixtures('cover_1080x1920.png')), AssetType.image);
      p = b.copyWith(
        durationUs: 15 * microsPerSecond,
        audio: AudioTrack(assetId: audio.id, sourceStartUs: 2000000),
        layers: <Layer>[
          ImageLayer(id: 'cover', startUs: 0, endUs: 15 * microsPerSecond, z: 0, assetId: cover.id),
          const TextLayer(id: 'title', startUs: 0, endUs: 15 * microsPerSecond, z: 10, text: 'Ніч у місті'),
        ],
      );
      p = await store.save(p);
      final r = await exporter.export(p, inOut('cover_title_mp3_15s.mp4'), ExportPreset.vertical1080);
      return describe(r, ExportPreset.vertical1080, 15 * microsPerSecond);
    });
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('spectrum template with audio-reactive layers, 1080x1920 15 s', (tester) async {
    await run(tester, 'template_spectrum_15s', () async {
      var p = await store.create(title: 'Спектр');
      final (a, audio) = await store.importAsset(p, File(inFixtures('sync_click_48k_stereo_30s.wav')), AssetType.audio);
      final (b, cover) = await store.importAsset(a, File(inFixtures('cover_1080x1920.png')), AssetType.image);
      p = b.copyWith(
        durationUs: 15 * microsPerSecond,
        audio: AudioTrack(assetId: audio.id, sourceStartUs: 3 * microsPerSecond),
        layers: <Layer>[
          ImageLayer(id: 'cover', startUs: 0, endUs: 15 * microsPerSecond, z: 0, assetId: cover.id),
          const TextLayer(id: 'title', startUs: 0, endUs: 15 * microsPerSecond, z: 10, text: 'Спектр'),
        ],
      );
      p = await store.save(applyTemplate(p, templateById('spectrum')!));
      final r = await exporter.export(p, inOut('template_spectrum_15s.mp4'), ExportPreset.vertical1080);
      final features = await readFeatureCache(store, p, audio);
      expect(features, isNotNull);
      final tempo = estimateTempo(features!);
      return <String, Object?>{
        ...describe(r, ExportPreset.vertical1080, 15 * microsPerSecond),
        'tempoBpm': tempo?.bpm,
        'tempoConfidence': tempo?.confidence,
      };
    });
  }, timeout: const Timeout(Duration(minutes: 10)));

  Future<Project> campaignBase() async {
    var p = await store.create(title: 'Серія');
    final (a, audio) = await store.importAsset(p, File(inFixtures('sync_click_48k_stereo_30s.wav')), AssetType.audio);
    final (b, cover) = await store.importAsset(a, File(inFixtures('cover_1080x1920.png')), AssetType.image);
    p = b.copyWith(
      artist: 'InkBeat',
      durationUs: 10 * microsPerSecond,
      audio: AudioTrack(assetId: audio.id, sourceStartUs: 0),
      layers: <Layer>[
        ImageLayer(id: 'cover', startUs: 0, endUs: 10 * microsPerSecond, z: 0, assetId: cover.id),
        const TextLayer(id: 'title', startUs: 0, endUs: 10 * microsPerSecond, z: 10, text: 'Серія'),
        LyricsLayer(
          id: 'lyrics',
          startUs: 0,
          endUs: 10 * microsPerSecond,
          z: 20,
          lines: distributeLines(parseLyrics('Перший рядок пісні\nДругий рядок\nТретій рядок\nЧетвертий'), 0, 30 * microsPerSecond),
        ),
      ],
    );
    return store.save(p);
  }

  for (final (index, template) in <(int, String)>[(0, 'karaoke'), (1, 'dreamy'), (2, 'vinyl')]) {
    testWidgets('campaign item ${index + 1}: $template 720x1280 10 s', (tester) async {
      await run(tester, 'campaign_${index + 1}', () async {
        final base = await campaignBase();
        final items = planCampaign(
          songDurationUs: 30 * microsPerSecond,
          count: 3,
          lengthsUs: <int>[10 * microsPerSecond],
          templateIds: <String>[template],
          seed: 11,
        );
        var variant = campaignVariant(base, items[index], label: 'Новий трек');
        if (template == 'vinyl') {
          variant = addLayer(variant, RhythmLayer(id: 'game', startUs: 0, endUs: variant.durationUs, z: 90, game: RhythmGame.tiles));
        }
        variant = applyBrandKit(variant, const BrandKit(font: 'Oswald', handle: '@inkbeat'));
        expect(variant.validate(), isEmpty);
        final r = await exporter.export(variant, inOut('campaign_${index + 1}.mp4'), ExportPreset.vertical720);
        return describe(r, ExportPreset.vertical720, 10 * microsPerSecond);
      });
    }, timeout: const Timeout(Duration(minutes: 10)));
  }

  testWidgets('cancel removes the partial file', (tester) async {
    await run(tester, 'cancel', () async {
      final p = await syncProject('sync_click_48k_stereo_30s.wav', startUs: 0, durationUs: 30 * microsPerSecond, offsetUs: microsPerSecond);
      final token = CancelToken();
      final target = inOut('cancelled.mp4');
      var cancelledAt = -1;
      Object? error;
      try {
        await exporter.export(p, target, ExportPreset.vertical1080, cancel: token, onProgress: (pr) {
          if (pr.framesDone >= 60 && !token.isCancelled) {
            cancelledAt = pr.framesDone;
            token.cancel();
          }
        });
      } catch (e) {
        error = e;
      }
      expect(error, isA<ExportCancelled>());
      final leftovers = Directory(outDir).listSync().whereType<File>().where((f) => f.path.contains('cancelled')).toList();
      expect(leftovers, isEmpty, reason: leftovers.map((f) => f.path).join(', '));
      return <String, Object?>{'ok': true, 'cancelledAtFrame': cancelledAt};
    });
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets('not enough disk space stops before encoding', (tester) async {
    await run(tester, 'no_space', () async {
      final p = await syncProject('sync_click_48k_stereo_30s.wav', startUs: 0, durationUs: 30 * microsPerSecond, offsetUs: microsPerSecond);
      final tight = Exporter(store, freeSpace: (_) => 1024);
      Object? error;
      try {
        await tight.export(p, inOut('no_space.mp4'), ExportPreset.vertical1080);
      } catch (e) {
        error = e;
      }
      expect(error, isA<ExportNoSpace>());
      expect(File(inOut('no_space.mp4')).existsSync(), isFalse);
      final real = nativeFreeSpace(outDir);
      expect(real, isNotNull);
      return <String, Object?>{'ok': true, 'requiredBytes': (error! as ExportNoSpace).requiredBytes, 'freeBytes': real};
    });
  });

  testWidgets('missing audio gives a clear error', (tester) async {
    await run(tester, 'no_audio', () async {
      final p = await store.create(title: 'empty');
      Object? error;
      try {
        await exporter.export(p, inOut('no_audio.mp4'), ExportPreset.vertical1080);
      } catch (e) {
        error = e;
      }
      expect(error, isA<ExportFailed>());
      expect(File(inOut('no_audio.mp4')).existsSync(), isFalse);
      return <String, Object?>{'ok': true, 'message': '$error'};
    });
  });
}
