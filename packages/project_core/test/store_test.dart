import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

void main() {
  late Directory tmp;
  late ProjectStore store;
  late DateTime now;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('inkbeat_store_');
    now = DateTime.utc(2026, 12, 6, 12);
    store = ProjectStore(tmp, clock: () => now, random: Random(42));
  });

  tearDown(() {
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } on FileSystemException {
      return;
    }
  });

  File fileIn(String id, String name) => File(ProjectStore.join(store.projectDir(id).path, name));

  test('create then load returns the same project', () async {
    final p = await store.create(title: 'Ніч у місті', artist: 'InkBeat');
    final r = await store.load(p.id);
    expect(r.source, LoadSource.main);
    expect(encodeProject(r.project), encodeProject(p));
    expect(r.project.layers.whereType<TextLayer>().single.text, 'Ніч у місті');
    expect(fileIn(p.id, ProjectStore.tempFile).existsSync(), isFalse);
  });

  test('save keeps the previous version as backup and updates time', () async {
    final p = await store.create(title: 'v1');
    now = now.add(const Duration(minutes: 1));
    final saved = await store.save(p.copyWith(title: 'v2'));
    expect(saved.updatedAt, now);
    final bak = decodeProject(fileIn(p.id, ProjectStore.backupFile).readAsStringSync());
    expect(bak.title, 'v1');
    expect((await store.load(p.id)).project.title, 'v2');
  });

  test('corrupted main file falls back to backup', () async {
    final p = await store.create(title: 'good');
    await store.save(p.copyWith(title: 'good 2'));
    fileIn(p.id, ProjectStore.projectFile).writeAsStringSync('{broken');
    final r = await store.load(p.id);
    expect(r.recoveredFromBackup, isTrue);
    expect(r.project.title, 'good');
    expect(r.mainError, isA<ProjectFormatException>());
  });

  test('missing main file falls back to backup', () async {
    final p = await store.create(title: 'a');
    await store.save(p.copyWith(title: 'b'));
    fileIn(p.id, ProjectStore.projectFile).deleteSync();
    expect((await store.load(p.id)).recoveredFromBackup, isTrue);
  });

  test('both files broken throws ProjectLoadException', () async {
    final p = await store.create(title: 'a');
    fileIn(p.id, ProjectStore.projectFile).writeAsStringSync('x');
    fileIn(p.id, ProjectStore.backupFile).writeAsStringSync('y');
    expect(() => store.load(p.id), throwsA(isA<ProjectLoadException>()));
  });

  test('leftover temp file does not affect loading or saving', () async {
    final p = await store.create(title: 'a');
    fileIn(p.id, ProjectStore.tempFile).writeAsStringSync('garbage');
    expect((await store.load(p.id)).project.title, 'a');
    await store.save(p.copyWith(title: 'b'));
    expect((await store.load(p.id)).project.title, 'b');
  });

  test('newer schema is not silently replaced by backup', () async {
    final p = await store.create(title: 'a');
    final json = projectToJson(p)..['schemaVersion'] = 99;
    fileIn(p.id, ProjectStore.projectFile).writeAsStringSync(jsonEncode(json));
    expect(() => store.load(p.id), throwsA(isA<ProjectTooNewException>()));
  });

  test('project file with a different id is rejected', () async {
    final a = await store.create(title: 'a');
    final b = await store.create(title: 'b');
    await store.save(b.copyWith(title: 'b2'));
    fileIn(b.id, ProjectStore.projectFile).writeAsStringSync(encodeProject(a));
    final r = await store.load(b.id);
    expect(r.recoveredFromBackup, isTrue);
    expect(r.project.id, b.id);
    expect(r.project.title, 'b');
  });

  test('invalid project ids are rejected', () {
    expect(() => store.projectDir('../x'), throwsArgumentError);
    expect(() => store.projectDir(''), throwsArgumentError);
  });

  test('invalid projects are not written', () async {
    final p = await store.create(title: 'a');
    expect(() => store.save(p.copyWith(durationUs: 0)), throwsA(isA<ProjectFormatException>()));
    expect((await store.load(p.id)).project.durationUs, ProjectStore.defaultDurationUs);
  });

  group('importAsset', () {
    late File source;
    late List<int> content;

    setUp(() {
      content = List<int>.generate(300000, (i) => (i * 31 + 7) & 0xff);
      final srcDir = Directory(ProjectStore.join(tmp.path, 'source files'))..createSync();
      source = File(ProjectStore.join(srcDir.path, 'Ніч у місті — тест.WAV'))..writeAsBytesSync(content);
    });

    test('copies with content hash name and keeps original name', () async {
      final p = await store.create(title: 'a');
      final (updated, asset) = await store.importAsset(p, source, AssetType.audio);
      final sha = sha256Hex(content);
      expect(asset.sha256, sha);
      expect(asset.path, 'assets/$sha.wav');
      expect(asset.originalName, 'Ніч у місті — тест.WAV');
      expect(asset.bytes, content.length);
      expect(updated.assets, contains(asset));
      final copy = store.assetFile(updated, asset);
      expect(copy.readAsBytesSync(), content);
      expect(source.existsSync(), isTrue);
    });

    test('importing the same file twice is deduplicated', () async {
      final p = await store.create(title: 'a');
      final (p1, a1) = await store.importAsset(p, source, AssetType.audio);
      final (p2, a2) = await store.importAsset(p1, source, AssetType.audio);
      expect(a2, a1);
      expect(p2.assets.length, 1);
      final files = Directory(ProjectStore.join(store.projectDir(p.id).path, ProjectStore.assetsDir))
          .listSync()
          .whereType<File>()
          .toList();
      expect(files.length, 1);
    });

    test('imported assets survive save and load', () async {
      final p = await store.create(title: 'a');
      final (withAsset, asset) = await store.importAsset(p, source, AssetType.audio);
      await store.save(withAsset.copyWith(audio: AudioTrack(assetId: asset.id, sourceStartUs: 1000000)));
      final loaded = (await store.load(p.id)).project;
      expect(loaded.audio!.assetId, asset.id);
      expect(loaded.assetById(asset.id), asset);
    });

    test('missing source throws and leaves no temp files', () async {
      final p = await store.create(title: 'a');
      final missing = File(ProjectStore.join(tmp.path, 'nope.wav'));
      expect(() => store.importAsset(p, missing, AssetType.audio), throwsA(isA<FileSystemException>()));
    });
  });

  test('list returns projects newest first and reports broken ones', () async {
    final a = await store.create(title: 'older');
    now = now.add(const Duration(hours: 1));
    final b = await store.create(title: 'newer');
    final broken = await store.create(title: 'broken');
    fileIn(broken.id, ProjectStore.projectFile).writeAsStringSync('x');
    Directory(ProjectStore.join(tmp.path, 'not a project')).createSync();
    final list = await store.list();
    expect(list.length, 3);
    final ok = list.where((s) => !s.isBroken).map((s) => s.id).toList();
    expect(ok, <String>[b.id, a.id]);
    expect(list.where((s) => s.isBroken).single.id, broken.id);
  });
}
