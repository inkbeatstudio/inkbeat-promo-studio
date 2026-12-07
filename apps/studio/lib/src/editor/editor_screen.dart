import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:project_core/project_core.dart' hide Easing, TextBox;

import '../export/exporter.dart';
import '../media/native_media.dart';
import '../platform/platform_files.dart';
import '../promo/campaign_screen.dart';
import '../promo/promo_screen.dart';
import '../render/scene_renderer.dart';
import '../settings.dart';
import '../strings.dart';
import '../theme.dart';
import 'editor_model.dart';
import 'export_dialog.dart';
import 'layer_panel.dart';
import 'preview_player.dart';
import 'template_gallery.dart';
import 'timeline_view.dart';
import 'waveform_view.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({
    super.key,
    required this.model,
    this.brandKit = const BrandKit(),
    this.previewQuality = PreviewQuality.auto,
  });

  final EditorModel model;
  final BrandKit brandKit;
  final PreviewQuality previewQuality;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with SingleTickerProviderStateMixin {
  final PreviewPlayer _player = PreviewPlayer();
  final TextEditingController _title = TextEditingController();
  final TextEditingController _artist = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _artistFocus = FocusNode();
  final FocusNode _keys = FocusNode(debugLabel: 'editorKeys');
  late final Ticker _ticker;
  SceneImages _images = SceneImages(<String, ui.Image>{});
  SceneAudio? _sceneAudio;
  String? _imagesKey;
  ExportPreset _preset = ExportPreset.vertical1080;
  bool _playing = false;
  bool _preparingPlayback = false;
  String _fragmentKey = '';
  double _pps = 60;
  bool _zoomTouched = false;
  bool _autoSaver = false;
  final _CostMeter _paintCost = _CostMeter();
  final _CostMeter _frameCost = _CostMeter();

  EditorModel get model => widget.model;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _title.text = model.titleText;
    _artist.text = model.artistText;
    _fragmentKey = _currentFragmentKey();
    model.addListener(_onModel);
    model.loadWaveform();
    _reloadImages();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  @override
  void dispose() {
    model.removeListener(_onModel);
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _ticker.dispose();
    _player.dispose();
    _title.dispose();
    _artist.dispose();
    _titleFocus.dispose();
    _artistFocus.dispose();
    _keys.dispose();
    _images.dispose();
    super.dispose();
  }

  String _currentFragmentKey() => '${model.audioPath}|${model.startUs}|${model.fragmentUs}';

  void _syncFields() {
    if (!_titleFocus.hasFocus && _title.text != model.titleText) _title.text = model.titleText;
    if (!_artistFocus.hasFocus && _artist.text != model.artistText) _artist.text = model.artistText;
  }

  SceneAudio? get _audio {
    final f = model.features;
    if (f == null) return null;
    final tempo = model.tempo;
    final cur = _sceneAudio;
    if (cur == null || cur.features != f || cur.tempo?.bpm != tempo?.bpm || cur.tempo?.offsetUs != tempo?.offsetUs) {
      _sceneAudio = SceneAudio(f, tempo: tempo);
    }
    return _sceneAudio;
  }

  void _onModel() {
    final key = _currentFragmentKey();
    if (key != _fragmentKey) {
      _fragmentKey = key;
      _stopPlayback();
    }
    _syncFields();
    _reloadImages();
    if (mounted) setState(() {});
  }

  bool get _saver =>
      widget.previewQuality == PreviewQuality.saver || (widget.previewQuality == PreviewQuality.auto && _autoSaver);

  bool get _compact => MediaQuery.sizeOf(context).width < 600;

  void _onTimings(List<ui.FrameTiming> timings) {
    if (!_watchCost) return;
    for (final t in timings) {
      if (_frameCost.add(t.rasterDuration.inMicroseconds + t.buildDuration.inMicroseconds) > 26000) _enableSaver();
    }
  }

  void _onPaintCost(int micros) {
    if (_watchCost && _paintCost.add(micros) > 14000) _enableSaver();
  }

  bool get _watchCost => _playing && widget.previewQuality == PreviewQuality.auto && !_autoSaver;

  void _enableSaver() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _autoSaver) return;
      setState(() => _autoSaver = true);
      _reloadImages();
    });
  }

  String _imageKey() {
    final ids = <String>{
      for (final l in model.project.layers.whereType<ImageLayer>()) l.assetId,
    }.toList()
      ..sort();
    return '${_saver ? 's' : 'q'}|${ids.join('|')}';
  }

  Future<void> _reloadImages() async {
    final key = _imageKey();
    if (key == _imagesKey) return;
    _imagesKey = key;
    final project = model.project;
    try {
      final images = await loadSceneImages(project, model.store, maxWidth: _saver ? 360 : 540, maxHeight: _saver ? 640 : 960);
      if (!mounted || _imagesKey != key) {
        images.dispose();
        return;
      }
      final old = _images;
      setState(() => _images = images);
      old.dispose();
    } catch (_) {
      if (mounted) _snack(S.of(context).coverUnreadable);
    }
  }

  void _tick(Duration _) {
    final pos = _player.positionUs;
    final playing = _player.isPlaying;
    if (pos != null) model.seek(pos);
    if (!playing) {
      _ticker.stop();
      setState(() => _playing = false);
    }
  }

  void _stopPlayback() {
    _player.stop();
    if (_ticker.isActive) _ticker.stop();
    _playing = false;
  }

  Future<void> _togglePlay() async {
    if (_playing) {
      setState(_stopPlayback);
      return;
    }
    final path = model.audioPath;
    final audio = model.project.audio;
    if (path == null || audio == null) return;
    setState(() => _preparingPlayback = true);
    var from = model.playheadUs;
    if (from >= model.fragmentUs - minLayerDurationUs(model.project)) from = 0;
    try {
      await _player.play(
        path: path,
        startUs: audio.sourceStartUs,
        durationUs: model.fragmentUs,
        gain: audio.gain,
        fromUs: from,
      );
      if (!mounted) return;
      model.seek(from);
      setState(() => _playing = true);
      if (!_ticker.isActive) _ticker.start();
    } on MediaException {
      if (mounted) _snack(S.of(context).playbackUnavailable);
    } finally {
      if (mounted) setState(() => _preparingPlayback = false);
    }
  }

  bool get _editingText {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_editingText) return KeyEventResult.ignored;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final k = e.logicalKey;
    if (ctrl && k == LogicalKeyboardKey.keyZ) {
      shift ? model.redo() : model.undo();
      return KeyEventResult.handled;
    }
    if (ctrl && k == LogicalKeyboardKey.keyY) {
      model.redo();
      return KeyEventResult.handled;
    }
    if (ctrl && k == LogicalKeyboardKey.keyD) {
      model.duplicateSelected();
      return KeyEventResult.handled;
    }
    if (e is KeyRepeatEvent) return KeyEventResult.ignored;
    if ((k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) && model.lyricsSyncIndex != null) {
      model.stampNextLyric();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.space) {
      unawaited(_togglePlay());
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.delete || k == LogicalKeyboardKey.backspace) {
      if (model.selectedId == null) return KeyEventResult.ignored;
      model.deleteSelected();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyS && !ctrl) {
      model.splitSelectedAtPlayhead();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape) {
      model.select(null);
      return KeyEventResult.handled;
    }
    final step = microsPerSecond ~/ (shift ? 1 : 30);
    if (k == LogicalKeyboardKey.arrowLeft) {
      model.seek(model.playheadUs - step);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowRight) {
      model.seek(model.playheadUs + step);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _seek(int us) {
    if (_playing) setState(_stopPlayback);
    model.seek(us);
  }

  void _openPromo() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PromoScreen(model: model)));
  }

  void _openCampaign() {
    if (model.project.audio == null) return;
    if (_playing) setState(_stopPlayback);
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CampaignScreen(model: model, brandKit: widget.brandKit)));
  }

  void _applyBrand() {
    model.applyBrand(widget.brandKit);
    _snack(S.of(context).brandApplied);
  }

  Future<void> _addImageLayer() async {
    final s = S.of(context);
    final file = await openFile(acceptedTypeGroups: <XTypeGroup>[imageTypeGroup(s.addImage)]);
    if (file == null || !mounted) return;
    final outcome = await model.addImageLayer(file.path);
    if (!mounted) return;
    if (!outcome.isOk) _snack(model.project.layers.length >= maxLayers ? s.layerLimit : s.coverUnreadable);
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _importAudio() async {
    final s = S.of(context);
    final file = await openFile(acceptedTypeGroups: <XTypeGroup>[audioTypeGroup(s.audio)]);
    if (file == null || !mounted) return;
    setState(_stopPlayback);
    final outcome = await model.importAudio(file.path);
    if (!mounted) return;
    if (!outcome.isOk) {
      _snack(outcome.problem == ImportProblem.tooShort ? s.audioTooShort(outcome.detail ?? '') : s.audioUnreadable);
      return;
    }
    _syncFields();
  }

  Future<void> _importCover() async {
    final s = S.of(context);
    final file = await openFile(acceptedTypeGroups: <XTypeGroup>[imageTypeGroup(s.cover)]);
    if (file == null || !mounted) return;
    final outcome = await model.importCover(file.path);
    if (!mounted) return;
    if (!outcome.isOk) _snack(s.coverUnreadable);
  }

  Future<void> _export({bool preferHardware = true}) async {
    final s = S.of(context);
    if (!model.canExport) return;
    setState(_stopPlayback);
    final base = sanitizeFileName(model.titleText.trim().isEmpty ? 'InkBeat' : model.titleText.trim());
    final path = await chooseSavePath(baseName: base, extension: 'mp4', label: 'MP4', initialDirectory: defaultVideosDirectory());
    if (path == null || !mounted) return;
    await model.flush();
    if (!mounted) return;
    final outcome = await runExportDialog(
      context,
      exporter: Exporter(model.store),
      project: model.project,
      outputPath: path,
      preset: _preset,
      preferHardware: preferHardware,
    );
    if (!mounted || outcome == null) return;
    switch (outcome) {
      case ExportSucceeded(:final result):
        await _showSuccess(result);
      case ExportWasCancelled():
        _snack(s.exportCancelled);
      case ExportError(:final message, :final usedHardware):
        final retry = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(s.exportFailed),
            content: SelectableText(message),
            actions: <Widget>[
              if (usedHardware)
                TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(s.retrySoftware)),
              FilledButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(s.close)),
            ],
          ),
        );
        if (retry == true && mounted) await _export(preferHardware: false);
    }
  }

  Future<void> _showSuccess(ExportResult r) async {
    final s = S.of(context);
    final secs = (r.elapsed.inMilliseconds / 1000).toStringAsFixed(1);
    final gallery = isMobilePlatform ? await saveToGallery(r.path) : GallerySave.unsupported;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.exportDone),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (isMobilePlatform)
              Text(switch (gallery) {
                GallerySave.saved => s.savedToGallery,
                GallerySave.denied => s.galleryDenied,
                _ => s.galleryFailed,
              })
            else
              SelectableText(r.path),
            const SizedBox(height: Space.s),
            Text(s.exportStats(secs, r.hardware)),
            if (r.clippedSamples > 0) ...<Widget>[const SizedBox(height: Space.s), Text(s.exportClipped)],
            if (r.audioEndedEarly) ...<Widget>[const SizedBox(height: Space.s), Text(s.exportAudioShort)],
          ],
        ),
        actions: <Widget>[
          if (isMobilePlatform) ...<Widget>[
            TextButton(onPressed: () => shareFiles(<String>[r.path]), child: Text(s.share)),
            if (gallery == GallerySave.saved) TextButton(onPressed: openGallery, child: Text(s.openGallery)),
          ] else
            TextButton(onPressed: () => showInFolder(r.path), child: Text(s.showInFolder)),
          FilledButton(key: const Key('exportDoneButton'), onPressed: () => Navigator.of(ctx).pop(), child: Text(s.done)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final title = model.titleText.trim().isEmpty ? s.untitled : model.titleText.trim();
    final narrow = MediaQuery.sizeOf(context).width < 820;
    final saveLabel = switch (model.saveState) {
      SaveState.saved => s.saved,
      SaveState.saving => s.saving,
      SaveState.failed => s.saveFailed,
    };

    final preview = _Preview(
      project: model.project,
      images: _images,
      audio: _audio,
      playheadUs: model.playheadUs,
      selectedId: model.selectedId,
      onSelect: (id) {
        model.select(id);
        _keys.requestFocus();
      },
      onMoveSelected: (x, y) {
        model.setSelectedProperty(AnimProperty.x, x, group: 'drag-x');
        model.setSelectedProperty(AnimProperty.y, y, group: 'drag-x');
      },
      onDragEnd: model.endGroup,
      selectionColor: c.accent,
      saver: _saver,
      onPaintCost: _onPaintCost,
    );
    final panel = <Widget>[
      _section(context, s.templates, _templateSection(context)),
      _section(context, s.audio, _audioSection(context)),
      _section(context, s.title, _titleSection(context)),
      _section(context, s.cover, _coverSection(context)),
      _section(context, s.layers, LayerPanel(model: model)),
      _section(context, s.export, _exportSection(context)),
    ];

    return Focus(
      focusNode: _keys,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: <Widget>[
            if (!narrow) ...<Widget>[
              IconButton(
                key: const Key('promoButton'),
                tooltip: s.promotion,
                onPressed: _openPromo,
                icon: const Icon(Icons.campaign_outlined),
              ),
              IconButton(
                key: const Key('campaignButton'),
                tooltip: s.campaign,
                onPressed: model.project.audio == null ? null : _openCampaign,
                icon: const Icon(Icons.video_library_outlined),
              ),
              IconButton(
                key: const Key('brandButton'),
                tooltip: s.applyBrandKit,
                onPressed: _applyBrand,
                icon: const Icon(Icons.palette_outlined),
              ),
            ],
            IconButton(
              key: const Key('undoButton'),
              tooltip: s.undo,
              onPressed: model.canUndo ? model.undo : null,
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              key: const Key('redoButton'),
              tooltip: s.redo,
              onPressed: model.canRedo ? model.redo : null,
              icon: const Icon(Icons.redo),
            ),
            if (narrow)
              PopupMenuButton<int>(
                key: const Key('editorMore'),
                tooltip: s.more,
                onSelected: (v) {
                  if (v == 0) {
                    _openPromo();
                  } else if (v == 1) {
                    _openCampaign();
                  } else {
                    _applyBrand();
                  }
                },
                itemBuilder: (_) => <PopupMenuEntry<int>>[
                  PopupMenuItem<int>(value: 0, child: Text(s.promotion)),
                  PopupMenuItem<int>(value: 1, enabled: model.project.audio != null, child: Text(s.campaign)),
                  PopupMenuItem<int>(value: 2, child: Text(s.applyBrandKit)),
                ],
              ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: narrow ? Space.s : Space.l),
              child: Center(
                child: _compact
                    ? Tooltip(
                        message: saveLabel,
                        child: Icon(
                          switch (model.saveState) {
                            SaveState.saved => Icons.cloud_done_outlined,
                            SaveState.saving => Icons.sync,
                            SaveState.failed => Icons.error_outline,
                          },
                          key: const Key('saveState'),
                          size: 20,
                          color: model.saveState == SaveState.failed ? c.danger : c.muted,
                        ),
                      )
                    : Text(
                        saveLabel,
                        key: const Key('saveState'),
                        style: t.labelLarge?.copyWith(color: model.saveState == SaveState.failed ? c.danger : c.muted),
                      ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 600) return _phoneLayout(context, preview, constraints);
              if (constraints.maxHeight < 520) return _landscapeLayout(context, preview, constraints);
              if (constraints.maxWidth >= 1100) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(Space.l),
                        child: Column(
                          children: <Widget>[
                            Expanded(child: preview),
                            const SizedBox(height: Space.m),
                            _transport(context),
                            const SizedBox(height: Space.m),
                            ConstrainedBox(
                              constraints: BoxConstraints(maxHeight: math.max(160.0, constraints.maxHeight * 0.36)),
                              child: SingleChildScrollView(child: _timelineCard(context)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 440,
                      child: ListView(key: const Key('editorScroll'), padding: const EdgeInsets.all(Space.l), children: panel),
                    ),
                  ],
                );
              }
              return ListView(
                key: const Key('editorScroll'),
                padding: const EdgeInsets.all(Space.l),
                children: <Widget>[
                  SizedBox(height: (constraints.maxHeight * 0.48).clamp(380.0, 620.0), child: preview),
                  const SizedBox(height: Space.m),
                  _transport(context),
                  const SizedBox(height: Space.m),
                  _timelineCard(context),
                  const SizedBox(height: Space.l),
                  ...panel,
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _tabbedPanels(BuildContext context) {
    final s = S.of(context);
    const pad = EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, Space.xl);
    return DefaultTabController(
      length: 5,
      child: Column(
        children: <Widget>[
          TabBar(
            key: const Key('editorTabs'),
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: <Widget>[
              Tab(text: s.tabEdit),
              Tab(text: s.tabLayer),
              Tab(text: s.tabMusic),
              Tab(text: s.tabLook),
              Tab(text: s.tabExport),
            ],
          ),
          Expanded(
            child: TabBarView(
              physics: const NeverScrollableScrollPhysics(),
              children: <Widget>[
                ListView(key: const Key('editorTab0'), padding: pad, children: <Widget>[_timelineCard(context)]),
                ListView(key: const Key('editorTab1'), padding: pad, children: <Widget>[_section(context, s.layers, LayerPanel(model: model))]),
                ListView(key: const Key('editorTab2'), padding: pad, children: <Widget>[
                  _section(context, s.audio, _audioSection(context)),
                  _section(context, s.title, _titleSection(context)),
                ]),
                ListView(key: const Key('editorTab3'), padding: pad, children: <Widget>[
                  _section(context, s.templates, _templateSection(context)),
                  _section(context, s.cover, _coverSection(context)),
                ]),
                ListView(key: const Key('editorTab4'), padding: pad, children: <Widget>[_section(context, s.export, _exportSection(context))]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _phoneLayout(BuildContext context, Widget preview, BoxConstraints constraints) {
    if (constraints.maxHeight < 420) return _tabbedPanels(context);
    final previewHeight = (constraints.maxHeight * 0.42).clamp(160.0, 480.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: previewHeight,
          child: Padding(padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, 0), child: preview),
        ),
        Padding(padding: const EdgeInsets.symmetric(vertical: Space.xs), child: _transport(context)),
        Expanded(child: _tabbedPanels(context)),
      ],
    );
  }

  Widget _landscapeLayout(BuildContext context, Widget preview, BoxConstraints constraints) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          flex: 4,
          child: Padding(
            padding: const EdgeInsets.all(Space.s),
            child: Column(
              children: <Widget>[
                Expanded(child: preview),
                _transport(context),
              ],
            ),
          ),
        ),
        Expanded(flex: 6, child: _tabbedPanels(context)),
      ],
    );
  }

  Widget _addButton({required Key key, required IconData icon, required String label, required VoidCallback? onPressed}) {
    if (_compact) {
      return IconButton.outlined(key: key, tooltip: label, onPressed: onPressed, icon: Icon(icon));
    }
    return OutlinedButton.icon(key: key, onPressed: onPressed, icon: Icon(icon), label: Text(label));
  }

  Widget _menuFace(IconData icon, String label, bool enabled) {
    if (_compact) {
      return IgnorePointer(child: IconButton.outlined(tooltip: label, onPressed: enabled ? () {} : null, icon: Icon(icon)));
    }
    return IgnorePointer(
      child: OutlinedButton.icon(onPressed: enabled ? () {} : null, icon: Icon(icon), label: Text(label)),
    );
  }

  Widget _timelineCard(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final atLimit = model.project.layers.length >= maxLayers;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.m),
        child: LayoutBuilder(builder: (context, constraints) {
          final timelineWidth = math.max(100.0, constraints.maxWidth - TimelineView.labelWidth - 24);
          final fit = timelineWidth / math.max(1.0, model.fragmentUs / microsPerSecond);
          final pps = _zoomTouched ? _pps : fit.clamp(4.0, 400.0);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: Space.s,
                runSpacing: Space.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(s.timeline, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  _addButton(
                    key: const Key('addTextLayer'),
                    onPressed: atLimit ? null : () => model.addTextLayer(s.newTextDefault),
                    icon: Icons.title,
                    label: s.addText,
                  ),
                  _addButton(
                    key: const Key('addShapeLayer'),
                    onPressed: atLimit ? null : model.addShapeLayer,
                    icon: Icons.crop_square,
                    label: s.addShape,
                  ),
                  _addButton(
                    key: const Key('addVisualizerLayer'),
                    onPressed: atLimit ? null : model.addVisualizerLayer,
                    icon: Icons.graphic_eq,
                    label: s.addVisualizer,
                  ),
                  _addButton(
                    key: const Key('addLyricsLayer'),
                    onPressed: atLimit ? null : () => model.addLyricsLayer(const <LyricLine>[]),
                    icon: Icons.lyrics_outlined,
                    label: s.addLyrics,
                  ),
                  PopupMenuButton<EffectKind>(
                    key: const Key('addEffectLayer'),
                    enabled: !atLimit,
                    tooltip: s.addEffect,
                    onSelected: model.addEffectLayer,
                    itemBuilder: (_) => <PopupMenuEntry<EffectKind>>[
                      for (final k in EffectKind.values)
                        PopupMenuItem<EffectKind>(key: Key('effect-${k.name}'), value: k, child: Text(s.effectName(k.name))),
                    ],
                    child: _menuFace(Icons.auto_awesome_outlined, s.addEffect, !atLimit),
                  ),
                  PopupMenuButton<RhythmGame>(
                    key: const Key('addRhythmLayer'),
                    enabled: !atLimit,
                    tooltip: s.addRhythm,
                    onSelected: model.addRhythmLayer,
                    itemBuilder: (_) => <PopupMenuEntry<RhythmGame>>[
                      for (final g in RhythmGame.values)
                        PopupMenuItem<RhythmGame>(key: Key('rhythm-${g.name}'), value: g, child: Text(s.rhythmGameName(g.name))),
                    ],
                    child: _menuFace(Icons.sports_esports_outlined, s.addRhythm, !atLimit),
                  ),
                  _addButton(
                    key: const Key('addImageLayer'),
                    onPressed: atLimit || model.importing ? null : _addImageLayer,
                    icon: Icons.add_photo_alternate_outlined,
                    label: s.addImage,
                  ),
                ],
              ),
              const SizedBox(height: Space.s),
              Row(
                children: <Widget>[
                  Icon(Icons.zoom_out, color: c.muted, size: 18),
                  Expanded(
                    child: Slider(
                      key: const Key('timelineZoom'),
                      value: pps.clamp(4.0, 400.0),
                      min: 4,
                      max: 400,
                      semanticFormatterCallback: (v) => '${s.zoom} ${v.round()}',
                      onChanged: (v) => setState(() {
                        _zoomTouched = true;
                        _pps = v;
                      }),
                    ),
                  ),
                  Icon(Icons.zoom_in, color: c.muted, size: 18),
                  TextButton(
                    onPressed: () => setState(() => _zoomTouched = false),
                    child: Text(s.zoomFit),
                  ),
                ],
              ),
              TimelineView(
                key: const Key('timeline'),
                project: model.project,
                selectedId: model.selectedId,
                playheadUs: model.playheadUs,
                pixelsPerSecond: pps,
                onSelect: (id) {
                  model.select(id);
                  _keys.requestFocus();
                },
                onSeek: _seek,
                onMove: model.moveLayerTo,
                onTrimStart: model.trimLayerStartTo,
                onTrimEnd: model.trimLayerEndTo,
                onDragEnd: model.endGroup,
                extraSnapTargets: model.beatTimesInFragment,
              ),
              const SizedBox(height: Space.xs),
              Text(isMobilePlatform ? s.timelineHintTouch : s.timelineHint, style: TextStyle(color: c.muted, fontSize: 12)),
            ],
          );
        }),
      ),
    );
  }

  Widget _templateSection(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(s.templatesHint, style: TextStyle(color: c.muted)),
        const SizedBox(height: Space.m),
        TemplateGallery(
          project: model.project,
          images: _images,
          audio: _audio,
          selectedId: model.templateId,
          label: s.teaserLabel,
          onApply: (id) => model.applyTemplateById(id, label: s.teaserLabel),
        ),
      ],
    );
  }

  Widget _section(BuildContext context, String title, Widget child) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.l),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: Space.m),
              child,
            ],
          ),
        ),
      ),
    );
  }

  Widget _transport(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final canPlay = model.project.audio != null && model.waveform != null && !_preparingPlayback;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.l,
      runSpacing: Space.s,
      children: <Widget>[
        IconButton(
          key: const Key('toStart'),
          tooltip: '0:00',
          onPressed: () => _seek(0),
          icon: const Icon(Icons.skip_previous),
        ),
        FilledButton.tonalIcon(
          key: const Key('playButton'),
          onPressed: canPlay ? _togglePlay : null,
          icon: _preparingPlayback
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_playing ? Icons.stop : Icons.play_arrow),
          label: Text(_playing ? s.pause : s.play),
        ),
        Text(
          '${formatTimecode(model.playheadUs)} / ${formatTimecode(model.fragmentUs)}',
          key: const Key('playheadTime'),
          style: TextStyle(color: c.muted, fontFeatures: const <ui.FontFeature>[ui.FontFeature.tabularFigures()]),
        ),
        if (widget.previewQuality == PreviewQuality.auto && _autoSaver)
          Tooltip(
            message: s.perfAutoHint,
            child: Icon(Icons.speed, key: const Key('saverActive'), size: 18, color: c.muted, semanticLabel: s.saverActive),
          ),
      ],
    );
  }

  Widget _audioSection(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final asset = model.audioAsset;
    final wf = model.waveform;
    final children = <Widget>[];
    if (model.importing || model.analyzing) {
      children.addAll(<Widget>[
        const LinearProgressIndicator(),
        const SizedBox(height: Space.s),
        Text(model.importing ? s.importing : s.analyzing, style: TextStyle(color: c.muted)),
        const SizedBox(height: Space.m),
      ]);
    }
    final problem = model.audioProblem;
    if (problem != null) {
      children.addAll(<Widget>[
        Text(
          switch (problem) {
            ImportProblem.tooShort => s.audioTooShort(formatTimecode(model.songDurationUs)),
            ImportProblem.unreadable => s.audioUnreadable,
            ImportProblem.missing => s.audioMissing,
          },
          style: TextStyle(color: c.danger),
        ),
        const SizedBox(height: Space.m),
      ]);
    }
    if (asset == null) {
      children.addAll(<Widget>[
        Text(s.audioHint, style: TextStyle(color: c.muted)),
        const SizedBox(height: Space.m),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            key: const Key('importAudio'),
            onPressed: model.importing ? null : _importAudio,
            icon: const Icon(Icons.audio_file_outlined),
            label: Text(s.importAudio),
          ),
        ),
      ]);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
    }
    children.addAll(<Widget>[
      Text(asset.originalName ?? asset.path, style: t.bodyLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
      if (wf != null) Text(s.songLength(formatTimecode(wf.durationUs, millis: false)), style: TextStyle(color: c.muted)),
      const SizedBox(height: Space.s),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          key: const Key('replaceAudio'),
          onPressed: model.importing ? null : _importAudio,
          icon: const Icon(Icons.swap_horiz),
          label: Text(s.replaceAudio),
        ),
      ),
    ]);
    if (wf != null) {
      final current = fragmentPresetsSeconds.where((sec) => sec * microsPerSecond == model.fragmentUs).toSet();
      children.addAll(<Widget>[
        const SizedBox(height: Space.l),
        Text(s.fragment, style: t.labelLarge),
        const SizedBox(height: Space.s),
        SegmentedButton<int>(
          key: const Key('fragmentPresets'),
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          segments: <ButtonSegment<int>>[
            for (final sec in fragmentPresetsSeconds)
              ButtonSegment<int>(value: sec, label: Text(s.seconds(sec)), enabled: model.presetAvailable(sec)),
          ],
          selected: current,
          onSelectionChanged: (v) {
            if (v.isNotEmpty) model.setFragmentSeconds(v.first);
          },
        ),
        const SizedBox(height: Space.m),
        WaveformView(
          data: wf,
          startUs: model.startUs,
          lengthUs: model.fragmentUs,
          playheadUs: _playing ? model.startUs + model.playheadUs : null,
          onSeekStart: model.setStartUs,
          barColor: c.muted,
          selectionColor: c.accent.withAlpha(56),
          playheadColor: c.accent,
          backgroundColor: c.raised,
          semanticLabel: s.fragment,
        ),
        if (model.maxStartUs > 0) ...<Widget>[
          const SizedBox(height: Space.s),
          Slider(
            key: const Key('startSlider'),
            value: model.startUs.toDouble().clamp(0, model.maxStartUs.toDouble()),
            max: model.maxStartUs.toDouble(),
            label: formatTimecode(model.startUs),
            semanticFormatterCallback: (v) => '${s.fragmentStart}: ${formatTimecode(v.round())}',
            onChanged: (v) => model.setStartUs(v.round()),
          ),
        ],
        Text(
          s.range(formatTimecode(model.startUs), formatTimecode(model.startUs + model.fragmentUs)),
          style: TextStyle(color: c.muted),
        ),
        ..._musicSection(context),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  List<Widget> _musicSection(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final tempo = model.tempo;
    final hooks = model.hooks;
    if (model.features == null) return const <Widget>[];
    return <Widget>[
      const SizedBox(height: Space.l),
      Text(s.tempo, style: t.labelLarge),
      const SizedBox(height: Space.xs),
      if (tempo == null)
        Text(s.tempoUnknown, style: TextStyle(color: c.muted))
      else ...<Widget>[
        Text(
          model.tempoIsManual ? s.tempoManual(tempo.bpm.toStringAsFixed(1)) : s.tempoAuto(tempo.bpm.toStringAsFixed(1), (tempo.confidence * 100).round()),
          key: const Key('tempoLabel'),
        ),
        Wrap(
          spacing: Space.xs,
          runSpacing: Space.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            TextButton(key: const Key('tempoHalf'), onPressed: () => model.scaleTempo(0.5), child: const Text('×½')),
            TextButton(key: const Key('tempoDouble'), onPressed: () => model.scaleTempo(2), child: const Text('×2')),
            IconButton(tooltip: s.tempoSlower, onPressed: () => model.setTempo(tempo.copyWith(bpm: tempo.bpm - 0.5)), icon: const Icon(Icons.remove)),
            IconButton(tooltip: s.tempoFaster, onPressed: () => model.setTempo(tempo.copyWith(bpm: tempo.bpm + 0.5)), icon: const Icon(Icons.add)),
            IconButton(tooltip: s.beatEarlier, onPressed: () => model.nudgeBeatOffset(-10000), icon: const Icon(Icons.keyboard_double_arrow_left)),
            IconButton(tooltip: s.beatLater, onPressed: () => model.nudgeBeatOffset(10000), icon: const Icon(Icons.keyboard_double_arrow_right)),
            if (model.tempoIsManual) TextButton(onPressed: model.resetTempo, child: Text(s.tempoReset)),
          ],
        ),
        Text(s.tempoHint, style: TextStyle(color: c.muted, fontSize: 12)),
      ],
      const SizedBox(height: Space.l),
      Text(s.bestFragments, style: t.labelLarge),
      const SizedBox(height: Space.xs),
      Text(s.bestFragmentsHint, style: TextStyle(color: c.muted, fontSize: 12)),
      const SizedBox(height: Space.s),
      Wrap(
        spacing: Space.s,
        runSpacing: Space.s,
        children: <Widget>[
          for (var i = 0; i < hooks.length; i++)
            ChoiceChip(
              key: Key('hook-$i'),
              selected: hooks[i].startUs == model.startUs,
              label: Text('${formatTimecode(hooks[i].startUs, millis: false)} · ${(hooks[i].score * 100).round()}%'),
              onSelected: (_) => model.useHook(hooks[i]),
            ),
        ],
      ),
    ];
  }

  Widget _coverSection(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final asset = model.coverAsset;
    final layer = model.coverLayer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (asset == null) Text(s.coverHint, style: TextStyle(color: c.muted)) else Text(asset.originalName ?? asset.path, maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: Space.m),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const Key('importCover'),
            onPressed: model.importing ? null : _importCover,
            icon: const Icon(Icons.image_outlined),
            label: Text(asset == null ? s.importCover : s.replaceCover),
          ),
        ),
        if (layer != null) ...<Widget>[
          const SizedBox(height: Space.m),
          SegmentedButton<ImageFit>(
            key: const Key('coverFit'),
            showSelectedIcon: false,
            segments: <ButtonSegment<ImageFit>>[
              ButtonSegment<ImageFit>(value: ImageFit.cover, label: Text(s.fitCover)),
              ButtonSegment<ImageFit>(value: ImageFit.contain, label: Text(s.fitContain)),
            ],
            selected: <ImageFit>{layer.fit},
            onSelectionChanged: (v) => model.setFit(v.first),
          ),
        ],
      ],
    );
  }

  Widget _titleSection(BuildContext context) {
    final s = S.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: const Key('titleField'),
          controller: _title,
          focusNode: _titleFocus,
          maxLength: maxTextLength,
          decoration: InputDecoration(labelText: s.title, hintText: s.titleHint),
          onChanged: model.setTitle,
        ),
        TextField(
          key: const Key('artistField'),
          controller: _artist,
          focusNode: _artistFocus,
          maxLength: maxTextLength,
          decoration: InputDecoration(labelText: s.artist, hintText: s.artistHint),
          onChanged: model.setArtist,
        ),
      ],
    );
  }

  Widget _exportSection(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SegmentedButton<ExportPreset>(
          key: const Key('exportPreset'),
          showSelectedIcon: false,
          segments: <ButtonSegment<ExportPreset>>[
            ButtonSegment<ExportPreset>(value: ExportPreset.vertical1080, label: Text(s.preset1080)),
            ButtonSegment<ExportPreset>(value: ExportPreset.vertical720, label: Text(s.preset720)),
          ],
          selected: <ExportPreset>{_preset},
          onSelectionChanged: (v) => setState(() => _preset = v.first),
        ),
        const SizedBox(height: Space.s),
        Text(s.presetHint, style: TextStyle(color: c.muted)),
        const SizedBox(height: Space.l),
        FilledButton.icon(
          key: const Key('exportButton'),
          onPressed: model.canExport ? _export : null,
          icon: const Icon(Icons.movie_creation_outlined),
          label: Text(s.exportVideo),
        ),
        if (!model.canExport && model.project.audio == null) ...<Widget>[
          const SizedBox(height: Space.s),
          Text(s.exportNeedsAudio, style: TextStyle(color: c.muted)),
        ],
      ],
    );
  }
}

class _Preview extends StatefulWidget {
  const _Preview({
    required this.project,
    required this.images,
    required this.audio,
    required this.playheadUs,
    required this.selectedId,
    required this.onSelect,
    required this.onMoveSelected,
    required this.onDragEnd,
    required this.selectionColor,
    this.saver = false,
    this.onPaintCost,
  });

  final Project project;
  final SceneImages images;
  final SceneAudio? audio;
  final int playheadUs;
  final String? selectedId;
  final ValueChanged<String?> onSelect;
  final void Function(double x, double y) onMoveSelected;
  final VoidCallback onDragEnd;
  final Color selectionColor;
  final bool saver;
  final ValueChanged<int>? onPaintCost;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  Offset? _dragStart;
  double _startX = 0;
  double _startY = 0;

  @override
  Widget build(BuildContext context) {
    final frame = widget.project.canvas.fps.frameAtUs(widget.playheadUs);
    final timeUs = widget.project.canvas.fps.frameStartUs(frame);
    return Center(
      child: AspectRatio(
        aspectRatio: widget.project.canvas.width / widget.project.canvas.height,
        child: LayoutBuilder(builder: (context, constraints) {
          final size = constraints.biggest;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (e) => widget.onSelect(hitTestLayer(size, widget.project, timeUs, e.localPosition, widget.images)),
            onPanStart: (e) {
              final id = widget.selectedId;
              final hit = hitTestLayer(size, widget.project, timeUs, e.localPosition, widget.images);
              final target = hit ?? id;
              if (target == null) return;
              if (target != id) widget.onSelect(target);
              final l = findLayer(widget.project, target);
              final tr = l == null ? null : transformOf(l);
              if (l == null || tr == null) return;
              final r = tr.at((timeUs - l.startUs).clamp(0, l.durationUs));
              _dragStart = e.localPosition;
              _startX = r.x;
              _startY = r.y;
            },
            onPanUpdate: (e) {
              final start = _dragStart;
              if (start == null || size.width <= 0 || size.height <= 0) return;
              final d = e.localPosition - start;
              widget.onMoveSelected(
                (_startX + d.dx / size.width).clamp(-0.5, 1.5),
                (_startY + d.dy / size.height).clamp(-0.5, 1.5),
              );
            },
            onPanEnd: (_) {
              _dragStart = null;
              widget.onDragEnd();
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: CustomPaint(
                key: const Key('preview'),
                painter: _PreviewPainter(widget.project, frame, widget.images, widget.selectedId, widget.selectionColor, widget.audio,
                    saver: widget.saver, onPaintCost: widget.onPaintCost),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.project, this.frame, this.images, this.selectedId, this.selectionColor, this.audio,
      {this.saver = false, this.onPaintCost});

  final Project project;
  final int frame;
  final SceneImages images;
  final String? selectedId;
  final Color selectionColor;
  final SceneAudio? audio;
  final bool saver;
  final ValueChanged<int>? onPaintCost;

  @override
  void paint(Canvas canvas, Size size) {
    final watch = Stopwatch()..start();
    paintFrame(canvas, size, project, frame, images, audio: audio, saver: saver);
    onPaintCost?.call(watch.elapsedMicroseconds);
    final id = selectedId;
    if (id == null) return;
    final l = findLayer(project, id);
    if (l == null) return;
    final r = layerBounds(size, l, project.canvas.fps.frameStartUs(frame), images);
    if (r == null) return;
    canvas.drawRect(
      r.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = selectionColor,
    );
  }

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      !identical(old.project, project) ||
      old.frame != frame ||
      !identical(old.images, images) ||
      old.selectedId != selectedId ||
      old.selectionColor != selectionColor ||
      old.saver != saver ||
      !identical(old.audio, audio);
}

class _CostMeter {
  double _avg = 0;
  int _samples = 0;

  double add(int micros) {
    _samples++;
    _avg = _samples == 1 ? micros.toDouble() : _avg * 0.9 + micros * 0.1;
    return _samples >= 24 ? _avg : 0;
  }
}
