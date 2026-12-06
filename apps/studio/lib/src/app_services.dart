import 'dart:io';
import 'dart:isolate';

import 'package:project_core/project_core.dart';

import 'editor/editor_model.dart';
import 'media/waveform.dart';
import 'render/scene_renderer.dart';

Directory defaultProjectsRoot() {
  final sep = Platform.pathSeparator;
  if (Platform.isWindows) {
    final base = Platform.environment['APPDATA'] ?? Platform.environment['LOCALAPPDATA'];
    if (base != null && base.isNotEmpty) return Directory('$base${sep}InkBeat${sep}projects');
  }
  final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
  return Directory('$home$sep.inkbeat${sep}projects');
}

class AppServices {
  AppServices({required this.store, required this.analyzer, required this.imageValidator});

  factory AppServices.production() => AppServices(
        store: ProjectStore(defaultProjectsRoot()),
        analyzer: (path) => Isolate.run(() => analyzeAudioFile(path)),
        imageValidator: (path) async {
          final image = await decodeImageFile(File(path), 256, 256);
          image.dispose();
        },
      );

  final ProjectStore store;
  final AudioAnalyzer analyzer;
  final ImageValidator imageValidator;
}
