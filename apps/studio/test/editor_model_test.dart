import 'dart:io';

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
}
