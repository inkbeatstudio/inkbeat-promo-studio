import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:project_core/project_core.dart' hide Easing, TextBox;

import '../media/native_media.dart';
import '../render/rhythm_painter.dart';
import '../render/scene_renderer.dart';
import '../strings.dart';
import '../theme.dart';
import 'editor_model.dart';
import 'preview_player.dart';

enum _Phase { loading, ready, countdown, playing, done }

const List<LogicalKeyboardKey> _laneKeyRow = <LogicalKeyboardKey>[
  LogicalKeyboardKey.keyS,
  LogicalKeyboardKey.keyD,
  LogicalKeyboardKey.keyF,
  LogicalKeyboardKey.keyJ,
  LogicalKeyboardKey.keyK,
  LogicalKeyboardKey.keyL,
];

List<LogicalKeyboardKey> laneKeysFor(int lanes) {
  final start = (6 - lanes) ~/ 2;
  return _laneKeyRow.sublist(start, start + lanes);
}

int? laneForKey(RhythmGame game, int lanes, LogicalKeyboardKey key) {
  switch (game) {
    case RhythmGame.ring:
      if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) return 0;
      if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.keyW) return 1;
      if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyD) return 2;
      if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.keyS) return 3;
      return null;
    case RhythmGame.catcher:
      if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) return 0;
      if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.keyS || key == LogicalKeyboardKey.arrowUp) return 1;
      if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyD) return 2;
      return null;
    case RhythmGame.tiles:
    case RhythmGame.lanes:
      final i = laneKeysFor(lanes).indexOf(key);
      return i < 0 ? null : i;
    case RhythmGame.jump:
    case RhythmGame.hop:
    case RhythmGame.runner:
    case RhythmGame.snake:
      if (key == LogicalKeyboardKey.space ||
          key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.keyF ||
          key == LogicalKeyboardKey.keyJ) {
        return 0;
      }
      return null;
  }
}

int laneForPoint(RhythmGame game, int lanes, Offset p, Size size) {
  switch (game) {
    case RhythmGame.ring:
      final d = p - size.center(Offset.zero);
      if (d.dx.abs() > d.dy.abs()) return d.dx < 0 ? 0 : 2;
      return d.dy < 0 ? 1 : 3;
    case RhythmGame.catcher:
      return (p.dx / size.width * 3).floor().clamp(0, 2);
    case RhythmGame.tiles:
    case RhythmGame.lanes:
      return (p.dx / size.width * lanes).floor().clamp(0, lanes - 1);
    case RhythmGame.jump:
    case RhythmGame.hop:
    case RhythmGame.runner:
    case RhythmGame.snake:
      return 0;
  }
}

int _savedOffsetMs = 0;

class RhythmPlayScreen extends StatefulWidget {
  const RhythmPlayScreen({super.key, required this.model, required this.layerId});

  final EditorModel model;
  final String layerId;

  @override
  State<RhythmPlayScreen> createState() => _RhythmPlayScreenState();
}

class _RhythmPlayScreenState extends State<RhythmPlayScreen> with SingleTickerProviderStateMixin {
  final PreviewPlayer _player = PreviewPlayer();
  final FocusNode _focus = FocusNode(debugLabel: 'rhythmPlay');
  late final Ticker _ticker;
  _Phase _phase = _Phase.loading;
  SceneImages _images = SceneImages(<String, ui.Image>{});
  SceneAudio? _audio;
  final List<RhythmTap> _taps = <RhythmTap>[];
  int _count = 3;
  Timer? _countTimer;
  int _timeUs = 0;
  int _offsetMs = _savedOffsetMs;
  String? _error;

  EditorModel get model => widget.model;

  RhythmLayer? get _layer {
    final l = findLayer(model.project, widget.layerId);
    return l is RhythmLayer ? l : null;
  }

  int get _base => model.project.audio?.sourceStartUs ?? 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    final f = model.features;
    if (f != null) _audio = SceneAudio(f, tempo: model.tempo);
    final layer = _layer;
    _timeUs = layer?.startUs ?? 0;
    _prepare();
  }

  @override
  void dispose() {
    _countTimer?.cancel();
    _ticker.dispose();
    _player.dispose();
    _focus.dispose();
    _images.dispose();
    super.dispose();
  }

  List<ChartNote> _chart(RhythmLayer layer) => rhythmChart(
        layer,
        onsets: _audio?.onsets ?? const <OnsetEvent>[],
        tempo: _audio?.tempo,
        fromUs: _base + layer.startUs,
        toUs: _base + layer.endUs,
      );

  Future<void> _prepare() async {
    try {
      final images = await loadSceneImages(model.project, model.store, maxWidth: 540, maxHeight: 960);
      if (!mounted) {
        images.dispose();
        return;
      }
      _images = images;
      await _warmAudio();
      if (!mounted) return;
      setState(() => _phase = _Phase.ready);
      _focus.requestFocus();
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _warmAudio() async {
    final path = model.audioPath;
    final audio = model.project.audio;
    final layer = _layer;
    if (path == null || audio == null || layer == null) throw MediaException('no audio');
    await _player.play(path: path, startUs: audio.sourceStartUs, durationUs: model.fragmentUs, gain: 0.0001, fromUs: layer.startUs);
    _player.stop();
  }

  void _start() {
    if (_phase != _Phase.ready && _phase != _Phase.done) return;
    _taps.clear();
    setState(() {
      _phase = _Phase.countdown;
      _count = 3;
      _timeUs = _layer?.startUs ?? 0;
    });
    _focus.requestFocus();
    _countTimer?.cancel();
    _countTimer = Timer.periodic(const Duration(milliseconds: 700), (t) {
      if (!mounted) return;
      if (_count > 1) {
        setState(() => _count--);
        return;
      }
      t.cancel();
      _beginPlayback();
    });
  }

  Future<void> _beginPlayback() async {
    final path = model.audioPath;
    final audio = model.project.audio;
    final layer = _layer;
    if (path == null || audio == null || layer == null) return;
    try {
      await _player.play(path: path, startUs: audio.sourceStartUs, durationUs: model.fragmentUs, gain: audio.gain, fromUs: layer.startUs);
    } on MediaException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return;
    }
    if (!mounted) return;
    setState(() => _phase = _Phase.playing);
    if (!_ticker.isActive) _ticker.start();
  }

  void _tick(Duration _) {
    final layer = _layer;
    final pos = _player.positionUs;
    if (pos != null) _timeUs = pos;
    final ended = !_player.isPlaying || (layer != null && _timeUs >= layer.endUs);
    if (ended && _phase == _Phase.playing) {
      _player.stop();
      _ticker.stop();
      setState(() => _phase = _Phase.done);
      return;
    }
    setState(() {});
  }

  void _press(int lane) {
    if (_phase != _Phase.playing) return;
    final pos = _player.positionUs ?? _timeUs;
    final songUs = _base + pos - _offsetMs * 1000;
    if (_taps.length >= maxRhythmTaps) return;
    _taps.add(RhythmTap(math.max(0, songUs), lane));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final layer = _layer;
    if (layer == null) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      _stopAndLeave(save: false);
      return KeyEventResult.handled;
    }
    if (_phase == _Phase.ready && (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.space)) {
      _start();
      return KeyEventResult.handled;
    }
    final lane = laneForKey(layer.game, rhythmLaneCount(layer.game, layer.lanes), e.logicalKey);
    if (lane == null) return KeyEventResult.ignored;
    _press(lane);
    return KeyEventResult.handled;
  }

  void _stopAndLeave({required bool save}) {
    _countTimer?.cancel();
    _player.stop();
    if (_ticker.isActive) _ticker.stop();
    if (save) {
      _savedOffsetMs = _offsetMs;
      model.setRhythmTaps(widget.layerId, List<RhythmTap>.unmodifiable(_taps));
    }
    Navigator.of(context).pop(save);
  }

  String _keysHint(S s, RhythmLayer layer) {
    switch (rhythmInputOf(layer.game)) {
      case RhythmInput.single:
        return s.rhythmKeysSingle;
      case RhythmInput.lanes:
        if (layer.game == RhythmGame.ring) return s.rhythmKeysRing;
        if (layer.game == RhythmGame.catcher) return s.rhythmKeysCatcher;
        final keys = laneKeysFor(rhythmLaneCount(layer.game, layer.lanes)).map((k) => k.keyLabel.toUpperCase()).join(' ');
        return s.rhythmKeysLanes(keys);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final layer = _layer;
    if (layer == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(s.layerNone)));
    }
    final chart = _chart(layer);
    final lanes = rhythmLaneCount(layer.game, layer.lanes);
    final live = _phase == _Phase.playing || _phase == _Phase.done || _phase == _Phase.countdown;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: sceneBackground,
        appBar: AppBar(
          title: Text(s.rhythmGameName(layer.game.name)),
          leading: IconButton(
            key: const Key('rhythmClose'),
            tooltip: s.close,
            icon: const Icon(Icons.close),
            onPressed: () => _stopAndLeave(save: false),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: AspectRatio(
              aspectRatio: model.project.canvas.width / model.project.canvas.height,
              child: LayoutBuilder(builder: (context, box) {
                final size = box.biggest;
                return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    if (_phase == _Phase.playing) {
                      _press(laneForPoint(layer.game, lanes, e.localPosition, size));
                    }
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CustomPaint(
                          key: const Key('rhythmCanvas'),
                          painter: _PlayPainter(
                            project: model.project,
                            images: _images,
                            audio: _audio,
                            timeUs: _timeUs,
                            live: live ? RhythmLive(widget.layerId, _taps) : null,
                            repaintToken: _taps.length,
                          ),
                        ),
                      ),
                      if (_phase == _Phase.loading) _overlay(c, Text(_error ?? s.rhythmPreparing, style: t.titleMedium, textAlign: TextAlign.center)),
                      if (_phase == _Phase.ready)
                        _overlay(
                          c,
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(s.rhythmReady, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                              const SizedBox(height: Space.s),
                              Text(s.rhythmGameHint(layer.game.name), textAlign: TextAlign.center),
                              const SizedBox(height: Space.s),
                              Text(_keysHint(s, layer), textAlign: TextAlign.center, style: TextStyle(color: c.muted)),
                              if (chart.length < 4) ...<Widget>[
                                const SizedBox(height: Space.s),
                                Text(s.rhythmNoNotes, textAlign: TextAlign.center, style: TextStyle(color: c.danger)),
                              ],
                              const SizedBox(height: Space.l),
                              FilledButton.icon(
                                key: const Key('rhythmStart'),
                                onPressed: chart.isEmpty ? null : _start,
                                icon: const Icon(Icons.play_arrow),
                                label: Text(s.rhythmStart),
                              ),
                            ],
                          ),
                        ),
                      if (_phase == _Phase.countdown)
                        IgnorePointer(
                          child: Center(
                            child: Text(
                              '$_count',
                              key: const Key('rhythmCountdown'),
                              style: t.displayLarge?.copyWith(fontWeight: FontWeight.w900, color: Colors.white),
                            ),
                          ),
                        ),
                      if (_phase == _Phase.done) _results(s, c, t, layer, chart),
                    ],
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }

  Widget _overlay(InkBeatColors c, Widget child) => Center(
        child: Container(
          margin: const EdgeInsets.all(Space.l),
          padding: const EdgeInsets.all(Space.l),
          constraints: const BoxConstraints(maxWidth: 380),
          decoration: BoxDecoration(color: c.panel.withValues(alpha: 0.94), borderRadius: BorderRadius.circular(16)),
          child: child,
        ),
      );

  Widget _results(S s, InkBeatColors c, TextTheme t, RhythmLayer layer, List<ChartNote> chart) {
    final result = judgeTaps(chart, _taps, anyLane: rhythmInputOf(layer.game) == RhythmInput.single);
    final st = result.total;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: <Widget>[
              Expanded(child: Text(label, style: TextStyle(color: c.muted))),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: <ui.FontFeature>[ui.FontFeature.tabularFigures()])),
            ],
          ),
        );
    return _overlay(
      c,
      SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(s.rhythmResults, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700), textAlign: TextAlign.center),
            const SizedBox(height: Space.s),
            Text(st.grade, key: const Key('rhythmGrade'), textAlign: TextAlign.center, style: t.displayMedium?.copyWith(fontWeight: FontWeight.w900, color: c.accent)),
            const SizedBox(height: Space.s),
            row(s.rhythmScore, '${st.score}'),
            row(s.rhythmAccuracy, '${(st.accuracy * 100).toStringAsFixed(1)}%'),
            row(s.rhythmMaxCombo, '${st.maxCombo}'),
            row('PERFECT / GREAT / GOOD', '${st.perfect} / ${st.great} / ${st.good}'),
            row('MISS', '${st.miss}'),
            const SizedBox(height: Space.m),
            Text('${s.rhythmOffset}: ${_offsetMs > 0 ? '+' : ''}$_offsetMs ms', style: t.labelLarge),
            Slider(
              key: const Key('rhythmOffset'),
              value: _offsetMs.toDouble(),
              min: -150,
              max: 150,
              divisions: 30,
              onChanged: (v) => setState(() => _offsetMs = v.round()),
            ),
            Text(s.rhythmOffsetHint, style: TextStyle(color: c.muted, fontSize: 12)),
            const SizedBox(height: Space.m),
            FilledButton.icon(
              key: const Key('rhythmSave'),
              onPressed: _taps.isEmpty ? null : () => _stopAndLeave(save: true),
              icon: const Icon(Icons.check),
              label: Text(s.rhythmSave),
            ),
            const SizedBox(height: Space.s),
            OutlinedButton.icon(onPressed: _start, icon: const Icon(Icons.replay), label: Text(s.rhythmRetry)),
            TextButton(onPressed: () => _stopAndLeave(save: false), child: Text(s.rhythmDiscard)),
          ],
        ),
      ),
    );
  }
}

class _PlayPainter extends CustomPainter {
  _PlayPainter({
    required this.project,
    required this.images,
    required this.audio,
    required this.timeUs,
    required this.live,
    required this.repaintToken,
  });

  final Project project;
  final SceneImages images;
  final SceneAudio? audio;
  final int timeUs;
  final RhythmLive? live;
  final int repaintToken;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = project.canvas.fps.frameAtUs(timeUs);
    paintFrame(canvas, size, project, frame, images, audio: audio, saver: true, live: live, timeOverrideUs: timeUs);
  }

  @override
  bool shouldRepaint(_PlayPainter old) =>
      old.timeUs != timeUs || old.repaintToken != repaintToken || !identical(old.images, images) || !identical(old.project, project) || (old.live == null) != (live == null);
}
