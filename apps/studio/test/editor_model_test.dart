import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbeat_studio/src/editor/editor_model.dart';
import 'package:project_core/project_core.dart';

import 'test_support.dart';

void main() {
  late Directory tmp;
  late Fakes fakes;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('inkbeat_editor_');
    fakes = Fakes(tmp);
  });

  tearDown(() {
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } on FileSystemException {
      return;
    }
  });

  Future<EditorModel> newModel({String title = ''}) async {
    final s = fakes.services();
    final p = await s.store.create(title: title);
    return EditorModel(
      store: s.store,
      project: p,
      analyzer: s.analyzer,
      imageValidator: s.imageValidator,
      saveDelay: const Duration(milliseconds: 5),
    );
  }

  test('importing audio sets a 30 s fragment and a title from the file name', () async {
    final m = await newModel();
    final song = fakes.writeFile('Ніч у місті.mp3', 5000);
    final r = await m.importAudio(song.path);
    expect(r.isOk, isTrue);
    expect(m.project.audio, isNotNull);
    expect(m.fragmentUs, 30 * microsPerSecond);
    expect(m.startUs, 0);
    expect(m.titleText, 'Ніч у місті');
    expect(m.project.layers.every((l) => l.endUs == 30 * microsPerSecond), isTrue);
    expect(m.canExport, isTrue);
    await m.flush();
    final loaded = (await m.store.load(m.project.id)).project;
    expect(loaded.audio!.assetId, m.project.audio!.assetId);
    expect(loaded.title, 'Ніч у місті');
    await m.flush();
    m.dispose();
  });

  test('an existing title is kept when audio is imported', () async {
    final m = await newModel(title: 'Мій трек');
    await m.importAudio(fakes.writeFile('other.wav', 100).path);
    expect(m.titleText, 'Мій трек');
    await m.flush();
    m.dispose();
  });

  test('too short or unreadable audio is rejected without changing the project', () async {
    final m = await newModel();
    fakes.songDurationUs = 400000;
    final r1 = await m.importAudio(fakes.writeFile('short.wav', 100).path);
    expect(r1.problem, ImportProblem.tooShort);
    fakes.songDurationUs = 60 * microsPerSecond;
    fakes.audioUnreadable = true;
    final r2 = await m.importAudio(fakes.writeFile('bad.mp3', 100).path);
    expect(r2.problem, ImportProblem.unreadable);
    expect(m.project.audio, isNull);
    expect(m.project.assets, isEmpty);
    expect(m.canExport, isFalse);
    await m.flush();
    m.dispose();
  });

  test('short songs use their full length as the fragment', () async {
    fakes.songDurationUs = 12 * microsPerSecond;
    final m = await newModel();
    await m.importAudio(fakes.writeFile('s.wav', 100).path);
    expect(m.fragmentUs, 12 * microsPerSecond);
    expect(m.presetAvailable(15), isTrue);
    expect(m.presetAvailable(30), isFalse);
    expect(m.maxStartUs, 0);
    await m.flush();
    m.dispose();
  });

  test('fragment length and start are clamped to the song', () async {
    fakes.songDurationUs = 100 * microsPerSecond;
    final m = await newModel();
    await m.importAudio(fakes.writeFile('s.wav', 100).path);
    m.setStartUs(65123456);
    expect(m.startUs, 65120000);
    m.setFragmentSeconds(60);
    expect(m.fragmentUs, 60 * microsPerSecond);
    expect(m.startUs, 40 * microsPerSecond);
    m.setStartUs(-5);
    expect(m.startUs, 0);
    m.setStartUs(999 * microsPerSecond);
    expect(m.startUs, 40 * microsPerSecond);
    m.setFragmentSeconds(15);
    expect(m.project.layers.every((l) => l.endUs == 15 * microsPerSecond), isTrue);
    await m.flush();
    m.dispose();
  });

  test('cover import, fit and replacement keep assets consistent', () async {
    final m = await newModel(title: 't');
    await m.importAudio(fakes.writeFile('a.wav', 100).path);
    final r = await m.importCover(fakes.writeFile('cover.png', 300).path);
    expect(r.isOk, isTrue);
    expect(m.coverLayer!.fit, ImageFit.cover);
    m.setFit(ImageFit.contain);
    expect(m.coverLayer!.fit, ImageFit.contain);
    await m.importCover(fakes.writeFile('cover2.jpg', 400).path);
    expect(m.coverLayer!.fit, ImageFit.contain);
    expect(m.project.assets.where((a) => a.type == AssetType.image).length, 1);
    await m.importAudio(fakes.writeFile('b.wav', 200).path);
    expect(m.project.assets.where((a) => a.type == AssetType.audio).length, 1);
    expect(m.project.validate(), isEmpty);
    fakes.imageUnreadable = true;
    final bad = await m.importCover(fakes.writeFile('bad.png', 10).path);
    expect(bad.problem, ImportProblem.unreadable);
    await m.flush();
    m.dispose();
  });

  test('title edits autosave after the delay', () async {
    final m = await newModel(title: 'a');
    m.setTitle('Нова назва');
    expect(m.titleText, 'Нова назва');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(m.saveState, SaveState.saved);
    final loaded = (await m.store.load(m.project.id)).project;
    expect(loaded.title, 'Нова назва');
    expect(loaded.layers.whereType<TextLayer>().single.text, 'Нова назва');
    m.setTitle('x' * 500);
    expect(m.titleText.length, maxTextLength);
    await m.flush();
    m.dispose();
  });

  test('edits made while a save is running are not lost and saves do not overlap', () async {
    final m = await newModel(title: 'a');
    for (var i = 0; i < 20; i++) {
      m.setTitle('title $i');
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await m.flush();
    expect(m.titleText, 'title 19');
    expect(m.saveState, SaveState.saved);
    final loaded = (await m.store.load(m.project.id)).project;
    expect(loaded.title, 'title 19');
    m.dispose();
  });

  test('missing audio file is reported when the project is reopened', () async {
    final m = await newModel(title: 'a');
    await m.importAudio(fakes.writeFile('a.wav', 100).path);
    await m.flush();
    File(m.audioPath!).deleteSync();
    final reopened = EditorModel(
      store: m.store,
      project: (await m.store.load(m.project.id)).project,
      analyzer: fakes.services().analyzer,
      imageValidator: fakes.services().imageValidator,
    );
    await reopened.loadWaveform();
    expect(reopened.audioProblem, ImportProblem.missing);
    expect(reopened.canExport, isFalse);
    reopened.dispose();
    m.dispose();
  });

  test('undo and redo restore earlier states and drags count as one step', () async {
    final m = await newModel(title: 'a');
    m.setTitle('b');
    m.endGroup();
    final id = m.addTextLayer('Hello');
    expect(m.selectedId, id);
    for (var i = 1; i <= 10; i++) {
      m.setSelectedProperty(AnimProperty.x, 0.5 + i / 100, group: 'drag');
    }
    m.endGroup();
    expect((m.selectedLayer! as TextLayer).x, closeTo(0.6, 1e-9));
    m.undo();
    expect((m.selectedLayer! as TextLayer).x, 0.5);
    m.undo();
    expect(findLayer(m.project, id), isNull);
    m.undo();
    expect(m.titleText, 'a');
    expect(m.canUndo, isFalse);
    m.redo();
    m.redo();
    expect(findLayer(m.project, id), isNotNull);
    await m.flush();
    final loaded = (await m.store.load(m.project.id)).project;
    expect(findLayer(loaded, id), isNotNull);
    m.dispose();
  });

  test('templates, layers, keyframes and splitting through the model', () async {
    final m = await newModel(title: 'Ніч');
    await m.importAudio(fakes.writeFile('a.wav', 100).path);
    await m.importCover(fakes.writeFile('c.png', 300).path);
    m.setArtist('InkBeat');
    m.applyTemplateById('cinematic', label: 'Новий трек');
    expect(m.templateId, 'cinematic');
    expect(m.project.validate(), isEmpty);
    expect(m.titleText, 'Ніч');
    expect(m.coverLayer, isNotNull);
    expect(m.project.layers.whereType<TextLayer>().any((l) => l.id == artistLayerId && l.text == 'InkBeat'), isTrue);
    m.setArtist('Ink Beat');
    expect(m.project.layers.whereType<TextLayer>().firstWhere((l) => l.id == artistLayerId).text, 'Ink Beat');

    final shape = m.addShapeLayer();
    m.updateSelectedShape((x) => x.copyWith(kind: ShapeKind.ellipse, color: 0xFFFFD166));
    expect((findLayer(m.project, shape)! as ShapeLayer).kind, ShapeKind.ellipse);
    m.seek(2 * microsPerSecond);
    m.toggleSelectedKey(AnimProperty.opacity);
    m.seek(4 * microsPerSecond);
    m.setSelectedProperty(AnimProperty.opacity, 0.2);
    m.setSelectedKeyEasing(Easing.linear);
    final sh = findLayer(m.project, shape)! as ShapeLayer;
    expect(sh.transform.opacity.keys.length, 2);
    expect(sh.transform.opacity.at(3 * microsPerSecond), closeTo(0.6, 1e-6));

    m.seek(10 * microsPerSecond);
    expect(m.splitSelectedAtPlayhead(), isTrue);
    expect(m.project.layers.whereType<ShapeLayer>().where((l) => l.id.startsWith(shape)).length, 2);
    m.duplicateSelected();
    final count = m.project.layers.length;
    m.deleteSelected();
    expect(m.project.layers.length, count - 1);
    m.select('title');
    m.updateSelectedStyle((a) => a.copyWith(font: 'Oswald', uppercase: true));
    expect((findLayer(m.project, 'title')! as TextLayer).style.font, 'Oswald');
    m.moveLayerTo('title', 5 * microsPerSecond);
    m.trimLayerEndTo('title', 20 * microsPerSecond);
    expect(m.project.validate(), isEmpty);
    await m.flush();
    final loaded = (await m.store.load(m.project.id)).project;
    expect(loaded.layers.length, m.project.layers.length);
    m.dispose();
  });

  test('image layers can be added and are removed with their asset', () async {
    final m = await newModel(title: 'x');
    final r = await m.addImageLayer(fakes.writeFile('logo.png', 200).path);
    expect(r.isOk, isTrue);
    final id = m.selectedId!;
    expect(m.project.assets.where((a) => a.type == AssetType.image).length, 1);
    m.deleteSelected();
    expect(findLayer(m.project, id), isNull);
    expect(m.project.assets, isEmpty);
    await m.flush();
    m.dispose();
  });

  test('tempo, beats and best fragments come from the analysis', () async {
    const rate = 22050;
    final x = Float32List(rate * 40);
    for (var t = 0.1; t < 40; t += 0.5) {
      final start = (t * rate).round();
      for (var i = 0; i < 300 && start + i < x.length; i++) {
        x[start + i] = (t >= 20 && t < 35 ? 0.9 : 0.2) * math.sin(2 * math.pi * 1200 * i / rate) * math.exp(-i / 60);
      }
    }
    fakes.features = computeFeatures(x, rate);
    fakes.songDurationUs = 40 * microsPerSecond;
    final m = await newModel(title: 't');
    await m.importAudio(fakes.writeFile('beat.wav', 100).path);
    m.setFragmentSeconds(15);
    expect(m.tempo, isNotNull);
    expect(m.tempo!.bpm, closeTo(120, 2));
    expect(m.tempoIsManual, isFalse);
    expect(m.beatTimesInFragment.length, closeTo(30, 2));
    final hooks = m.hooks;
    expect(hooks, isNotEmpty);
    expect(hooks.first.startUs, inInclusiveRange(18 * microsPerSecond, 22 * microsPerSecond));
    m.useHook(hooks.first);
    expect(m.startUs, hooks.first.startUs - hooks.first.startUs % startStepUs);
    m.scaleTempo(0.5);
    expect(m.tempoIsManual, isTrue);
    expect(m.tempo!.bpm, closeTo(60, 1));
    m.nudgeBeatOffset(10000);
    m.resetTempo();
    expect(m.tempoIsManual, isFalse);
    final viz = m.addVisualizerLayer();
    m.updateSelectedVisualizer((v) => v.copyWith(style: VisualizerStyle.circle, bands: 48));
    expect((findLayer(m.project, viz)! as VisualizerLayer).bands, 48);
    expect(m.project.validate(), isEmpty);
    await m.flush();
    m.dispose();
  });

  test('lyrics layer: text, sync while listening, export; effects and Ken Burns', () async {
    final m = await newModel(title: 'Пісня');
    await m.importAudio(fakes.writeFile('a.wav', 100).path);
    final id = m.addLyricsLayer(parseLyrics('Перший рядок\nДругий рядок\nТретій'));
    final layer = findLayer(m.project, id)! as LyricsLayer;
    expect(layer.lines.length, 3);
    expect(layer.lines.every((l) => l.timed), isTrue);
    expect(layer.lines.first.startUs, m.startUs);
    m.setSelectedLyricsText('Перший рядок\nДругий рядок змінено\nТретій\nЧетвертий');
    var l = findLayer(m.project, id)! as LyricsLayer;
    expect(l.lines.length, 4);
    expect(l.lines[1].timed, isTrue);
    expect(l.lines[3].timed, isFalse);
    m.startLyricsSync();
    expect(m.lyricsSyncIndex, 0);
    for (var i = 0; i < 4; i++) {
      m.seek((2 + i * 3) * microsPerSecond);
      m.stampNextLyric();
    }
    expect(m.lyricsSyncIndex, isNull);
    l = findLayer(m.project, id)! as LyricsLayer;
    expect(l.lines.map((x) => x.startUs), <int>[2, 5, 8, 11].map((v) => v * microsPerSecond + m.startUs));
    expect(m.project.validate(), isEmpty);
    expect(m.exportSelectedLyrics(LyricsFormat.lrc), contains('[00:05.00]Другий рядок змінено'));
    expect(m.exportSelectedLyrics(LyricsFormat.srt), contains('00:00:08,000 --> 00:00:11,000'));
    m.updateSelectedStyle((a) => a.copyWith(font: 'Caveat'));
    expect((findLayer(m.project, id)! as LyricsLayer).style.font, 'Caveat');

    final fx = m.addEffectLayer(EffectKind.snow);
    m.updateSelectedEffect((e) => e.copyWith(intensity: 0.9, seed: 9));
    expect((findLayer(m.project, fx)! as EffectLayer).seed, 9);

    await m.importCover(fakes.writeFile('c.png', 300).path);
    m.select('cover');
    m.applyKenBurns(zoomIn: true);
    m.setSelectedBlur(0.4);
    final cover = findLayer(m.project, 'cover')! as ImageLayer;
    expect(cover.transform.scale.keys.length, 2);
    expect(cover.blur, 0.4);
    expect(m.project.validate(), isEmpty);

    m.applyTemplateById('karaoke');
    final lyr = m.project.layers.whereType<LyricsLayer>().single;
    expect(lyr.lines.length, 4);
    m.applyTemplateById('dreamy');
    expect(m.project.layers.whereType<LyricsLayer>().length, 1);
    expect(m.project.layers.whereType<EffectLayer>().length, 4);
    expect(m.project.validate(), isEmpty);
    await m.flush();
    m.dispose();
  });
}
