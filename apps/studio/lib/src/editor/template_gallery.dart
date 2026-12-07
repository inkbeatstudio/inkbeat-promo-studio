import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart' hide Easing, TextBox;

import '../render/scene_renderer.dart';
import '../strings.dart';
import '../theme.dart';

class TemplateGallery extends StatefulWidget {
  const TemplateGallery({
    super.key,
    required this.project,
    required this.images,
    required this.selectedId,
    required this.label,
    required this.onApply,
    this.audio,
  });

  final Project project;
  final SceneImages images;
  final SceneAudio? audio;
  final String? selectedId;
  final String label;
  final ValueChanged<String> onApply;

  @override
  State<TemplateGallery> createState() => _TemplateGalleryState();
}

class _TemplateGalleryState extends State<TemplateGallery> {
  String _signature = '';
  Map<String, Project> _previews = const <String, Project>{};

  Map<String, Project> _ensurePreviews() {
    final p = widget.project;
    final cover = p.layers.whereType<ImageLayer>().where((l) => l.id == 'cover').firstOrNull?.assetId;
    final title = p.layers.whereType<TextLayer>().where((l) => l.id == 'title').firstOrNull?.text ?? p.title;
    final sig = '$title|${p.artist}|$cover|${widget.label}|${identityHashCode(widget.images)}';
    if (sig != _signature) {
      _signature = sig;
      final base = p.copyWith(durationUs: templatePreviewDurationUs, layers: <Layer>[
        if (cover != null) ImageLayer(id: 'cover', startUs: 0, endUs: templatePreviewDurationUs, z: 0, assetId: cover),
        TextLayer(id: 'title', startUs: 0, endUs: templatePreviewDurationUs, z: 10, text: title),
      ]);
      _previews = <String, Project>{
        for (final t in projectTemplates) t.id: applyTemplate(base, t, label: widget.label),
      };
    }
    return _previews;
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final previews = _ensurePreviews();
    final hasCover = widget.project.layers.any((l) => l is ImageLayer && l.id == 'cover');
    return LayoutBuilder(builder: (context, constraints) {
      final columns = math.max(2, (constraints.maxWidth / 132).floor());
      final w = (constraints.maxWidth - (columns - 1) * Space.s) / columns;
      return Wrap(
        spacing: Space.s,
        runSpacing: Space.s,
        children: <Widget>[
          for (final t in projectTemplates)
            SizedBox(
              width: w,
              child: _TemplateCard(
                key: Key('template-${t.id}'),
                name: s.templateName(t.id),
                project: previews[t.id]!,
                images: widget.images,
                audio: widget.audio,
                selected: widget.selectedId == t.id,
                dimmed: t.needsCover && !hasCover,
                hint: t.needsCover && !hasCover ? s.templateNeedsCover : null,
                colors: c,
                onTap: () => widget.onApply(t.id),
              ),
            ),
        ],
      );
    });
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    super.key,
    required this.name,
    required this.project,
    required this.images,
    required this.audio,
    required this.selected,
    required this.dimmed,
    required this.hint,
    required this.colors,
    required this.onTap,
  });

  final String name;
  final Project project;
  final SceneImages images;
  final SceneAudio? audio;
  final bool selected;
  final bool dimmed;
  final String? hint;
  final InkBeatColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final frame = project.canvas.fps.frameAtUs(1500000);
    final card = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? colors.accent : colors.raised, width: selected ? 2 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 9 / 16,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Opacity(
                  opacity: dimmed ? 0.55 : 1,
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _ThumbPainter(project, frame, images, audio)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      child: hint == null ? card : Tooltip(message: hint!, child: card),
    );
  }
}

class _ThumbPainter extends CustomPainter {
  _ThumbPainter(this.project, this.frame, this.images, this.audio);

  final Project project;
  final int frame;
  final SceneImages images;
  final SceneAudio? audio;

  @override
  void paint(Canvas canvas, Size size) => paintFrame(canvas, size, project, frame, images, audio: audio, saver: true);

  @override
  bool shouldRepaint(_ThumbPainter old) =>
      !identical(old.project, project) || old.frame != frame || !identical(old.images, images) || !identical(old.audio, audio);
}
