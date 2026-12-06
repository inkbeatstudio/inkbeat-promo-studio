import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_core/project_core.dart';

const String _pythonZip =
    'UEsDBBQAAAAIAAAAIQDktCxKIAAAAMwBAAAJAAAAaGVsbG8udHh0uzD/YsOFHRc2XZx2sUlHwTMv2yk1sURR4cKo8NATBgBQSwMEFAAAAAAAAAAhAP95DLUyAAAAMgAAAAoAAABzdG9yZWQuYmluAAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKissLS4vMDFQSwECFAMUAAAACAAAACEA5LQsSiAAAADMAQAACQAAAAAAAAAAAAAAgAEAAAAAaGVsbG8udHh0UEsBAhQDFAAAAAAAAAAhAP95DLUyAAAAMgAAAAoAAAAAAAAAAAAAAIABRwAAAHN0b3JlZC5iaW5QSwUGAAAAAAIAAgBvAAAAoQAAAAAA';

void main() {
  late Directory tmp;
  late ProjectStore store;
  late DateTime now;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('inkbeat_pkg_');
    now = DateTime.utc(2026, 12, 6, 12);
    store = ProjectStore(Directory(ProjectStore.join(tmp.path, 'projects')), clock: () => now, random: Random(7));
  });

  tearDown(() {
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } on FileSystemException {
      return;
    }
  });

  File temp(String name) => File(ProjectStore.join(tmp.path, name));

  Future<Project> projectWithAudio() async {
    final p = await store.create(title: 'Пакет');
    final src = temp('song.wav')..writeAsBytesSync(List<int>.generate(5000, (i) => (i * 7) & 0xff));
    final (withAsset, asset) = await store.importAsset(p, src, AssetType.audio);
    return store.save(withAsset.copyWith(audio: AudioTrack(assetId: asset.id, sourceStartUs: 0)));
  }

  group('zip', () {
    test('crc32 matches the reference value', () {
      expect(crc32(utf8.encode('123456789')), 0xCBF43926);
      expect(crc32(const <int>[]), 0);
    });

    test('writer output round trips through the reader', () async {
      final f = temp('a.zip');
      final w = await ZipWriter.create(f);
      final big = Uint8List.fromList(List<int>.generate(3 * 1024 * 1024 + 17, (i) => (i * 31) & 0xff));
      final src = temp('big.bin')..writeAsBytesSync(big);
      await w.addBytes('manifest.json', utf8.encode('{"a":"Привіт"}'));
      await w.addFile('assets/big.bin', src);
      await w.addBytes('assets/empty', const <int>[]);
      await w.close();
      final r = await ZipReader.open(f);
      try {
        expect(r.entries.map((e) => e.name), <String>['manifest.json', 'assets/big.bin', 'assets/empty']);
        expect(utf8.decode(await r.readBytes(r.entry('manifest.json')!, maxBytes: 1024)), '{"a":"Привіт"}');
        final out = temp('out.bin');
        await r.extractTo(r.entry('assets/big.bin')!, out, maxBytes: 1 << 30);
        expect(out.readAsBytesSync(), big);
        expect(await r.readBytes(r.entry('assets/empty')!, maxBytes: 0), isEmpty);
      } finally {
        await r.close();
      }
    });

    test('reads deflate and stored entries made by another tool', () async {
      final f = temp('py.zip')..writeAsBytesSync(base64.decode(_pythonZip));
      final r = await ZipReader.open(f);
      try {
        final text = utf8.decode(await r.readBytes(r.entry('hello.txt')!, maxBytes: 4096));
        expect(text, List<String>.filled(20, 'Привіт, InkBeat! ').join());
        expect(await r.readBytes(r.entry('stored.bin')!, maxBytes: 64), List<int>.generate(50, (i) => i));
        final out = temp('hello.txt');
        await r.extractTo(r.entry('hello.txt')!, out, maxBytes: 4096);
        expect(out.readAsStringSync(), text);
      } finally {
        await r.close();
      }
    });

    test('rejects duplicates, oversize reads and corrupted data', () async {
      final f = temp('d.zip');
      final w = await ZipWriter.create(f);
      await w.addBytes('x', utf8.encode('hello world'));
      await expectLater(w.addBytes('x', const <int>[1]), throwsA(isA<ZipFormatException>()));
      await w.close();
      final bytes = f.readAsBytesSync();
      final r = await ZipReader.open(f);
      await expectLater(r.readBytes(r.entry('x')!, maxBytes: 3), throwsA(isA<ZipFormatException>()));
      await r.close();
      bytes[31] ^= 0xff;
      f.writeAsBytesSync(bytes);
      final r2 = await ZipReader.open(f);
      await expectLater(r2.readBytes(r2.entry('x')!, maxBytes: 100), throwsA(isA<ZipFormatException>()));
      await r2.close();
      await expectLater(ZipReader.open(temp('a.zip')..writeAsStringSync('not a zip at all, sorry')),
          throwsA(isA<ZipFormatException>()));
    });
  });

  group('package', () {
    test('export then import creates an identical independent copy', () async {
      final p = await projectWithAudio();
      final pkg = temp('p.$packageExtension');
      await exportProjectPackage(store, p.id, pkg);
      expect(File('${pkg.path}.part').existsSync(), isFalse);
      now = now.add(const Duration(minutes: 5));
      final imported = await importProjectPackage(store, pkg);
      expect(imported.id, isNot(p.id));
      expect(imported.title, p.title);
      expect(imported.assets.single.sha256, p.assets.single.sha256);
      expect(store.assetFile(imported, imported.assets.single).readAsBytesSync(),
          store.assetFile(p, p.assets.single).readAsBytesSync());
      final list = await store.list();
      expect(list.map((s) => s.id), containsAll(<String>[p.id, imported.id]));
      expect(store.root.listSync().where((e) => e.path.contains('.import-')), isEmpty);
    });

    test('rejects a package with an unsafe path', () async {
      final pkg = temp('evil.inkbeat');
      final w = await ZipWriter.create(pkg);
      await w.addBytes(manifestName, utf8.encode('{"format":"inkbeat-package","version":1}'));
      await w.addBytes('../../evil.txt', utf8.encode('x'));
      await w.close();
      await expectLater(importProjectPackage(store, pkg), throwsA(isA<PackageException>()));
      expect(File(ProjectStore.join(tmp.path, 'evil.txt')).existsSync(), isFalse);
    });

    test('rejects a tampered asset and leaves nothing behind', () async {
      final p = await projectWithAudio();
      final pkg = temp('p.inkbeat');
      await exportProjectPackage(store, p.id, pkg);
      final r = await ZipReader.open(pkg);
      final assetEntry = r.entry(p.assets.single.path)!;
      await r.close();
      final bytes = pkg.readAsBytesSync();
      final at = assetEntry.localHeaderOffset + 30 + utf8.encode(assetEntry.name).length + 10;
      bytes[at] ^= 0x55;
      pkg.writeAsBytesSync(bytes);
      final before = (await store.list()).length;
      await expectLater(importProjectPackage(store, pkg), throwsA(isA<PackageException>()));
      expect((await store.list()).length, before);
      expect(store.root.listSync().where((e) => e.path.contains('.import-')), isEmpty);
    });

    test('rejects files that are not packages', () async {
      final f = temp('x.inkbeat')..writeAsStringSync('hello');
      await expectLater(importProjectPackage(store, f), throwsA(isA<PackageException>()));
      final z = temp('y.inkbeat');
      final w = await ZipWriter.create(z);
      await w.addBytes(manifestName, utf8.encode('{"format":"other","version":1}'));
      await w.addBytes(projectEntryName, utf8.encode('{}'));
      await w.close();
      await expectLater(importProjectPackage(store, z), throwsA(isA<PackageException>()));
    });
  });

  group('project management', () {
    test('duplicate copies assets and gets a new id', () async {
      final p = await projectWithAudio();
      final archived = await store.setArchived(p.id, true);
      expect(archived.archived, isTrue);
      final copy = await store.duplicate(p.id, title: 'Копія');
      expect(copy.id, isNot(p.id));
      expect(copy.title, 'Копія');
      expect(copy.archived, isFalse);
      expect(store.assetFile(copy, copy.assets.single).existsSync(), isTrue);
    });

    test('archive, restore and permanent deletion', () async {
      final p = await store.create(title: 'A');
      await expectLater(store.deletePermanently(p.id), throwsStateError);
      await store.setArchived(p.id, true);
      expect((await store.list()).single.archived, isTrue);
      await store.setArchived(p.id, false);
      expect((await store.list()).single.archived, isFalse);
      await store.setArchived(p.id, true);
      await store.deletePermanently(p.id);
      expect(await store.list(), isEmpty);
      expect(store.projectDir(p.id).existsSync(), isFalse);
    });

    test('collectGarbage removes only unreferenced asset files', () async {
      final p = await projectWithAudio();
      final assets = Directory(ProjectStore.join(store.projectDir(p.id).path, ProjectStore.assetsDir));
      File(ProjectStore.join(assets.path, 'orphan.png')).writeAsBytesSync(const <int>[1, 2, 3]);
      expect(await store.collectGarbage(p), 1);
      expect(store.assetFile(p, p.assets.single).existsSync(), isTrue);
      expect(assets.listSync().length, 1);
    });
  });
}
