import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:project_core/project_core.dart';

import '../export/exporter.dart';
import '../folders.dart';
import '../media/native_media.dart';
import '../render/scene_renderer.dart';
import '../strings.dart';
import '../theme.dart';
import 'editor_model.dart';
import 'export_dialog.dart';
import 'preview_player.dart';
import 'waveform_view.dart';

const List<String> audioExtensions = <String>['mp3', 'wav', 'm4a', 'aac', 'flac', 'wma'];
const List<String> imageExtensions = <String>['png', 'jpg', 'jpeg', 'webp', 'bmp'];

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.model});

  final EditorModel model;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with SingleTickerProviderStateMixin {
  final PreviewPlayer _player = PreviewPlayer();
  final TextEditingController _title = TextEditingController();
  late final Ticker _ticker;
  SceneImages _images = SceneImages(<String, ui.Image>{});
  String? _imagesKey;
  ExportPreset _preset = ExportPreset.vertical1080;
  bool _playing = false;
  bool _preparingPlayback = false;
  int? _playheadUs;
  String _fragmentKey = '';

  EditorModel get model => widget.model;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _title.text = model.titleText;
    _fragmentKey = _currentFragmentKey();
    model.addListener(_onModel);
    model.loadWaveform();
    _reloadImages();
  }

  @override
  void dispose() {
    model.removeListener(_onModel);
    _ticker.dispose();
    _player.dispose();
    _title.dispose();
    _images.dispose();
    super.dispose();
  }

  String _currentFragmentKey() => '${model.audioPath}|${model.startUs}|${model.fragmentUs}';

  void _onModel() {
    final key = _currentFragmentKey();
    if (key != _fragmentKey) {
      _fragmentKey = key;
      _stopPlayback();
    }
    _reloadImages();
    if (mounted) setState(() {});
  }

  Future<void> _reloadImages() async {
    final cover = model.coverAsset;
    final key = cover?.id;
    if (key == _imagesKey) return;
    _imagesKey = key;
    final project = model.project;
    try {
      final images = await loadSceneImages(project, model.store, maxWidth: 540, maxHeight: 960);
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
    setState(() {
      _playheadUs = pos;
      if (!playing) {
        _playing = false;
        _playheadUs = null;
      }
    });
    if (!playing) _ticker.stop();
  }

  void _stopPlayback() {
    _player.stop();
    if (_ticker.isActive) _ticker.stop();
    _playing = false;
    _playheadUs = null;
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
    try {
      await _player.play(path: path, startUs: audio.sourceStartUs, durationUs: model.fragmentUs, gain: audio.gain);
      if (!mounted) return;
      setState(() {
        _playing = true;
        _playheadUs = 0;
      });
      if (!_ticker.isActive) _ticker.start();
    } on MediaException {
      if (mounted) _snack(S.of(context).playbackUnavailable);
    } finally {
      if (mounted) setState(() => _preparingPlayback = false);
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _importAudio() async {
    final s = S.of(context);
    final file = await openFile(acceptedTypeGroups: <XTypeGroup>[XTypeGroup(label: s.audio, extensions: audioExtensions)]);
    if (file == null || !mounted) return;
    setState(_stopPlayback);
    final outcome = await model.importAudio(file.path);
    if (!mounted) return;
    if (!outcome.isOk) {
      _snack(outcome.problem == ImportProblem.tooShort ? s.audioTooShort(outcome.detail ?? '') : s.audioUnreadable);
      return;
    }
    if (_title.text != model.titleText) _title.text = model.titleText;
  }

  Future<void> _importCover() async {
    final s = S.of(context);
    final file = await openFile(acceptedTypeGroups: <XTypeGroup>[XTypeGroup(label: s.cover, extensions: imageExtensions)]);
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
    final location = await getSaveLocation(
      suggestedName: '$base.mp4',
      initialDirectory: videosDirectory(),
      acceptedTypeGroups: const <XTypeGroup>[XTypeGroup(label: 'MP4', extensions: <String>['mp4'])],
    );
    if (location == null || !mounted) return;
    var path = location.path;
    if (!path.toLowerCase().endsWith('.mp4')) path = '$path.mp4';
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
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.exportDone),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SelectableText(r.path),
            const SizedBox(height: Space.s),
            Text(s.exportStats(secs, r.hardware)),
            if (r.clippedSamples > 0) ...<Widget>[const SizedBox(height: Space.s), Text(s.exportClipped)],
            if (r.audioEndedEarly) ...<Widget>[const SizedBox(height: Space.s), Text(s.exportAudioShort)],
          ],
        ),
        actions: <Widget>[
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
    final saveLabel = switch (model.saveState) {
      SaveState.saved => s.saved,
      SaveState.saving => s.saving,
      SaveState.failed => s.saveFailed,
    };

    final preview = _Preview(
      project: model.project,
      images: _images,
      playheadUs: _playheadUs,
    );
    final panel = <Widget>[
      _section(context, s.audio, _audioSection(context)),
      _section(context, s.cover, _coverSection(context)),
      _section(context, s.title, _titleSection(context)),
      _section(context, s.export, _exportSection(context)),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            child: Center(
              child: Text(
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
            if (constraints.maxWidth >= 1000) {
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
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 460,
                    child: ListView(key: const Key('editorScroll'), padding: const EdgeInsets.all(Space.l), children: panel),
                  ),
                ],
              );
            }
            return ListView(
              key: const Key('editorScroll'),
              padding: const EdgeInsets.all(Space.l),
              children: <Widget>[
                SizedBox(height: 420, child: preview),
                const SizedBox(height: Space.m),
                _transport(context),
                const SizedBox(height: Space.l),
                ...panel,
              ],
            );
          },
        ),
      ),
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
    final pos = _playheadUs ?? 0;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.l,
      runSpacing: Space.s,
      children: <Widget>[
        FilledButton.tonalIcon(
          key: const Key('playButton'),
          onPressed: canPlay ? _togglePlay : null,
          icon: _preparingPlayback
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(_playing ? Icons.stop : Icons.play_arrow),
          label: Text(_playing ? s.pause : s.play),
        ),
        Text(
          '${formatTimecode(pos)} / ${formatTimecode(model.fragmentUs)}',
          style: TextStyle(color: c.muted, fontFeatures: const <ui.FontFeature>[ui.FontFeature.tabularFigures()]),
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
          playheadUs: _playheadUs == null ? null : model.startUs + _playheadUs!,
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
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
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
    return TextField(
      key: const Key('titleField'),
      controller: _title,
      maxLength: maxTextLength,
      decoration: InputDecoration(labelText: s.title, hintText: s.titleHint),
      onChanged: model.setTitle,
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

class _Preview extends StatelessWidget {
  const _Preview({required this.project, required this.images, required this.playheadUs});

  final Project project;
  final SceneImages images;
  final int? playheadUs;

  @override
  Widget build(BuildContext context) {
    final frame = project.canvas.fps.frameAtUs(playheadUs ?? 0);
    return Center(
      child: AspectRatio(
        aspectRatio: project.canvas.width / project.canvas.height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: CustomPaint(
            key: const Key('preview'),
            painter: _PreviewPainter(project, frame, images),
          ),
        ),
      ),
    );
  }
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.project, this.frame, this.images);

  final Project project;
  final int frame;
  final SceneImages images;

  @override
  void paint(Canvas canvas, Size size) => paintFrame(canvas, size, project, frame, images);

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      !identical(old.project, project) || old.frame != frame || !identical(old.images, images);
}
