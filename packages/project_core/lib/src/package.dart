import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'codec.dart';
import 'model.dart';
import 'names.dart';
import 'sha256.dart';
import 'store.dart';
import 'zip.dart';

const String packageFormat = 'inkbeat-package';
const int packageFormatVersion = 1;
const String packageExtension = 'inkbeat';
const String manifestName = 'manifest.json';
const String projectEntryName = 'project.json';
const int maxPackageEntries = 200;
const int maxPackageBytes = 2 * 1024 * 1024 * 1024;
const int maxProjectJsonBytes = 8 * 1024 * 1024;

final RegExp _packagedAssetPath = RegExp(r'^assets/[0-9a-f]{64}(\.[a-z0-9]{1,8})?$');

bool isPackagedAssetPath(String path) => isSafeRelativeAssetPath(path) && _packagedAssetPath.hasMatch(path);

class PackageException implements Exception {
  PackageException(this.message);

  final String message;

  @override
  String toString() => 'PackageException: $message';
}

Future<String> _sha256OfFile(File f) async {
  final h = Sha256();
  await for (final chunk in f.openRead()) {
    h.add(chunk);
  }
  return h.closeHex();
}

Future<void> _deleteDirQuietly(Directory dir) async {
  try {
    if (await dir.exists()) await dir.delete(recursive: true);
  } on FileSystemException {
    return;
  }
}

Future<void> exportProjectPackage(ProjectStore store, String projectId, File output) async {
  final project = (await store.load(projectId)).project;
  final files = <Map<String, Object?>>[];
  for (final asset in project.assets) {
    final file = store.assetFile(project, asset);
    if (!await file.exists()) throw PackageException('missing asset ${asset.path}');
    files.add(<String, Object?>{
      'path': asset.path,
      'bytes': await file.length(),
      'sha256': await _sha256OfFile(file),
    });
  }
  final projectBytes = utf8.encode(encodeProject(project));
  final manifest = <String, Object?>{
    'format': packageFormat,
    'version': packageFormatVersion,
    'projectTitle': project.title,
    'project': <String, Object?>{'bytes': projectBytes.length, 'sha256': sha256Hex(projectBytes)},
    'files': files,
  };
  final temp = File('${output.path}.part');
  final writer = await ZipWriter.create(temp);
  try {
    await writer.addBytes(manifestName, utf8.encode(const JsonEncoder.withIndent('  ').convert(manifest)));
    await writer.addBytes(projectEntryName, projectBytes);
    for (final asset in project.assets) {
      await writer.addFile(asset.path, store.assetFile(project, asset));
    }
    await writer.close();
  } catch (_) {
    await writer.abort();
    if (await temp.exists()) await temp.delete();
    rethrow;
  }
  if (await output.exists()) await output.delete();
  await temp.rename(output.path);
}

Future<Project> importProjectPackage(ProjectStore store, File input, {DateTime Function()? clock}) async {
  final ZipReader reader;
  try {
    reader = await ZipReader.open(input);
  } on ZipFormatException catch (e) {
    throw PackageException('not a valid package: ${e.message}');
  }
  Directory? staging;
  try {
    if (reader.entries.length > maxPackageEntries) throw PackageException('too many files in the package');
    var total = 0;
    for (final e in reader.entries) {
      final n = e.name;
      if (n != manifestName && n != projectEntryName && !isPackagedAssetPath(n)) {
        throw PackageException('unsafe or unexpected path in package: $n');
      }
      total += e.size;
      if (total > maxPackageBytes) throw PackageException('package is too large');
    }
    final manifestEntry = reader.entry(manifestName);
    final projectEntry = reader.entry(projectEntryName);
    if (manifestEntry == null || projectEntry == null) throw PackageException('manifest or project is missing');
    final Object? manifestJson;
    try {
      manifestJson = jsonDecode(utf8.decode(await reader.readBytes(manifestEntry, maxBytes: 1024 * 1024)));
    } on FormatException {
      throw PackageException('manifest is not valid JSON');
    }
    if (manifestJson is! Map<String, Object?> ||
        manifestJson['format'] != packageFormat ||
        manifestJson['version'] is! int) {
      throw PackageException('not an InkBeat package');
    }
    if ((manifestJson['version']! as int) > packageFormatVersion) {
      throw PackageException('package was created by a newer version');
    }
    final projectBytes = await reader.readBytes(projectEntry, maxBytes: maxProjectJsonBytes);
    final projectMeta = manifestJson['project'];
    if (projectMeta is! Map<String, Object?> || projectMeta['sha256'] != sha256Hex(projectBytes)) {
      throw PackageException('project checksum does not match');
    }
    final Project source;
    try {
      source = decodeProject(utf8.decode(projectBytes));
    } on FormatException {
      throw PackageException('project.json is not valid UTF-8');
    } on ProjectFormatException catch (e) {
      throw PackageException('project.json is invalid: ${e.errors.join('; ')}');
    } on ProjectTooNewException {
      throw PackageException('package was created by a newer version');
    }
    final declared = <String, Map<String, Object?>>{};
    final filesJson = manifestJson['files'];
    if (filesJson is! List<Object?>) throw PackageException('manifest has no file list');
    for (final f in filesJson) {
      if (f is! Map<String, Object?> || f['path'] is! String || f['sha256'] is! String || f['bytes'] is! int) {
        throw PackageException('manifest file entry is malformed');
      }
      declared[f['path']! as String] = f;
    }
    for (final asset in source.assets) {
      if (!isPackagedAssetPath(asset.path)) throw PackageException('unexpected asset path ${asset.path}');
      if (!declared.containsKey(asset.path) || reader.entry(asset.path) == null) {
        throw PackageException('asset ${asset.path} is missing from the package');
      }
    }
    final now = (clock ?? DateTime.now)();
    final newId = newProjectId(now, Random.secure());
    staging = Directory(ProjectStore.join(store.root.path, '.import-$newId'));
    await staging.create(recursive: true);
    for (final asset in source.assets) {
      final e = reader.entry(asset.path)!;
      final meta = declared[asset.path]!;
      var out = staging.path;
      for (final part in asset.path.split('/')) {
        out = ProjectStore.join(out, part);
      }
      final file = File(out);
      await file.parent.create(recursive: true);
      await reader.extractTo(e, file, maxBytes: maxPackageBytes);
      if (await file.length() != meta['bytes'] || await _sha256OfFile(file) != meta['sha256']) {
        throw PackageException('checksum mismatch for ${asset.path}');
      }
    }
    final target = store.projectDir(newId);
    await staging.rename(target.path);
    staging = null;
    final imported = source.withId(newId).withExtra('archived', null).copyWith(updatedAt: now);
    try {
      return await store.save(imported, touch: false);
    } catch (_) {
      await target.delete(recursive: true);
      rethrow;
    }
  } on ZipFormatException catch (e) {
    throw PackageException(e.message);
  } finally {
    await reader.close();
    final s = staging;
    if (s != null) await _deleteDirQuietly(s);
  }
}
