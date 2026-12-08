import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:project_core/project_core.dart';

import '../media/music_analysis.dart';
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
const int maxLayers = 60;
const String tempoExtraKey = 'tempo';
const List<int> fragmentPresetsSeconds = <int>[15, 30, 60];
const int startStepUs = 10000;

class EditorModel extends ChangeNotifier {
  EditorModel({
    required this.store,
    required Project project,
    required this.analyzer,
    required this.imageValidator,
    this.saveDelay = const Duration(milliseconds: 600),
  })  : _project = project,
        _history = History<Project>(project);

  final ProjectStore store;
  final AudioAnalyzer analyzer;
  final ImageValidator imageValidator;
  final Duration saveDelay;

  Project _project;
  final History<Project> _history;
  String _hooksKey = '';
  List<HookCandidate> _hooks = const <HookCandidate>[];
  String? _selectedId;
  int _playheadUs = 0;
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
  bool get canUndo => _history.canUndo;
  bool get canRedo => _history.canRedo;
  int get playheadUs => _playheadUs;
  String? get selectedId => _selectedId != null && findLayer(_project, _selectedId!) != null ? _selectedId : null;
  Layer? get selectedLayer {
    final id = selectedId;
    return id == null ? null : findLayer(_project, id);
  }

  String get artistText => _project.artist;
  AudioFeatures? get features => _waveform?.features;

  TempoEstimate? get tempo => TempoEstimate.fromJson(_project.extra[tempoExtraKey]) ?? _waveform?.tempo;

  bool get tempoIsManual => TempoEstimate.fromJson(_project.extra[tempoExtraKey]) != null;

  List<int> get beatTimesInFragment {
    final t = tempo;
    if (t == null) return const <int>[];
    return <int>[for (final b in t.beatsBetween(startUs, startUs + fragmentUs)) b - startUs];
  }

  List<HookCandidate> get hooks {
    final f = features;
    if (f == null) return const <HookCandidate>[];
    final key = '${f.frames}|$fragmentUs|${tempo?.bpm}|${tempo?.offsetUs}';
    if (key != _hooksKey) {
      _hooksKey = key;
      _hooks = findHooks(f, fragmentUs, tempo: tempo);
    }
    return _hooks;
  }

  void setTempo(TempoEstimate t) {
    final bpm = t.bpm.clamp(40.0, 240.0);
    _apply(_project.withExtra(tempoExtraKey, t.copyWith(bpm: double.parse(bpm.toStringAsFixed(2)), manual: true).toJson()), group: 'tempo');
  }

  void scaleTempo(double factor) {
    final t = tempo;
    if (t != null) setTempo(t.copyWith(bpm: t.bpm * factor));
  }

  void nudgeBeatOffset(int deltaUs) {
    final t = tempo;
    if (t == null) return;
    final period = t.periodUs;
    var off = (t.offsetUs + deltaUs) % period;
    if (off < 0) off += period;
    setTempo(t.copyWith(offsetUs: off));
  }

  void resetTempo() {
    if (!tempoIsManual) return;
    _apply(_project.withExtra(tempoExtraKey, null));
  }

  void useHook(HookCandidate h) => setStartUs(h.startUs);

  String? get templateId {
    final v = _project.extra[templateExtraKey];
    return v is String ? v : null;
  }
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
        _cacheFeatures();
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
      p = stretchToDuration(p, fragment);
      if (titleText.trim().isEmpty) {
        p = _withTitle(p, _stripExtension(asset.originalName ?? ''));
      }
      _waveform = data;
      _audioProblem = null;
      _apply(_dropUnreferenced(p).withExtra(tempoExtraKey, null));
      _cacheFeatures();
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
      final layer = existing != null
          ? existing.copyWith(assetId: asset.id)
          : ImageLayer(
              id: coverLayerId,
              startUs: 0,
              endUs: withAsset.durationUs,
              z: _project.layers.any((l) => l is ShapeLayer && l.id == 'bg') ? 10 : 0,
              assetId: asset.id,
            );
      final layers = existing != null
          ? <Layer>[for (final l in withAsset.layers) l.id == coverLayerId ? layer : l]
          : <Layer>[...withAsset.layers, layer];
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
    var p = stretchToDuration(_project, d);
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
    _apply(_project.copyWith(audio: audio.copyWith(sourceStartUs: v)), group: 'start');
  }

  void setTitle(String text) {
    final t = text.length > maxTextLength ? text.substring(0, maxTextLength) : text;
    if (t == titleText) return;
    _apply(_withTitle(_project, t), group: 'title');
  }

  void setFit(ImageFit fit) {
    final l = coverLayer;
    if (l == null || l.fit == fit) return;
    _apply(replaceLayer(_project, l.copyWith(fit: fit)));
  }

  void _cacheFeatures() {
    final f = _waveform?.features;
    final a = audioAsset;
    if (f == null || a == null) return;
    unawaited(writeFeatureCache(store, _project, a, f).catchError((Object _) {}));
  }

  String addVisualizerLayer() {
    if (_project.layers.length >= maxLayers) return '';
    final id = uniqueLayerId(_project, 'visualizer');
    final layer = VisualizerLayer(
      id: id,
      startUs: 0,
      endUs: _project.durationUs,
      z: nextZ(_project),
      transform: const Transform2D(y: AnimatedValue(0.62)),
    );
    _apply(addLayer(_project, layer));
    _selectedId = id;
    _notify();
    return id;
  }

  void updateSelectedVisualizer(VisualizerLayer Function(VisualizerLayer v) change, {String? group}) {
    final l = selectedLayer;
    if (l is VisualizerLayer) edit((p) => replaceLayer(p, change(l)), group: group);
  }

  void setSelectedMask(ImageMask mask) {
    final l = selectedLayer;
    if (l is ImageLayer && l.mask != mask) edit((p) => replaceLayer(p, l.copyWith(mask: mask)));
  }

  void select(String? id) {
    if (id == _selectedId) return;
    _selectedId = id;
    _notify();
  }

  void seek(int us) {
    final int limit = math.max(0, _project.durationUs - minLayerDurationUs(_project));
    final int v = us.clamp(0, limit);
    if (v == _playheadUs) return;
    _playheadUs = v;
    _notify();
  }

  void undo() {
    final p = _history.undo();
    if (p == null) return;
    _project = p;
    _scheduleSave();
    _notify();
  }

  void redo() {
    final p = _history.redo();
    if (p == null) return;
    _project = p;
    _scheduleSave();
    _notify();
  }

  void endGroup() => _history.endGroup();

  bool edit(Project Function(Project p) change, {String? group}) {
    try {
      final next = change(_project);
      if (identical(next, _project)) return false;
      if (next.validate().isNotEmpty) return false;
      _apply(next, group: group);
      return true;
    } on TimelineException {
      return false;
    }
  }

  void setArtist(String text) {
    final t = text.length > maxTextLength ? text.substring(0, maxTextLength) : text;
    if (t == _project.artist) return;
    final layers = <Layer>[
      for (final l in _project.layers)
        if (l is TextLayer && l.id == artistLayerId) l.copyWith(text: t) else l,
    ];
    _apply(_project.copyWith(artist: t, layers: layers), group: 'artist');
  }

  void applyTemplateById(String id, {String label = ''}) {
    final t = templateById(id);
    if (t == null) return;
    _apply(applyTemplate(_project, t, label: label));
    _selectedId = null;
    _notify();
  }

  String addTextLayer(String text) {
    if (_project.layers.length >= maxLayers) return '';
    final id = uniqueLayerId(_project, 'text');
    final int limit = math.max(0, _project.durationUs - minLayerDurationUs(_project));
    final int start = _playheadUs.clamp(0, limit);
    final end = math.min(_project.durationUs, start + 3 * microsPerSecond);
    final layer = TextLayer(
      id: id,
      startUs: start,
      endUs: math.max(end, start + minLayerDurationUs(_project)),
      z: nextZ(_project),
      text: text,
      transform: const Transform2D(),
    );
    _apply(addLayer(_project, layer));
    _selectedId = id;
    _notify();
    return id;
  }

  String addShapeLayer() {
    if (_project.layers.length >= maxLayers) return '';
    final id = uniqueLayerId(_project, 'shape');
    final layer = ShapeLayer(
      id: id,
      startUs: 0,
      endUs: _project.durationUs,
      z: nextZ(_project),
      width: 0.8,
      height: 0.2,
      radius: 0.1,
      color: 0xCC101216,
    );
    _apply(addLayer(_project, layer));
    _selectedId = id;
    _notify();
    return id;
  }

  Future<ImportOutcome> addImageLayer(String path) async {
    if (_project.layers.length >= maxLayers) return const ImportOutcome.failed(ImportProblem.unreadable);
    _importing = true;
    _notify();
    try {
      try {
        await imageValidator(path);
      } catch (e) {
        return ImportOutcome.failed(ImportProblem.unreadable, '$e');
      }
      final (withAsset, asset) = await store.importAsset(_project, File(path), AssetType.image);
      final id = uniqueLayerId(withAsset, 'image');
      final layer = ImageLayer(
        id: id,
        startUs: 0,
        endUs: withAsset.durationUs,
        z: nextZ(withAsset),
        assetId: asset.id,
        fit: ImageFit.contain,
        transform: const Transform2D(scale: AnimatedValue(0.6)),
      );
      _apply(addLayer(withAsset, layer));
      _selectedId = id;
      return const ImportOutcome.ok();
    } finally {
      _importing = false;
      _notify();
    }
  }

  void deleteSelected() {
    final id = selectedId;
    if (id == null) return;
    _apply(_dropUnreferenced(removeLayer(_project, id)));
    _selectedId = null;
    _notify();
  }

  void duplicateSelected() {
    final id = selectedId;
    if (id == null || _project.layers.length >= maxLayers) return;
    final newId = uniqueLayerId(_project, id);
    if (edit((p) => duplicateLayer(p, id, newId: newId))) select(newId);
  }

  bool splitSelectedAtPlayhead() {
    final id = selectedId;
    if (id == null || _project.layers.length >= maxLayers) return false;
    return edit((p) => splitLayer(p, id, _playheadUs));
  }

  void moveSelectedInStack(int direction) {
    final id = selectedId;
    if (id != null) edit((p) => moveLayerInStack(p, id, direction));
  }

  void setSelectedProperty(AnimProperty prop, double value, {String? group}) {
    final id = selectedId;
    if (id != null) edit((p) => setLayerProperty(p, id, prop, _playheadUs, value), group: group);
  }

  void toggleSelectedKey(AnimProperty prop) {
    final id = selectedId;
    if (id != null) edit((p) => toggleKeyframe(p, id, prop, _playheadUs));
  }

  void clearSelectedAnimation(AnimProperty prop) {
    final id = selectedId;
    if (id != null) edit((p) => clearAnimation(p, id, prop, _playheadUs));
  }

  void setSelectedKeyEasing(Easing easing) {
    final id = selectedId;
    if (id != null) edit((p) => setKeyEasing(p, id, _playheadUs, easing));
  }

  void updateSelectedText(String text) {
    final l = selectedLayer;
    if (l is! TextLayer) return;
    final t = text.length > maxTextLength ? text.substring(0, maxTextLength) : text;
    if (l.id == titleLayerId) {
      setTitle(t);
      return;
    }
    if (l.id == artistLayerId) {
      setArtist(t);
      return;
    }
    edit((p) => replaceLayer(p, l.copyWith(text: t)), group: 'text-${l.id}');
  }

  void updateSelectedStyle(TextAppearance Function(TextAppearance s) change, {String? group}) {
    final l = selectedLayer;
    if (l is TextLayer) edit((p) => replaceLayer(p, l.copyWith(style: change(l.style))), group: group);
    if (l is LyricsLayer) edit((p) => replaceLayer(p, l.copyWith(style: change(l.style))), group: group);
  }

  int get songPlayheadUs => startUs + _playheadUs;

  int? _syncIndex;

  int? get lyricsSyncIndex {
    final l = selectedLayer;
    if (l is! LyricsLayer || _syncIndex == null || _syncIndex! >= l.lines.length) return null;
    return _syncIndex;
  }

  void startLyricsSync() {
    final l = selectedLayer;
    if (l is! LyricsLayer || l.lines.isEmpty) return;
    _syncIndex = 0;
    _notify();
  }

  void stopLyricsSync() {
    if (_syncIndex == null) return;
    _syncIndex = null;
    endGroup();
    _notify();
  }

  void stampNextLyric() {
    final i = lyricsSyncIndex;
    if (i == null) return;
    stampSelectedLyric(i);
    final l = selectedLayer;
    _syncIndex = l is LyricsLayer && i + 1 < l.lines.length ? i + 1 : null;
    if (_syncIndex == null) endGroup();
    _notify();
  }

  List<LyricLine> _timedForFragment(List<LyricLine> lines) {
    if (lines.isEmpty || lines.every((l) => l.timed)) return lines;
    if (lines.any((l) => l.timed)) return lines;
    return distributeLines(lines, startUs, startUs + fragmentUs);
  }

  String addLyricsLayer(List<LyricLine> lines) {
    if (_project.layers.length >= maxLayers) return '';
    final id = uniqueLayerId(_project, 'lyrics');
    final layer = LyricsLayer(
      id: id,
      startUs: 0,
      endUs: _project.durationUs,
      z: nextZ(_project),
      lines: List<LyricLine>.unmodifiable(_timedForFragment(lines)),
    );
    _apply(addLayer(_project, layer));
    _selectedId = id;
    _notify();
    return id;
  }

  void updateSelectedLyrics(LyricsLayer Function(LyricsLayer l) change, {String? group}) {
    final l = selectedLayer;
    if (l is LyricsLayer) edit((p) => replaceLayer(p, change(l)), group: group);
  }

  void setSelectedLyricsText(String text) {
    final l = selectedLayer;
    if (l is! LyricsLayer) return;
    final rows = parseTxt(text);
    final next = <LyricLine>[
      for (var i = 0; i < rows.length; i++)
        if (i < l.lines.length && l.lines[i].timed)
          LyricLine(l.lines[i].startUs, l.lines[i].endUs, rows[i].text, rows[i].text == l.lines[i].text ? l.lines[i].words : const <LyricWord>[])
        else
          rows[i],
    ];
    updateSelectedLyrics((x) => x.copyWith(lines: List<LyricLine>.unmodifiable(next)), group: 'lyrics-text-${l.id}');
  }

  void replaceSelectedLyrics(List<LyricLine> lines) {
    final l = selectedLayer;
    if (l is LyricsLayer) {
      updateSelectedLyrics((x) => x.copyWith(lines: List<LyricLine>.unmodifiable(_timedForFragment(lines))));
    } else {
      addLyricsLayer(lines);
    }
  }

  void distributeSelectedLyrics() {
    final l = selectedLayer;
    if (l is! LyricsLayer || l.lines.isEmpty) return;
    updateSelectedLyrics((x) => x.copyWith(lines: List<LyricLine>.unmodifiable(distributeLines(x.lines, startUs, startUs + fragmentUs))));
  }

  void stampSelectedLyric(int index) {
    final l = selectedLayer;
    if (l is! LyricsLayer) return;
    updateSelectedLyrics((x) => x.copyWith(lines: List<LyricLine>.unmodifiable(stampLine(x.lines, index, songPlayheadUs))),
        group: 'lyrics-sync-${l.id}');
  }

  String exportSelectedLyrics(LyricsFormat format) {
    final l = selectedLayer;
    if (l is! LyricsLayer) return '';
    return switch (format) {
      LyricsFormat.lrc => toLrc(l.lines, title: titleText, artist: _project.artist),
      LyricsFormat.srt => toSrt(l.lines),
      LyricsFormat.vtt => toVtt(l.lines),
      LyricsFormat.txt => l.lines.map((x) => x.text).join('\n'),
    };
  }

  String addEffectLayer(EffectKind kind) {
    if (_project.layers.length >= maxLayers) return '';
    final id = uniqueLayerId(_project, kind.name);
    final layer = EffectLayer(
      id: id,
      startUs: 0,
      endUs: _project.durationUs,
      z: nextZ(_project),
      kind: kind,
      color: switch (kind) {
        EffectKind.lightLeak => 0xFFFF9A5A,
        EffectKind.fog => 0xFFD8DCE3,
        _ => 0xFFFFFFFF,
      },
      intensity: kind == EffectKind.vignette ? 0.6 : 0.5,
      seed: _project.layers.length + 1,
    );
    _apply(addLayer(_project, layer));
    _selectedId = id;
    _notify();
    return id;
  }

  String addRhythmLayer(RhythmGame game) {
    if (_project.layers.length >= maxLayers) return '';
    final id = uniqueLayerId(_project, game.name);
    final layer = RhythmLayer(
      id: id,
      startUs: 0,
      endUs: _project.durationUs,
      z: nextZ(_project),
      game: game,
      transform: const Transform2D(y: AnimatedValue(0.55)),
    );
    _apply(addLayer(_project, layer));
    _selectedId = id;
    _notify();
    return id;
  }

  void updateSelectedRhythm(RhythmLayer Function(RhythmLayer r) change, {String? group}) {
    final l = selectedLayer;
    if (l is! RhythmLayer) return;
    var next = change(l);
    if (next.recorded && (next.game != l.game || next.lanes != l.lanes || next.sensitivity != l.sensitivity)) {
      next = next.copyWith(taps: const <RhythmTap>[]);
    }
    edit((p) => replaceLayer(p, next), group: group);
  }

  void setRhythmTaps(String layerId, List<RhythmTap> taps) {
    final l = findLayer(_project, layerId);
    if (l is RhythmLayer) edit((p) => replaceLayer(p, l.copyWith(taps: taps)));
  }

  void applyBrand(BrandKit kit) => edit((p) => applyBrandKit(p, kit));

  void updateSelectedEffect(EffectLayer Function(EffectLayer e) change, {String? group}) {
    final l = selectedLayer;
    if (l is EffectLayer) edit((p) => replaceLayer(p, change(l)), group: group);
  }

  void setSelectedBlur(double blur, {String? group}) {
    final l = selectedLayer;
    if (l is ImageLayer) edit((p) => replaceLayer(p, l.copyWith(blur: blur.clamp(0.0, 1.0))), group: group);
  }

  void applyKenBurns({required bool zoomIn}) {
    final l = selectedLayer;
    if (l is! ImageLayer) return;
    final d = l.durationUs;
    final from = zoomIn ? 1.0 : 1.15;
    final to = zoomIn ? 1.15 : 1.0;
    final s0 = l.transform.scale.value;
    final scale = AnimatedValue(s0 * to, <Keyframe>[Keyframe(0, s0 * from, easing: Easing.linear), Keyframe(d, s0 * to)]);
    final x0 = l.transform.x.value;
    final x = AnimatedValue(x0, <Keyframe>[Keyframe(0, x0 - 0.015, easing: Easing.linear), Keyframe(d, x0 + 0.015)]);
    edit((p) => replaceLayer(p, l.copyWith(transform: l.transform.withProperty(AnimProperty.scale, scale).withProperty(AnimProperty.x, x))));
  }

  void updateSelectedShape(ShapeLayer Function(ShapeLayer s) change, {String? group}) {
    final l = selectedLayer;
    if (l is ShapeLayer) edit((p) => replaceLayer(p, change(l)), group: group);
  }

  void setSelectedFit(ImageFit fit) {
    final l = selectedLayer;
    if (l is ImageLayer && l.fit != fit) edit((p) => replaceLayer(p, l.copyWith(fit: fit)));
  }

  void moveLayerTo(String id, int startUs) => edit((p) => moveLayer(p, id, startUs), group: 'move-$id');

  void trimLayerStartTo(String id, int startUs) => edit((p) => trimLayerStart(p, id, startUs), group: 'trim-$id');

  void trimLayerEndTo(String id, int endUs) => edit((p) => trimLayerEnd(p, id, endUs), group: 'trim-$id');

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await _save();
  }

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

  void _apply(Project p, {String? group}) {
    _project = p;
    _history.push(p, group: group);
    final maxPlayhead = math.max(0, p.durationUs - minLayerDurationUs(p));
    if (_playheadUs > maxPlayhead) _playheadUs = maxPlayhead;
    _notify();
    _scheduleSave();
  }

  void _scheduleSave() {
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
        if (identical(_history.current, snapshot)) _history.replaceCurrent(saved);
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
