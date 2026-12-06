import 'dart:io';

String? documentsDirectory() => _knownFolder('Documents');

String? videosDirectory() => _knownFolder('Videos');

String? _knownFolder(String name) {
  if (!Platform.isWindows) return null;
  final home = Platform.environment['USERPROFILE'];
  if (home == null || home.isEmpty) return null;
  final dir = Directory('$home${Platform.pathSeparator}$name');
  return dir.existsSync() ? dir.path : null;
}
