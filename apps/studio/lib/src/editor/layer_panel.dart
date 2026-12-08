import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart' as core show Easing, TextBox;
import 'package:project_core/project_core.dart' hide Easing, TextBox;

import '../fonts.dart';
import '../render/rhythm_painter.dart';
import '../strings.dart';
import '../theme.dart';
import 'editor_model.dart';
import 'lyrics_editor.dart';
import 'rhythm_play_screen.dart';
import 'timeline_view.dart';

const List<int> swatches = <int>[
  0xFFFFFFFF,
  0xFFF2F4F7,
  0xFFA7AFBD,
  0xFF14161B,
  0xFF000000,
  0xFFFFD166,
  0xFFFFE3A3,
  0xFFF28B82,
  0xFFB5543A,
  0xFF9AB8FF,
  0xFF3159A8,
  0xFF2F7A5B,
  0xFF7BD3A8,
  0xFF2A1B3D,
  0xCC101216,
  0x00000000,
];

class LayerPanel extends StatelessWidget {
  const LayerPanel({super.key, required this.model});

  final EditorModel model;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final l = model.selectedLayer;
    if (l == null) {
      return Text(s.selectLayerHint, key: const Key('noLayerSelected'), style: TextStyle(color: c.muted));
    }
    final tr = transformOf(l);
    return Column(
      key: Key('layerPanel-${l.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(layerIcon(l), color: c.accent),
            const SizedBox(width: Space.s),
            Expanded(child: Text(layerLabel(l), maxLines: 1, overflow: TextOverflow.ellipsis)),
          ],
        ),
        const SizedBox(height: Space.s),
        Text(
          s.layerTiming(formatTimecode(l.startUs), formatTimecode(l.endUs)),
          style: TextStyle(color: c.muted),
        ),
        const SizedBox(height: Space.s),
        Wrap(
          spacing: Space.xs,
          runSpacing: Space.xs,
          children: <Widget>[
            IconButton(
              key: const Key('layerDuplicate'),
              tooltip: s.duplicateLayer,
              onPressed: model.duplicateSelected,
              icon: const Icon(Icons.copy_all_outlined),
            ),
            IconButton(
              key: const Key('layerSplit'),
              tooltip: s.splitAtPlayhead,
              onPressed: model.playheadUs > l.startUs && model.playheadUs < l.endUs ? model.splitSelectedAtPlayhead : null,
              icon: const Icon(Icons.content_cut),
            ),
            IconButton(
              key: const Key('layerForward'),
              tooltip: s.bringForward,
              onPressed: () => model.moveSelectedInStack(1),
              icon: const Icon(Icons.flip_to_front),
            ),
            IconButton(
              key: const Key('layerBackward'),
              tooltip: s.sendBackward,
              onPressed: () => model.moveSelectedInStack(-1),
              icon: const Icon(Icons.flip_to_back),
            ),
            IconButton(
              key: const Key('layerDelete'),
              tooltip: s.deleteLayer,
              onPressed: model.deleteSelected,
              icon: Icon(Icons.delete_outline, color: c.danger),
            ),
          ],
        ),
        if (l is TextLayer) ...<Widget>[
          const SizedBox(height: Space.m),
          _TextContent(key: ValueKey<String>('text-${l.id}'), model: model, layer: l),
          const SizedBox(height: Space.m),
          _TextStyleEditor(model: model, style: l.style, layerId: l.id),
        ],
        if (l is ShapeLayer) ...<Widget>[
          const SizedBox(height: Space.m),
          _ShapeEditor(model: model, layer: l),
        ],
        if (l is ImageLayer) ...<Widget>[
          const SizedBox(height: Space.m),
          SegmentedButton<ImageFit>(
            showSelectedIcon: false,
            segments: <ButtonSegment<ImageFit>>[
              ButtonSegment<ImageFit>(value: ImageFit.cover, label: Text(s.fitCover)),
              ButtonSegment<ImageFit>(value: ImageFit.contain, label: Text(s.fitContain)),
            ],
            selected: <ImageFit>{l.fit},
            onSelectionChanged: (v) => model.setSelectedFit(v.first),
          ),
          const SizedBox(height: Space.s),
          SegmentedButton<ImageMask>(
            key: const Key('imageMask'),
            showSelectedIcon: false,
            segments: <ButtonSegment<ImageMask>>[
              ButtonSegment<ImageMask>(value: ImageMask.none, label: Text(s.maskNone)),
              ButtonSegment<ImageMask>(value: ImageMask.circle, label: Text(s.maskCircle)),
              ButtonSegment<ImageMask>(value: ImageMask.rounded, label: Text(s.maskRounded)),
            ],
            selected: <ImageMask>{l.mask},
            onSelectionChanged: (v) => model.setSelectedMask(v.first),
          ),
          _SliderRow(
            label: s.blur,
            value: l.blur,
            min: 0,
            max: 1,
            format: (v) => '${(v * 100).round()}%',
            onChanged: (v) => model.setSelectedBlur(v, group: 'blur-${l.id}'),
            onEnd: model.endGroup,
          ),
          Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: <Widget>[
              OutlinedButton.icon(
                key: const Key('kenBurnsIn'),
                onPressed: () => model.applyKenBurns(zoomIn: true),
                icon: const Icon(Icons.zoom_in_map),
                label: Text(s.kenBurnsIn),
              ),
              OutlinedButton.icon(
                onPressed: () => model.applyKenBurns(zoomIn: false),
                icon: const Icon(Icons.zoom_out_map),
                label: Text(s.kenBurnsOut),
              ),
            ],
          ),
        ],
        if (l is LyricsLayer) ...<Widget>[
          const SizedBox(height: Space.m),
          LyricsEditor(key: ValueKey<String>('lyrics-${l.id}'), model: model, layer: l),
          const SizedBox(height: Space.m),
          _TextStyleEditor(model: model, style: l.style, layerId: l.id),
        ],
        if (l is EffectLayer) ...<Widget>[
          const SizedBox(height: Space.m),
          _EffectEditor(model: model, layer: l),
        ],
        if (l is RhythmLayer) ...<Widget>[
          const SizedBox(height: Space.m),
          _RhythmEditor(model: model, layer: l),
        ],
        if (l is VisualizerLayer) ...<Widget>[
          const SizedBox(height: Space.m),
          _VisualizerEditor(model: model, layer: l),
        ],
        if (tr != null) ...<Widget>[
          const SizedBox(height: Space.l),
          Text(s.motion, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: Space.xs),
          Text(s.motionHint, style: TextStyle(color: c.muted, fontSize: 12)),
          const SizedBox(height: Space.s),
          for (final prop in AnimProperty.values) _PropertyRow(model: model, layer: l, transform: tr, prop: prop),
          _EasingRow(model: model, layer: l),
        ],
      ],
    );
  }
}

class _TextContent extends StatefulWidget {
  const _TextContent({super.key, required this.model, required this.layer});

  final EditorModel model;
  final TextLayer layer;

  @override
  State<_TextContent> createState() => _TextContentState();
}

class _TextContentState extends State<_TextContent> {
  late final TextEditingController _c = TextEditingController(text: widget.layer.text);
  final FocusNode _focus = FocusNode();

  @override
  void didUpdateWidget(_TextContent old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _c.text != widget.layer.text) _c.text = widget.layer.text;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const Key('layerText'),
      controller: _c,
      focusNode: _focus,
      minLines: 1,
      maxLines: 4,
      maxLength: maxTextLength,
      decoration: InputDecoration(labelText: S.of(context).layerTextLabel),
      onChanged: widget.model.updateSelectedText,
    );
  }
}

class _TextStyleEditor extends StatelessWidget {
  const _TextStyleEditor({required this.model, required this.style, required this.layerId});

  final EditorModel model;
  final TextAppearance style;
  final String layerId;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final st = style;
    final font = fontByFamily(st.font);
    final weights = font.weights;
    final weight = nearestWeight(font, st.weight);
    void upd(TextAppearance Function(TextAppearance a) f, [String? group]) => model.updateSelectedStyle(f, group: group);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DropdownButtonFormField<String>(
          key: Key('fontFamily-$layerId-${font.family}'),
          initialValue: font.family,
          decoration: InputDecoration(labelText: s.font),
          items: <DropdownMenuItem<String>>[
            for (final f in bundledFonts)
              DropdownMenuItem<String>(value: f.family, child: Text(f.family, style: TextStyle(fontFamily: f.family))),
          ],
          onChanged: (v) {
            if (v == null) return;
            final nf = fontByFamily(v);
            upd((a) => a.copyWith(font: v, weight: nearestWeight(nf, a.weight)));
          },
        ),
        const SizedBox(height: Space.m),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: <ButtonSegment<int>>[
                for (final w in weights) ButtonSegment<int>(value: w, label: Text(s.weightLabel(w))),
              ],
              selected: <int>{weight},
              onSelectionChanged: (v) => upd((a) => a.copyWith(weight: v.first)),
            ),
            SegmentedButton<TextAlignment>(
              showSelectedIcon: false,
              segments: const <ButtonSegment<TextAlignment>>[
                ButtonSegment<TextAlignment>(value: TextAlignment.left, icon: Icon(Icons.format_align_left)),
                ButtonSegment<TextAlignment>(value: TextAlignment.center, icon: Icon(Icons.format_align_center)),
                ButtonSegment<TextAlignment>(value: TextAlignment.right, icon: Icon(Icons.format_align_right)),
              ],
              selected: <TextAlignment>{st.align},
              onSelectionChanged: (v) => upd((a) => a.copyWith(align: v.first)),
            ),
          ],
        ),
        const SizedBox(height: Space.s),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: <Widget>[
            FilterChip(
              label: Text(s.italic),
              selected: st.italic,
              onSelected: (v) => upd((a) => a.copyWith(italic: v)),
            ),
            FilterChip(
              key: const Key('uppercaseChip'),
              label: Text(s.uppercase),
              selected: st.uppercase,
              onSelected: (v) => upd((a) => a.copyWith(uppercase: v)),
            ),
            FilterChip(
              key: const Key('strokeChip'),
              label: Text(s.stroke),
              selected: st.stroke != null,
              onSelected: (v) => upd((a) => v ? a.copyWith(stroke: const TextStroke()) : a.copyWith(clearStroke: true)),
            ),
            FilterChip(
              label: Text(s.shadow),
              selected: st.shadow != null,
              onSelected: (v) => upd((a) => v ? a.copyWith(shadow: const TextShadow()) : a.copyWith(clearShadow: true)),
            ),
            FilterChip(
              key: const Key('boxChip'),
              label: Text(s.textBox),
              selected: st.box != null,
              onSelected: (v) => upd((a) => v ? a.copyWith(box: TextAppearance.title.box) : a.copyWith(clearBox: true)),
            ),
          ],
        ),
        _SliderRow(
          label: s.textSize,
          value: st.size,
          min: 0.015,
          max: 0.15,
          format: (v) => '${(v * 1000).round() / 10}%',
          onChanged: (v) => upd((a) => a.copyWith(size: v), 'size'),
          onEnd: model.endGroup,
        ),
        _SliderRow(
          label: s.letterSpacing,
          value: st.letterSpacing,
          min: -0.1,
          max: 0.6,
          format: (v) => v.toStringAsFixed(2),
          onChanged: (v) => upd((a) => a.copyWith(letterSpacing: v), 'spacing'),
          onEnd: model.endGroup,
        ),
        _SliderRow(
          label: s.lineHeight,
          value: st.lineHeight,
          min: 0.8,
          max: 2,
          format: (v) => v.toStringAsFixed(2),
          onChanged: (v) => upd((a) => a.copyWith(lineHeight: v), 'line'),
          onEnd: model.endGroup,
        ),
        _SliderRow(
          label: s.textWidth,
          value: st.maxWidth,
          min: 0.2,
          max: 1,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => upd((a) => a.copyWith(maxWidth: v), 'width'),
          onEnd: model.endGroup,
        ),
        const SizedBox(height: Space.s),
        ColorRow(label: s.textColor, color: st.color, onChanged: (v) => upd((a) => a.copyWith(color: v))),
        if (st.stroke != null) ...<Widget>[
          ColorRow(label: s.strokeColor, color: st.stroke!.color, onChanged: (v) => upd((a) => a.copyWith(stroke: TextStroke(color: v, width: a.stroke?.width ?? 0.08)))),
          _SliderRow(
            label: s.strokeWidth,
            value: st.stroke!.width,
            min: 0.01,
            max: 0.3,
            format: (v) => v.toStringAsFixed(2),
            onChanged: (v) => upd((a) => a.copyWith(stroke: TextStroke(color: a.stroke?.color ?? 0xFF000000, width: v)), 'stroke'),
            onEnd: model.endGroup,
          ),
        ],
        if (st.box != null)
          ColorRow(
            label: s.boxColor,
            color: st.box!.color,
            onChanged: (v) => upd((a) {
              final b = a.box ?? TextAppearance.title.box!;
              return a.copyWith(box: core.TextBox(color: v, padding: b.padding, radius: b.radius));
            }),
          ),
      ],
    );
  }
}

class _ShapeEditor extends StatelessWidget {
  const _ShapeEditor({required this.model, required this.layer});

  final EditorModel model;
  final ShapeLayer layer;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    void upd(ShapeLayer Function(ShapeLayer x) f, [String? group]) => model.updateSelectedShape(f, group: group);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SegmentedButton<ShapeKind>(
          showSelectedIcon: false,
          segments: <ButtonSegment<ShapeKind>>[
            ButtonSegment<ShapeKind>(value: ShapeKind.rectangle, label: Text(s.rectangle)),
            ButtonSegment<ShapeKind>(value: ShapeKind.ellipse, label: Text(s.ellipse)),
          ],
          selected: <ShapeKind>{layer.kind},
          onSelectionChanged: (v) => upd((x) => x.copyWith(kind: v.first)),
        ),
        _SliderRow(
          label: s.shapeWidth,
          value: layer.width,
          min: 0.02,
          max: 1.5,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => upd((x) => x.copyWith(width: v), 'w'),
          onEnd: model.endGroup,
        ),
        _SliderRow(
          label: s.shapeHeight,
          value: layer.height,
          min: 0.005,
          max: 1.5,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => upd((x) => x.copyWith(height: v), 'h'),
          onEnd: model.endGroup,
        ),
        if (layer.kind == ShapeKind.rectangle)
          _SliderRow(
            label: s.cornerRadius,
            value: layer.radius,
            min: 0,
            max: 0.5,
            format: (v) => '${(v * 100).round()}%',
            onChanged: (v) => upd((x) => x.copyWith(radius: v), 'r'),
            onEnd: model.endGroup,
          ),
        ColorRow(label: s.fillColor, color: layer.color, onChanged: (v) => upd((x) => x.copyWith(color: v))),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.gradient),
          value: layer.color2 != null,
          onChanged: (v) => upd((x) => v ? x.copyWith(color2: 0xFF000000) : x.copyWith(clearColor2: true)),
        ),
        if (layer.color2 != null)
          ColorRow(label: s.gradientEnd, color: layer.color2!, onChanged: (v) => upd((x) => x.copyWith(color2: v))),
      ],
    );
  }
}

class _EffectEditor extends StatelessWidget {
  const _EffectEditor({required this.model, required this.layer});

  final EditorModel model;
  final EffectLayer layer;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    void upd(EffectLayer Function(EffectLayer e) f, [String? group]) => model.updateSelectedEffect(f, group: group);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        DropdownButtonFormField<EffectKind>(
          key: Key('effectKind-${layer.id}-${layer.kind.name}'),
          initialValue: layer.kind,
          decoration: InputDecoration(labelText: s.effect),
          items: <DropdownMenuItem<EffectKind>>[
            for (final k in EffectKind.values) DropdownMenuItem<EffectKind>(value: k, child: Text(s.effectName(k.name))),
          ],
          onChanged: (k) {
            if (k != null) upd((e) => e.copyWith(kind: k));
          },
        ),
        _SliderRow(
          label: s.intensity,
          value: layer.intensity,
          min: 0,
          max: 1,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => upd((e) => e.copyWith(intensity: v), 'fx-int'),
          onEnd: model.endGroup,
        ),
        if (layer.kind != EffectKind.vignette && layer.kind != EffectKind.grain)
          _SliderRow(
            label: s.speed,
            value: layer.speed,
            min: 0,
            max: 3,
            format: (v) => '×${v.toStringAsFixed(1)}',
            onChanged: (v) => upd((e) => e.copyWith(speed: v), 'fx-speed'),
            onEnd: model.endGroup,
          ),
        if (layer.kind != EffectKind.vignette && layer.kind != EffectKind.grain)
          ColorRow(label: s.fillColor, color: layer.color, onChanged: (v) => upd((e) => e.copyWith(color: v))),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => upd((e) => e.copyWith(seed: (e.seed + 1) % 0x7fffffff)),
            icon: const Icon(Icons.casino_outlined),
            label: Text(s.anotherVariant),
          ),
        ),
      ],
    );
  }
}

class _RhythmEditor extends StatelessWidget {
  const _RhythmEditor({required this.model, required this.layer});

  final EditorModel model;
  final RhythmLayer layer;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    void upd(RhythmLayer Function(RhythmLayer r) f, [String? group]) => model.updateSelectedRhythm(f, group: group);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (model.features == null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s),
            child: Text(s.rhythmNeedsAudio, style: TextStyle(color: c.muted)),
          ),
        Wrap(
          spacing: Space.xs,
          runSpacing: Space.xs,
          children: <Widget>[
            for (final g in RhythmGame.values)
              ChoiceChip(
                key: Key('rhythmGame-${g.name}'),
                label: Text(s.rhythmGameName(g.name)),
                selected: layer.game == g,
                onSelected: (_) => upd((r) => r.copyWith(game: g)),
              ),
          ],
        ),
        const SizedBox(height: Space.xs),
        Text(s.rhythmGameHint(layer.game.name), style: TextStyle(color: c.muted, fontSize: 12)),
        const SizedBox(height: Space.m),
        Text(_recordedText(s), key: const Key('rhythmStatus')),
        const SizedBox(height: Space.s),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: <Widget>[
            FilledButton.icon(
              key: const Key('rhythmPlay'),
              onPressed: model.project.audio == null || model.features == null
                  ? null
                  : () => Navigator.of(context).push(
                        MaterialPageRoute<bool>(builder: (_) => RhythmPlayScreen(model: model, layerId: layer.id)),
                      ),
              icon: const Icon(Icons.sports_esports),
              label: Text(s.rhythmPlay),
            ),
            if (layer.recorded)
              OutlinedButton.icon(
                key: const Key('rhythmClear'),
                onPressed: () => model.setRhythmTaps(layer.id, const <RhythmTap>[]),
                icon: const Icon(Icons.delete_outline),
                label: Text(s.rhythmClear),
              ),
          ],
        ),
        Text(s.rhythmPlayHint, style: TextStyle(color: c.muted, fontSize: 12)),
        SwitchListTile(
          key: const Key('rhythmHud'),
          contentPadding: EdgeInsets.zero,
          title: Text(s.rhythmShowHud),
          value: layer.showHud,
          onChanged: (v) => upd((r) => r.copyWith(showHud: v)),
        ),
        if (layer.game == RhythmGame.tiles || layer.game == RhythmGame.lanes)
          _SliderRow(
            label: s.lanes,
            value: layer.lanes.toDouble(),
            min: 2,
            max: 6,
            format: (v) => '${v.round()}',
            onChanged: (v) => upd((r) => r.copyWith(lanes: v.round()), 'lanes'),
            onEnd: model.endGroup,
          ),
        _SliderRow(
          label: s.lookahead,
          value: layer.lookaheadMs,
          min: 400,
          max: 4000,
          format: (v) => '${(v / 1000).toStringAsFixed(1)} s',
          onChanged: (v) => upd((r) => r.copyWith(lookaheadMs: v), 'look'),
          onEnd: model.endGroup,
        ),
        _SliderRow(
            label: s.density,
            value: layer.sensitivity,
            min: 0,
            max: 1,
            format: (v) => '${(v * 100).round()}%',
            onChanged: (v) => upd((r) => r.copyWith(sensitivity: v), 'dens'),
            onEnd: model.endGroup,
          ),
        _SliderRow(
          label: s.shapeWidth,
          value: layer.width,
          min: 0.2,
          max: 1.2,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => upd((r) => r.copyWith(width: v), 'rw'),
          onEnd: model.endGroup,
        ),
        _SliderRow(
          label: s.shapeHeight,
          value: layer.height,
          min: 0.1,
          max: 1.2,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => upd((r) => r.copyWith(height: v), 'rh'),
          onEnd: model.endGroup,
        ),
        ColorRow(label: s.fillColor, color: layer.color, onChanged: (v) => upd((r) => r.copyWith(color: v))),
        ColorRow(label: s.accentColor, color: layer.accentColor, onChanged: (v) => upd((r) => r.copyWith(accentColor: v))),
      ],
    );
  }

  String _recordedText(S s) {
    if (!layer.recorded) return s.rhythmAuto;
    final f = model.features;
    final base = model.project.audio?.sourceStartUs ?? 0;
    final chart = rhythmChart(
      layer,
      onsets: f == null ? const <OnsetEvent>[] : SceneAudioCache.onsetsFor(f),
      tempo: model.tempo,
      fromUs: base + layer.startUs,
      toUs: base + layer.endUs,
    );
    final st = judgeTaps(chart, layer.taps, anyLane: rhythmInputOf(layer.game) == RhythmInput.single).total;
    return s.rhythmRecorded(st.grade, (st.accuracy * 100).toStringAsFixed(1), st.score);
  }
}

class _VisualizerEditor extends StatelessWidget {
  const _VisualizerEditor({required this.model, required this.layer});

  final EditorModel model;
  final VisualizerLayer layer;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    void upd(VisualizerLayer Function(VisualizerLayer v) f, [String? group]) => model.updateSelectedVisualizer(f, group: group);
    final usesBands = layer.style == VisualizerStyle.bars || layer.style == VisualizerStyle.mirror || layer.style == VisualizerStyle.circle;
    final usesAudio = layer.style != VisualizerStyle.progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (model.features == null && usesAudio)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s),
            child: Text(s.visualizerNeedsAudio, style: TextStyle(color: c.muted)),
          ),
        DropdownButtonFormField<VisualizerStyle>(
          key: Key('vizStyle-${layer.id}-${layer.style.name}'),
          initialValue: layer.style,
          decoration: InputDecoration(labelText: s.visualizerStyle),
          items: <DropdownMenuItem<VisualizerStyle>>[
            for (final v in VisualizerStyle.values) DropdownMenuItem<VisualizerStyle>(value: v, child: Text(s.vizStyleName(v.name))),
          ],
          onChanged: (v) {
            if (v != null) upd((x) => x.copyWith(style: v));
          },
        ),
        if (usesBands)
          _SliderRow(
            label: s.vizBands,
            value: layer.bands.toDouble(),
            min: VisualizerLayer.minBands.toDouble(),
            max: VisualizerLayer.maxBands.toDouble(),
            format: (v) => '${v.round()}',
            onChanged: (v) => upd((x) => x.copyWith(bands: v.round()), 'bands'),
            onEnd: model.endGroup,
          ),
        _SliderRow(
          label: s.shapeWidth,
          value: layer.width,
          min: 0.05,
          max: 1.5,
          format: (v) => '${(v * 100).round()}%',
          onChanged: (v) => upd((x) => x.copyWith(width: v), 'vw'),
          onEnd: model.endGroup,
        ),
        _SliderRow(
          label: s.shapeHeight,
          value: layer.height,
          min: 0.003,
          max: 1.2,
          format: (v) => '${(v * 100).toStringAsFixed(1)}%',
          onChanged: (v) => upd((x) => x.copyWith(height: v), 'vh'),
          onEnd: model.endGroup,
        ),
        if (usesAudio) ...<Widget>[
          _SliderRow(
            label: s.vizSensitivity,
            value: layer.sensitivity,
            min: 0.2,
            max: 3,
            format: (v) => '×${v.toStringAsFixed(1)}',
            onChanged: (v) => upd((x) => x.copyWith(sensitivity: v), 'sens'),
            onEnd: model.endGroup,
          ),
          _SliderRow(
            label: s.vizAttack,
            value: layer.attackMs,
            min: 0,
            max: 300,
            format: (v) => '${v.round()} ms',
            onChanged: (v) => upd((x) => x.copyWith(attackMs: v), 'att'),
            onEnd: model.endGroup,
          ),
          _SliderRow(
            label: s.vizRelease,
            value: layer.releaseMs,
            min: 20,
            max: 1500,
            format: (v) => '${v.round()} ms',
            onChanged: (v) => upd((x) => x.copyWith(releaseMs: v), 'rel'),
            onEnd: model.endGroup,
          ),
        ],
        if (layer.style != VisualizerStyle.pulse && layer.style != VisualizerStyle.progress)
          _SliderRow(
            label: s.vizThickness,
            value: layer.thickness,
            min: 0.05,
            max: 1,
            format: (v) => '${(v * 100).round()}%',
            onChanged: (v) => upd((x) => x.copyWith(thickness: v), 'thick'),
            onEnd: model.endGroup,
          ),
        ColorRow(label: s.fillColor, color: layer.color, onChanged: (v) => upd((x) => x.copyWith(color: v))),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.secondColor),
          value: layer.color2 != null,
          onChanged: (v) => upd((x) => v ? x.copyWith(color2: 0xFF9AB8FF) : x.copyWith(clearColor2: true)),
        ),
        if (layer.color2 != null)
          ColorRow(label: s.secondColor, color: layer.color2!, onChanged: (v) => upd((x) => x.copyWith(color2: v))),
      ],
    );
  }
}

class _PropertyRow extends StatelessWidget {
  const _PropertyRow({required this.model, required this.layer, required this.transform, required this.prop});

  final EditorModel model;
  final Layer layer;
  final Transform2D transform;
  final AnimProperty prop;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final v = transform.property(prop);
    final local = (model.playheadUs - layer.startUs).clamp(0, layer.durationUs);
    final current = v.at(local);
    final hasKey = v.keys.any((k) => k.timeUs == local);
    final (min, max) = switch (prop) {
      AnimProperty.x => (-0.5, 1.5),
      AnimProperty.y => (-0.5, 1.5),
      AnimProperty.scale => (0.05, 4.0),
      AnimProperty.rotation => (-180.0, 180.0),
      AnimProperty.opacity => (0.0, 1.0),
    };
    final label = switch (prop) {
      AnimProperty.x => s.posX,
      AnimProperty.y => s.posY,
      AnimProperty.scale => s.scale,
      AnimProperty.rotation => s.rotation,
      AnimProperty.opacity => s.opacity,
    };
    String fmt(double x) => switch (prop) {
          AnimProperty.rotation => '${x.toStringAsFixed(0)}°',
          AnimProperty.scale => '${(x * 100).round()}%',
          AnimProperty.opacity => '${(x * 100).round()}%',
          _ => '${(x * 100).round()}%',
        };
    return Row(
      children: <Widget>[
        Expanded(
          child: _SliderRow(
            key: Key('prop-${prop.name}'),
            label: label,
            value: current.clamp(min, max),
            min: min,
            max: max,
            format: fmt,
            onChanged: (x) => model.setSelectedProperty(prop, x, group: 'prop-${prop.name}'),
            onEnd: model.endGroup,
          ),
        ),
        IconButton(
          key: Key('key-${prop.name}'),
          tooltip: hasKey ? s.removeKeyframe : s.addKeyframe,
          onPressed: () => model.toggleSelectedKey(prop),
          icon: Icon(
            hasKey ? Icons.diamond : Icons.diamond_outlined,
            color: hasKey ? const Color(0xFFFFD166) : (v.isAnimated ? c.accent : c.muted),
          ),
        ),
        if (v.isAnimated)
          IconButton(
            tooltip: s.clearAnimation,
            onPressed: () => model.clearSelectedAnimation(prop),
            icon: Icon(Icons.backspace_outlined, color: c.muted, size: 20),
          ),
      ],
    );
  }
}

class _EasingRow extends StatelessWidget {
  const _EasingRow({required this.model, required this.layer});

  final EditorModel model;
  final Layer layer;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final easing = keyEasingAt(model.project, layer.id, model.playheadUs);
    if (easing == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: DropdownButtonFormField<core.Easing>(
        key: Key('keyEasing-${layer.id}-${model.playheadUs}-${easing.name}'),
        initialValue: easing,
        decoration: InputDecoration(labelText: s.keyEasing),
        items: <DropdownMenuItem<core.Easing>>[
          for (final e in core.Easing.values) DropdownMenuItem<core.Easing>(value: e, child: Text(s.easingName(e.name))),
        ],
        onChanged: (e) {
          if (e != null) model.setSelectedKeyEasing(e);
        },
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onChanged,
    required this.onEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String Function(double v) format;
  final ValueChanged<double> onChanged;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final c = InkBeatThemeColors.of(context);
    final v = value.isNaN ? min : value.clamp(min, max);
    return Row(
      children: <Widget>[
        SizedBox(width: 92, child: Text(label, maxLines: 2, style: TextStyle(color: c.muted, fontSize: 13))),
        Expanded(
          child: Slider(
            value: v,
            min: min,
            max: max,
            label: format(v),
            semanticFormatterCallback: (x) => '$label ${format(x)}',
            onChanged: onChanged,
            onChangeEnd: (_) => onEnd(),
          ),
        ),
        SizedBox(width: 52, child: Text(format(v), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13))),
      ],
    );
  }
}

class ColorRow extends StatelessWidget {
  const ColorRow({super.key, required this.label, required this.color, required this.onChanged});

  final String label;
  final int color;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = InkBeatThemeColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('$label · ${colorToHex(color)}', style: TextStyle(color: c.muted, fontSize: 13)),
          const SizedBox(height: Space.xs),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final sw in swatches)
                Tooltip(
                  message: colorToHex(sw),
                  child: InkWell(
                    onTap: () => onChanged(sw),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(sw),
                        shape: BoxShape.circle,
                        border: Border.all(color: sw == color ? c.accent : c.muted.withValues(alpha: 0.5), width: sw == color ? 3 : 1),
                      ),
                    ),
                  ),
                ),
              _HexButton(color: color, onChanged: onChanged),
            ],
          ),
        ],
      ),
    );
  }
}

class _HexButton extends StatelessWidget {
  const _HexButton({required this.color, required this.onChanged});

  final int color;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return IconButton(
      tooltip: s.customColor,
      icon: const Icon(Icons.tag),
      onPressed: () async {
        final v = await showDialog<int>(context: context, builder: (_) => _HexDialog(initial: color));
        if (v != null) onChanged(v);
      },
    );
  }
}

class _HexDialog extends StatefulWidget {
  const _HexDialog({required this.initial});

  final int initial;

  @override
  State<_HexDialog> createState() => _HexDialogState();
}

class _HexDialogState extends State<_HexDialog> {
  late final TextEditingController _c = TextEditingController(text: colorToHex(widget.initial));
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final v = parseColor(_c.text);
    if (v == null) {
      setState(() => _error = S.of(context).colorFormatHint);
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(s.customColor),
      content: TextField(
        controller: _c,
        autofocus: true,
        decoration: InputDecoration(helperText: s.colorFormatHint, errorText: _error),
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.cancel)),
        FilledButton(onPressed: _submit, child: Text(s.apply)),
      ],
    );
  }
}
