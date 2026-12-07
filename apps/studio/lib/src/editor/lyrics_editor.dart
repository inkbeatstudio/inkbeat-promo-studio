import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart' hide Easing, TextBox;

import '../folders.dart';
import '../strings.dart';
import '../theme.dart';
import 'editor_model.dart';
import 'layer_panel.dart';

const List<String> lyricsExtensions = <String>['txt', 'lrc', 'srt', 'vtt'];

String decodeTextFile(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

class LyricsEditor extends StatefulWidget {
  const LyricsEditor({super.key, required this.model, required this.layer});

  final EditorModel model;
  final LyricsLayer layer;

  @override
  State<LyricsEditor> createState() => _LyricsEditorState();
}

class _LyricsEditorState extends State<LyricsEditor> {
  late final TextEditingController _text = TextEditingController(text: _joined());
  final FocusNode _focus = FocusNode();

  String _joined() => widget.layer.lines.map((l) => l.text).join('\n');

  @override
  void didUpdateWidget(LyricsEditor old) {
    super.didUpdateWidget(old);
    final j = _joined();
    if (!_focus.hasFocus && _text.text != j) _text.text = j;
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final s = S.of(context);
    final file = await openFile(acceptedTypeGroups: <XTypeGroup>[XTypeGroup(label: s.lyricsFiles, extensions: lyricsExtensions)]);
    if (file == null || !mounted) return;
    try {
      final bytes = await File(file.path).readAsBytes();
      if (bytes.length > 2 * 1024 * 1024) throw const FormatException('too large');
      final ext = file.path.contains('.') ? file.path.substring(file.path.lastIndexOf('.') + 1) : null;
      final lines = parseLyrics(decodeTextFile(bytes), extension: ext);
      if (lines.isEmpty) throw const FormatException('empty');
      widget.model.replaceSelectedLyrics(lines);
    } on Exception {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.lyricsImportFailed)));
    }
  }

  Future<void> _export(LyricsFormat format) async {
    final s = S.of(context);
    final base = sanitizeFileName(widget.model.titleText.trim().isEmpty ? 'lyrics' : widget.model.titleText.trim());
    final location = await getSaveLocation(
      suggestedName: '$base.${format.name}',
      initialDirectory: documentsDirectory(),
      acceptedTypeGroups: <XTypeGroup>[XTypeGroup(label: format.name.toUpperCase(), extensions: <String>[format.name])],
    );
    if (location == null || !mounted) return;
    var path = location.path;
    if (!path.toLowerCase().endsWith('.${format.name}')) path = '$path.${format.name}';
    try {
      await File(path).writeAsString(widget.model.exportSelectedLyrics(format), flush: true);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.savedTo(path))));
    } on FileSystemException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.saveFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final m = widget.model;
    final l = widget.layer;
    final sync = m.lyricsSyncIndex;
    final timed = l.lines.where((x) => x.timed).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SegmentedButton<LyricsMode>(
          showSelectedIcon: false,
          segments: <ButtonSegment<LyricsMode>>[
            ButtonSegment<LyricsMode>(value: LyricsMode.line, label: Text(s.lyricsModeLine)),
            ButtonSegment<LyricsMode>(value: LyricsMode.karaoke, label: Text(s.lyricsModeKaraoke)),
            ButtonSegment<LyricsMode>(value: LyricsMode.words, label: Text(s.lyricsModeWords)),
          ],
          selected: <LyricsMode>{l.mode},
          onSelectionChanged: (v) => m.updateSelectedLyrics((x) => x.copyWith(mode: v.first)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.lyricsShowNext),
          value: l.showNext,
          onChanged: (v) => m.updateSelectedLyrics((x) => x.copyWith(showNext: v)),
        ),
        if (l.mode == LyricsMode.karaoke)
          ColorRow(label: s.highlightColor, color: l.highlightColor, onChanged: (v) => m.updateSelectedLyrics((x) => x.copyWith(highlightColor: v))),
        const SizedBox(height: Space.s),
        TextField(
          key: const Key('lyricsText'),
          controller: _text,
          focusNode: _focus,
          minLines: 4,
          maxLines: 10,
          decoration: InputDecoration(labelText: s.lyricsText, helperText: s.lyricsTextHint, alignLabelWithHint: true),
          onChanged: m.setSelectedLyricsText,
        ),
        const SizedBox(height: Space.s),
        Text(s.lyricsTimed(timed, l.lines.length), style: TextStyle(color: c.muted)),
        const SizedBox(height: Space.s),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: <Widget>[
            OutlinedButton.icon(onPressed: _import, icon: const Icon(Icons.file_open_outlined), label: Text(s.lyricsImport)),
            OutlinedButton.icon(
              onPressed: l.lines.isEmpty ? null : m.distributeSelectedLyrics,
              icon: const Icon(Icons.format_line_spacing),
              label: Text(s.lyricsDistribute),
            ),
            for (final f in <LyricsFormat>[LyricsFormat.lrc, LyricsFormat.srt, LyricsFormat.vtt])
              TextButton(onPressed: timed == 0 ? null : () => _export(f), child: Text(f.name.toUpperCase())),
          ],
        ),
        const SizedBox(height: Space.m),
        if (sync == null)
          FilledButton.tonalIcon(
            key: const Key('lyricsSyncStart'),
            onPressed: l.lines.isEmpty ? null : m.startLyricsSync,
            icon: const Icon(Icons.touch_app_outlined),
            label: Text(s.lyricsSync),
          )
        else
          Card(
            color: c.raised,
            child: Padding(
              padding: const EdgeInsets.all(Space.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(s.lyricsSyncProgress(sync + 1, l.lines.length), style: TextStyle(color: c.muted)),
                  const SizedBox(height: Space.xs),
                  Text('«${l.lines[sync].text}»', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: Space.s),
                  Text(s.lyricsSyncHint, style: TextStyle(color: c.muted, fontSize: 12)),
                  const SizedBox(height: Space.s),
                  Wrap(
                    spacing: Space.s,
                    runSpacing: Space.s,
                    children: <Widget>[
                      FilledButton.icon(
                        key: const Key('lyricsStamp'),
                        onPressed: m.stampNextLyric,
                        icon: const Icon(Icons.keyboard_return),
                        label: Text(s.lyricsStamp),
                      ),
                      TextButton(onPressed: m.stopLyricsSync, child: Text(s.lyricsSyncStop)),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
