import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:project_core/project_core.dart';

import '../media/waveform.dart';

typedef AudioAnalyzer = Future<WaveformData> Function(String path);
typedef ImageValidator = Future<void> Function(String path);

enum SaveState { saved, saving, failed }

enum ImportProblem { tooShort, unreadable, missing }

class ImportOutcome {
  const ImportOutcome.ok() : problem = null, detail = null;
  const ImportOutcome.failed(this.problem, [this.detail]);

  final ImportProblem? problem;
  final String? detail;

  bool get isOk => problem == null;
}

const String coverLayerId = 'cover';
const String titleLayerId = 'title';
const List<int> fragmentPresetsSeconds = <int>[15, 30, 60];
const int startStepUs = 10000;

class EditorModel extends ChangeNotifier {
  EditorModel({
    required this.store,
    required Project project,
    required this.analyzer,
    required this.imageValidator,
    this.saveDelay = const Duration(milliseconds: 600),
  }) : _project = project;

  final ProjectStore store;
  final AudioAnalyzer analyzer;
  final ImageValidator imageValidator;
  final Duration saveDelay;

  Project _project;
  WaveformData? _waveform;
  bool _analyzing = false;
  bool _importing = false;
  ImportProblem? _audioProblem;
  SaveState _saveState = SaveState.saved;
  Timer? _saveTimer;
  Future<void>? _saveInFlight;
  bool _saveAgain = false;
  bool _disposed = false;

  Project get project => _project;
  WaveformData? get waveform => _waveform;
  bool get analyzing => _analyzing;
  bool get importing => _importing;
  ImportProblem? get audioProblem => _audioProblem;
  SaveState get saveState => _saveState;

  Asset? get audioAsset {
    final a = _project.audio;
    return a == null ? null : _project.assetById(a.assetId);
  }

  ImageLayer? get coverLayer => _project.layers.whereType<ImageLayer>().where((l) => l.id == coverLayerId).firstOrNull;

  Asset? get coverAsset {
    final l = coverLayer;
    return l == null ? null : _project.assetById(l.assetId);
  }

  String get titleText =>
      _project.layers.whereType<TextLayer>().where((l) => l.id == titleLayerId).firstOrNull?.text ?? _project.title;

  int get songDurationUs => _waveform?.durationUs ?? 0;
  int get startUs => _project.audio?.sourceStartUs ?? 0;
  int get fragmentUs => _project.durationUs;
  int get maxStartUs => math.max(0, songDurationUs - fragmentUs);

  bool get canExport => _project.audio != null && _waveform != null && !_analyzing && !_importing;

  bool presetAvailable(int seconds) => songDurationUs >= seconds * microsPerSecond || seconds == fragmentPresetsSeconds.first;

  String? get audioPath {
    final a = audioAsset;
    return a == null ? null : store.assetFile(_project, a).path;
  }

  String? get coverPath {
    final a = coverAsset;
    return a == null ? null : store.assetFile(_project, a).path;
  }

  Future<void> loadWaveform() async {
    final path = audioPath;
    if (path == null) return;
    _analyzing = true;
    _audioProblem = null;
    _notify();
    try {
      if (!await File(path).exists()) {
        _audioProblem = ImportProblem.missing;
      } else {
        _waveform = await analyzer(path);
      }
    } on AudioTooShort {
      _audioProblem = ImportProblem.tooShort;
    } catch (_) {
      _audioProblem = ImportProblem.unreadable;
    } finally {
      _analyzing = false;
      _notify();
    }
  }

  Future<ImportOutcome> importAudio(String path) async {
    _importing = true;
    _notify();
    try {
      final WaveformData data;
      try {
        data = await analyzer(path);
      } on AudioTooShort catch (e) {
        return ImportOutcome.failed(ImportProblem.tooShort, formatTimecode(e.durationUs));
      } catch (e) {
        return ImportOutcome.failed(ImportProblem.unreadable, '$e');
      }
      final (withAsset, asset) = await store.importAsset(_project, File(path), AssetType.audio);
      final fragment = math.min(30 * microsPerSecond, data.durationUs);
      var p = withAsset.copyWith(audio: AudioTrack(assetId: asset.id, sourceStartUs: 0));
      p = _withDuration(p, fragment);
      if (titleText.trim().isEmpty) {
        p = _withTitle(p, _stripExtension(asset.originalName ?? ''));
      }
      _waveform = data;
      _audioProblem = null;
      _apply(_dropUnreferenced(p));
      return const ImportOutcome.ok();
    } finally {
      _importing = false;
      _notify();
    }
  }

  Future<ImportOutcome> importCover(String path) async {
    _importing = true;
    _notify();
    try {
      try {
        await imageValidator(path);
      } catch (e) {
        return ImportOutcome.failed(ImportProblem.unreadable, '$e');
      }
      final (withAsset, asset) = await store.importAsset(_project, File(path), AssetType.image);
      final existing = coverLayer;
      final layer = ImageLayer(
        id: coverLayerId,
        startUs: 0,
        endUs: withAsset.durationUs,
        z: 0,
        assetId: asset.id,
        fit: existing?.fit ?? ImageFit.cover,
      );
      final layers = <Layer>[
        for (final l in withAsset.layers)
          if (l.id != coverLayerId) l,
        layer,
      ];
      _apply(_dropUnreferenced(withAsset.copyWith(layers: layers)));
      return const ImportOutcome.ok();
    } finally {
      _importing = false;
      _notify();
    }
  }

  void setFragmentSeconds(int seconds) {
    if (_project.audio == null || songDurationUs <= 0) return;
    final d = math.min(seconds * microsPerSecond, songDurationUs);
    var p = _withDuration(_project, d);
    final start = math.min(startUs, math.max(0, songDurationUs - d));
    p = p.copyWith(audio: p.audio!.copyWith(sourceStartUs: start));
    _apply(p);
  }

  void setStartUs(int us) {
    final audio = _project.audio;
    if (audio == null) return;
    var v = math.min(math.max(us, 0), maxStartUs);
    v -= v % startStepUs;
    if (v == audio.sourceStartUs) return;
    _apply(_project.copyWith(audio: audio.copyWith(sourceStartUs: v)));
  }

  void setTitle(String text) {
    final t = text.length > maxTextLength ? text.substring(0, maxTextLength) : text;
    if (t == titleText) return;
    _apply(_withTitle(_project, t));
  }

  void setFit(ImageFit fit) {
    final l = coverLayer;
    if (l == null || l.fit == fit) return;
    _apply(_project.copyWith(layers: <Layer>[for (final x in _project.layers) x.id == coverLayerId ? l.copyWith(fit: fit) : x]));
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await _save();
  }

  Project _withDuration(Project p, int durationUs) => p.copyWith(
        durationUs: durationUs,
        layers: <Layer>[
          for (final l in p.layers)
            switch (l) {
              final ImageLayer i => i.copyWith(startUs: 0, endUs: durationUs),
              final TextLayer t => t.copyWith(startUs: 0, endUs: durationUs),
              final UnknownLayer u => u,
            },
        ],
      );

  Project _withTitle(Project p, String text) {
    final hasLayer = p.layers.any((l) => l.id == titleLayerId && l is TextLayer);
    final layers = hasLayer
        ? <Layer>[
            for (final l in p.layers)
              if (l.id == titleLayerId && l is TextLayer) l.copyWith(text: text) else l,
          ]
        : <Layer>[
            ...p.layers,
            TextLayer(id: titleLayerId, startUs: 0, endUs: p.durationUs, z: 10, text: text),
          ];
    return p.copyWith(title: text, layers: layers);
  }

  Project _dropUnreferenced(Project p) {
    final used = <String>{
      if (p.audio != null) p.audio!.assetId,
      for (final l in p.layers.whereType<ImageLayer>()) l.assetId,
    };
    return p.copyWith(assets: p.assets.where((a) => used.contains(a.id)).toList());
  }

  static String _stripExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  void _apply(Project p) {
    _project = p;
    _notify();
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, () {
      _saveTimer = null;
      unawaited(_save());
    });
  }

  Future<void> _save() {
    final running = _saveInFlight;
    if (running != null) {
      _saveAgain = true;
      return running;
    }
    final run = _runSaves();
    _saveInFlight = run;
    return run;
  }

  Future<void> _runSaves() async {
    try {
      do {
        _saveAgain = false;
        await _saveOnce();
      } while (_saveAgain);
    } finally {
      _saveInFlight = null;
    }
  }

  Future<void> _saveOnce() async {
    final snapshot = _project;
    _saveState = SaveState.saving;
    _notify();
    try {
      final saved = await store.save(snapshot);
      if (identical(_project, snapshot)) {
        _project = saved;
      } else {
        _saveAgain = true;
      }
      _saveState = _saveAgain ? SaveState.saving : SaveState.saved;
    } catch (_) {
      _saveState = SaveState.failed;
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    super.dispose();
  }
}
