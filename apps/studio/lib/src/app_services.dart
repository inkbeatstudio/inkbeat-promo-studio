import 'dart:io';
import 'dart:isolate';

import 'package:project_core/project_core.dart';

import 'editor/editor_model.dart';
import 'media/waveform.dart';
import 'platform/platform_files.dart';
import 'render/scene_renderer.dart';
import 'settings.dart';
import 'update/updater.dart';

const String portableMarkerName = 'portable.txt';

Directory? portableDataRoot() {
  final exe = File(Platform.resolvedExecutable);
  final dir = exe.parent;
  if (!File('${dir.path}${Platform.pathSeparator}$portableMarkerName').existsSync()) return null;
  return Directory('${dir.path}${Platform.pathSeparator}userdata');
}

Directory defaultDataRoot() {
  final mobile = mobileDataRoot();
  if (mobile != null) return mobile;
  final portable = isMobilePlatform ? null : portableDataRoot();
  if (portable != null) return portable;
  final sep = Platform.pathSeparator;
  if (Platform.isWindows) {
    final base = Platform.environment['APPDATA'] ?? Platform.environment['LOCALAPPDATA'];
    if (base != null && base.isNotEmpty) return Directory('$base${sep}InkBeat');
  }
  final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
  return Directory('$home$sep.inkbeat');
}

Directory defaultProjectsRoot() => Directory('${defaultDataRoot().path}${Platform.pathSeparator}projects');

class AppServices {
  AppServices({
    required this.store,
    required this.analyzer,
    required this.imageValidator,
    required this.settings,
    this.fetchRelease,
    this.updater,
    this.portable = false,
  });

  factory AppServices.production() {
    final data = defaultDataRoot();
    final updater = Platform.isWindows ? Updater() : null;
    return AppServices(
      store: ProjectStore(Directory('${data.path}${Platform.pathSeparator}projects')),
      analyzer: (path) => Isolate.run(() => analyzeAudioFile(path)),
      imageValidator: (path) async {
        final image = await decodeImageFile(File(path), 256, 256);
        image.dispose();
      },
      settings: SettingsStore(File('${data.path}${Platform.pathSeparator}settings.json')),
      fetchRelease: updater?.fetchLatest,
      updater: updater,
      portable: !isMobilePlatform && portableDataRoot() != null,
    );
  }

  final ProjectStore store;
  final AudioAnalyzer analyzer;
  final ImageValidator imageValidator;
  final SettingsStore settings;
  final ReleaseFetcher? fetchRelease;
  final Updater? updater;
  final bool portable;
}
