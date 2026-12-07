import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../folders.dart';

bool get isMobilePlatform => Platform.isAndroid || Platform.isIOS;

bool get isDesktopPlatform => !isMobilePlatform;

List<String> get audioExtensions => <String>[
      'mp3',
      'wav',
      'm4a',
      'aac',
      'flac',
      if (Platform.isWindows) 'wma',
      if (Platform.isAndroid) ...<String>['ogg', 'opus'],
      if (Platform.isIOS) ...<String>['aiff', 'caf'],
    ];

const List<String> imageExtensions = <String>['png', 'jpg', 'jpeg', 'webp', 'bmp'];
const List<String> lyricsExtensions = <String>['txt', 'lrc', 'srt', 'vtt'];

XTypeGroup audioTypeGroup(String label) => XTypeGroup(
      label: label,
      extensions: audioExtensions,
      mimeTypes: const <String>['audio/*'],
      uniformTypeIdentifiers: const <String>['public.audio'],
    );

XTypeGroup imageTypeGroup(String label) => XTypeGroup(
      label: label,
      extensions: imageExtensions,
      mimeTypes: const <String>['image/*'],
      uniformTypeIdentifiers: const <String>['public.image'],
    );

XTypeGroup lyricsTypeGroup(String label) => XTypeGroup(
      label: label,
      extensions: lyricsExtensions,
      mimeTypes: const <String>['text/*', 'application/x-subrip', 'application/octet-stream'],
      uniformTypeIdentifiers: const <String>['public.text', 'public.data'],
    );

XTypeGroup dataTypeGroup(String label, String extension) => XTypeGroup(
      label: label,
      extensions: <String>[extension],
      mimeTypes: const <String>['application/octet-stream', 'application/zip'],
      uniformTypeIdentifiers: const <String>['public.data'],
    );

Directory? _mobileSupport;
Directory? _mobileDocuments;

Future<void> initPlatformFolders() async {
  if (!isMobilePlatform) return;
  _mobileSupport = await getApplicationSupportDirectory();
  _mobileDocuments = await getApplicationDocumentsDirectory();
}

Directory? mobileDataRoot() {
  final base = _mobileSupport;
  return base == null ? null : Directory('${base.path}${Platform.pathSeparator}InkBeat');
}

Directory mobileExportsDirectory() {
  final base = _mobileDocuments ?? _mobileSupport ?? Directory.systemTemp;
  return Directory('${base.path}${Platform.pathSeparator}InkBeat');
}

String? defaultVideosDirectory() => isMobilePlatform ? mobileExportsDirectory().path : videosDirectory();

String? defaultDocumentsDirectory() => isMobilePlatform ? mobileExportsDirectory().path : documentsDirectory();

String uniquePath(String directory, String baseName, String extension) {
  final sep = Platform.pathSeparator;
  var candidate = '$directory$sep$baseName.$extension';
  var i = 2;
  while (File(candidate).existsSync()) {
    candidate = '$directory$sep$baseName ($i).$extension';
    i++;
  }
  return candidate;
}

Future<String?> chooseSavePath({
  required String baseName,
  required String extension,
  required String label,
  String? initialDirectory,
}) async {
  if (isMobilePlatform) {
    final dir = mobileExportsDirectory();
    await dir.create(recursive: true);
    return uniquePath(dir.path, baseName, extension);
  }
  final location = await getSaveLocation(
    suggestedName: '$baseName.$extension',
    initialDirectory: initialDirectory,
    acceptedTypeGroups: <XTypeGroup>[XTypeGroup(label: label, extensions: <String>[extension])],
  );
  if (location == null) return null;
  var path = location.path;
  if (!path.toLowerCase().endsWith('.$extension')) path = '$path.$extension';
  return path;
}

Future<String?> chooseDirectory(String? initialDirectory) async {
  if (isMobilePlatform) {
    final dir = mobileExportsDirectory();
    await dir.create(recursive: true);
    return dir.path;
  }
  return getDirectoryPath(initialDirectory: initialDirectory);
}

Future<bool> shareFiles(List<String> paths, {String? text}) async {
  if (paths.isEmpty) return false;
  try {
    final result = await SharePlus.instance.share(ShareParams(files: <XFile>[for (final p in paths) XFile(p)], text: text));
    return result.status != ShareResultStatus.unavailable;
  } on Exception {
    return false;
  }
}

Future<void> deliverSavedFile(String path) async {
  if (!isMobilePlatform) return;
  await shareFiles(<String>[path]);
}

enum GallerySave { saved, denied, failed, unsupported }

Future<GallerySave> saveToGallery(String path, {bool image = false}) async {
  if (!isMobilePlatform) return GallerySave.unsupported;
  try {
    if (!await Gal.hasPermission(toAlbum: true)) {
      if (!await Gal.requestPermission(toAlbum: true)) return GallerySave.denied;
    }
    if (image) {
      await Gal.putImage(path, album: 'InkBeat');
    } else {
      await Gal.putVideo(path, album: 'InkBeat');
    }
    return GallerySave.saved;
  } on GalException catch (e) {
    return e.type == GalExceptionType.permissionDenied ? GallerySave.denied : GallerySave.failed;
  } on Exception {
    return GallerySave.failed;
  }
}

Future<void> openGallery() async {
  if (!isMobilePlatform) return;
  try {
    await Gal.open();
  } on Exception {
    return;
  }
}
