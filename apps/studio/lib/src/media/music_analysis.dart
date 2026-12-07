import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:project_core/project_core.dart';

import 'waveform.dart';

File featureCacheFile(ProjectStore store, Project project, Asset audio) {
  final sep = Platform.pathSeparator;
  final name = audio.sha256 ?? audio.id;
  return File('${store.projectDir(project.id).path}${sep}cache$sep$name.ibf');
}

Future<void> writeFeatureCache(ProjectStore store, Project project, Asset audio, AudioFeatures features) async {
  final file = featureCacheFile(store, project, audio);
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsBytes(features.toBytes(), flush: true);
  if (await file.exists()) await file.delete();
  await tmp.rename(file.path);
}

Future<AudioFeatures?> readFeatureCache(ProjectStore store, Project project, Asset audio) async {
  final file = featureCacheFile(store, project, audio);
  if (!await file.exists()) return null;
  try {
    final Uint8List bytes = await file.readAsBytes();
    return AudioFeatures.fromBytes(bytes);
  } on FileSystemException {
    return null;
  }
}

bool needsAudioFeatures(Project project) => project.layers.any((l) => l is VisualizerLayer || l is RhythmLayer);

Future<AudioFeatures?> loadFeaturesForExport(ProjectStore store, Project project) async {
  if (!needsAudioFeatures(project)) return null;
  final track = project.audio;
  final asset = track == null ? null : project.assetById(track.assetId);
  if (asset == null) return null;
  final cached = await readFeatureCache(store, project, asset);
  if (cached != null) return cached;
  final path = store.assetFile(project, asset).path;
  final AudioFeatures? features;
  try {
    features = await Isolate.run(() => analyzeAudioFile(path).features);
  } catch (_) {
    return null;
  }
  if (features != null) {
    try {
      await writeFeatureCache(store, project, asset, features);
    } on FileSystemException {
      return features;
    }
  }
  return features;
}
