import 'dart:io';
import 'dart:math';

import 'codec.dart';
import 'model.dart';
import 'names.dart';
import 'sha256.dart';
import 'time.dart';

enum LoadSource { main, backup }

class LoadResult {
  const LoadResult(this.project, this.source, {this.mainError});

  final Project project;
  final LoadSource source;
  final Object? mainError;

  bool get recoveredFromBackup => source == LoadSource.backup;
}

class ProjectLoadException implements Exception {
  ProjectLoadException(this.id, this.causes);

  final String id;
  final List<Object> causes;

  @override
  String toString() => 'ProjectLoadException($id): ${causes.join(' | ')}';
}

class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.title,
    this.artist = '',
    this.updatedAt,
    this.recoveredFromBackup = false,
    this.archived = false,
    this.error,
  });

  final String id;
  final String title;
  final String artist;
  final DateTime? updatedAt;
  final bool recoveredFromBackup;
  final bool archived;
  final Object? error;

  bool get isBroken => error != null;
}

final RegExp _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
final RegExp _extPattern = RegExp(r'^[a-z0-9]{1,8}$');

class ProjectStore {
  ProjectStore(this.root, {DateTime Function()? clock, Random? random})
      : _clock = clock ?? DateTime.now,
        _random = random ?? Random.secure();

  static const String projectFile = 'project.json';
  static const String backupFile = 'project.json.bak';
  static const String tempFile = 'project.json.tmp';
  static const String assetsDir = 'assets';
  static const int defaultDurationUs = 15 * microsPerSecond;

  final Directory root;
  final DateTime Function() _clock;
  final Random _random;

  static String join(String a, String b) {
    final sep = Platform.pathSeparator;
    if (a.endsWith(sep) || a.endsWith('/')) return '$a$b';
    return '$a$sep$b';
  }

  Directory projectDir(String id) {
    if (!_idPattern.hasMatch(id)) throw ArgumentError.value(id, 'id', 'invalid project id');
    return Directory(join(root.path, id));
  }

  File assetFile(Project project, Asset asset) {
    if (!isSafeRelativeAssetPath(asset.path)) throw ArgumentError.value(asset.path, 'asset.path', 'unsafe path');
    var path = projectDir(project.id).path;
    for (final part in asset.path.split('/')) {
      path = join(path, part);
    }
    return File(path);
  }

  Future<Project> create({required String title, String artist = ''}) async {
    final now = _clock();
    final project = Project(
      id: newProjectId(now, _random),
      title: title,
      artist: artist,
      durationUs: defaultDurationUs,
      seed: _random.nextInt(1 << 31),
      layers: <Layer>[
        TextLayer(id: 'title', startUs: 0, endUs: defaultDurationUs, z: 10, text: title),
      ],
      createdAt: now,
      updatedAt: now,
    );
    return save(project, touch: false);
  }

  Future<Project> save(Project input, {bool touch = true}) async {
    final project = touch ? input.copyWith(updatedAt: _clock()) : input;
    final errors = project.validate();
    if (errors.isNotEmpty) throw ProjectFormatException(errors);
    final dir = projectDir(project.id);
    await dir.create(recursive: true);
    final text = encodeProject(project);
    final tmp = File(join(dir.path, tempFile));
    final raf = await tmp.open(mode: FileMode.write);
    try {
      await raf.writeString(text);
      await raf.flush();
    } finally {
      await raf.close();
    }
    decodeProject(await tmp.readAsString());
    final main = File(join(dir.path, projectFile));
    if (await main.exists()) {
      final bakTmp = File(join(dir.path, '$backupFile.tmp'));
      await main.copy(bakTmp.path);
      await _replace(bakTmp, File(join(dir.path, backupFile)));
    }
    await _replace(tmp, main);
    return project;
  }

  Future<LoadResult> load(String id) async {
    final dir = projectDir(id);
    Object mainError = StateError('unknown');
    try {
      return LoadResult(await _readProject(File(join(dir.path, projectFile)), id), LoadSource.main);
    } on ProjectTooNewException {
      rethrow;
    } catch (e) {
      mainError = e;
    }
    try {
      final p = await _readProject(File(join(dir.path, backupFile)), id);
      return LoadResult(p, LoadSource.backup, mainError: mainError);
    } on ProjectTooNewException {
      rethrow;
    } catch (e) {
      throw ProjectLoadException(id, <Object>[mainError, e]);
    }
  }

  Future<List<ProjectSummary>> list() async {
    if (!await root.exists()) return <ProjectSummary>[];
    final out = <ProjectSummary>[];
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final id = entity.path.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).last;
      if (!_idPattern.hasMatch(id)) continue;
      final hasMain = await File(join(entity.path, projectFile)).exists();
      final hasBak = await File(join(entity.path, backupFile)).exists();
      if (!hasMain && !hasBak) continue;
      try {
        final r = await load(id);
        out.add(ProjectSummary(
          id: id,
          title: r.project.title,
          artist: r.project.artist,
          updatedAt: r.project.updatedAt,
          recoveredFromBackup: r.recoveredFromBackup,
          archived: r.project.archived,
        ));
      } catch (e) {
        out.add(ProjectSummary(id: id, title: '', error: e));
      }
    }
    out.sort((a, b) {
      final ua = a.updatedAt;
      final ub = b.updatedAt;
      if (ua != null && ub != null && ua != ub) return ub.compareTo(ua);
      if (ua == null && ub != null) return 1;
      if (ua != null && ub == null) return -1;
      return a.id.compareTo(b.id);
    });
    return out;
  }

  Future<(Project, Asset)> importAsset(Project project, File source, AssetType type) async {
    if (!await source.exists()) throw FileSystemException('source file not found', source.path);
    final dir = Directory(join(projectDir(project.id).path, assetsDir));
    await dir.create(recursive: true);
    final ext = _extension(source.path);
    final tmp = File(join(dir.path, '.import-${_random.nextInt(1 << 32).toRadixString(16)}.tmp'));
    final hasher = Sha256();
    var bytes = 0;
    final sink = tmp.openWrite();
    try {
      await for (final chunk in source.openRead()) {
        hasher.add(chunk);
        bytes += chunk.length;
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
    } catch (_) {
      await sink.close().catchError((Object _) {});
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
    final sha = hasher.closeHex();
    final name = ext.isEmpty ? sha : '$sha.$ext';
    final dest = File(join(dir.path, name));
    if (await dest.exists() && await dest.length() == bytes) {
      await tmp.delete();
    } else {
      await _replace(tmp, dest);
    }
    for (final a in project.assets) {
      if (a.sha256 == sha && a.type == type) return (project, a);
    }
    final asset = Asset(
      id: '${type.name}_${sha.substring(0, 12)}',
      path: '$assetsDir/$name',
      type: type,
      sha256: sha,
      originalName: _basename(source.path),
      bytes: bytes,
    );
    return (project.copyWith(assets: <Asset>[...project.assets, asset]), asset);
  }

  Future<Project> duplicate(String id, {required String title}) async {
    final source = (await load(id)).project;
    final now = _clock();
    final newId = newProjectId(now, _random);
    final target = Directory(join(projectDir(newId).path, assetsDir));
    await target.create(recursive: true);
    try {
      for (final asset in source.assets) {
        final from = assetFile(source, asset);
        if (await from.exists()) {
          await from.copy(assetFile(source.withId(newId), asset).path);
        }
      }
      final copy = source
          .withId(newId)
          .withExtra('archived', null)
          .copyWith(title: title, createdAt: now, updatedAt: now);
      return await save(copy, touch: false);
    } catch (_) {
      await _deleteQuietly(projectDir(newId));
      rethrow;
    }
  }

  Future<Project> setArchived(String id, bool archived) async {
    final p = (await load(id)).project;
    return save(p.withExtra('archived', archived ? true : null));
  }

  Future<void> deletePermanently(String id) async {
    final r = await load(id);
    if (!r.project.archived) throw StateError('only archived projects can be deleted permanently');
    await projectDir(id).delete(recursive: true);
  }

  Future<int> collectGarbage(Project project) async {
    final dir = Directory(join(projectDir(project.id).path, assetsDir));
    if (!await dir.exists()) return 0;
    final keep = <String>{
      for (final a in project.assets)
        if (a.path.startsWith('$assetsDir/')) a.path.substring(assetsDir.length + 1),
    };
    var removed = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = _basename(entity.path);
      if (keep.contains(name)) continue;
      try {
        await entity.delete();
        removed++;
      } on FileSystemException {
        continue;
      }
    }
    return removed;
  }

  Future<void> _deleteQuietly(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      return;
    }
  }

  Future<Project> _readProject(File file, String expectedId) async {
    final p = decodeProject(await file.readAsString());
    if (p.id != expectedId) {
      throw ProjectFormatException(<String>['id: file belongs to ${p.id}, folder is $expectedId']);
    }
    return p;
  }

  Future<void> _replace(File from, File to) async {
    try {
      await from.rename(to.path);
    } on FileSystemException {
      if (await to.exists()) {
        await to.delete();
        await from.rename(to.path);
      } else {
        rethrow;
      }
    }
  }

  static String _basename(String path) => path.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).last;

  static String _extension(String path) {
    final base = _basename(path);
    final dot = base.lastIndexOf('.');
    if (dot <= 0 || dot == base.length - 1) return '';
    final ext = base.substring(dot + 1).toLowerCase();
    return _extPattern.hasMatch(ext) ? ext : '';
  }
}
