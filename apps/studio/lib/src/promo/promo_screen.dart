import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:project_core/project_core.dart' hide Easing, TextBox;

import '../editor/editor_model.dart';
import '../folders.dart';
import '../strings.dart';
import '../theme.dart';

const String promoExtraKey = 'promo';

class PromoInfo {
  const PromoInfo({this.link = '', this.genre = '', this.mood = '', this.releaseDate, this.videos = 6, this.teasers = 3, this.everyDays = 2, this.hour = 18});

  final String link;
  final String genre;
  final String mood;
  final DateTime? releaseDate;
  final int videos;
  final int teasers;
  final int everyDays;
  final int hour;

  PromoInfo copyWith({String? link, String? genre, String? mood, DateTime? releaseDate, int? videos, int? teasers, int? everyDays, int? hour}) =>
      PromoInfo(
        link: link ?? this.link,
        genre: genre ?? this.genre,
        mood: mood ?? this.mood,
        releaseDate: releaseDate ?? this.releaseDate,
        videos: videos ?? this.videos,
        teasers: teasers ?? this.teasers,
        everyDays: everyDays ?? this.everyDays,
        hour: hour ?? this.hour,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'link': link,
        'genre': genre,
        'mood': mood,
        if (releaseDate != null) 'releaseDate': releaseDate!.toIso8601String().substring(0, 10),
        'videos': videos,
        'teasers': teasers,
        'everyDays': everyDays,
        'hour': hour,
      };

  static PromoInfo fromJson(Object? json) {
    if (json is! Map<String, Object?>) return const PromoInfo();
    String str(String k) => json[k] is String ? json[k]! as String : '';
    int integer(String k, int d, int min, int max) => json[k] is int ? (json[k]! as int).clamp(min, max) : d;
    final rd = json['releaseDate'];
    return PromoInfo(
      link: str('link'),
      genre: str('genre'),
      mood: str('mood'),
      releaseDate: rd is String ? DateTime.tryParse(rd) : null,
      videos: integer('videos', 6, 1, 60),
      teasers: integer('teasers', 3, 0, 20),
      everyDays: integer('everyDays', 2, 1, 14),
      hour: integer('hour', 18, 0, 23),
    );
  }
}

class PromoScreen extends StatefulWidget {
  const PromoScreen({super.key, required this.model});

  final EditorModel model;

  @override
  State<PromoScreen> createState() => _PromoScreenState();
}

class _PromoScreenState extends State<PromoScreen> {
  late PromoInfo _info = PromoInfo.fromJson(widget.model.project.extra[promoExtraKey]);
  String _language = 'uk';

  EditorModel get m => widget.model;

  void _update(PromoInfo next) {
    setState(() => _info = next);
    m.edit((p) => p.withExtra(promoExtraKey, next.toJson()), group: 'promo');
  }

  ReleaseInfoInput get _input => ReleaseInfoInput(
        title: m.titleText.trim().isEmpty ? S.of(context).untitled : m.titleText.trim(),
        artist: m.artistText,
        link: _info.link,
        releaseDate: _info.releaseDate,
        genre: _info.genre,
        mood: _info.mood,
      );

  void _snack(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _snack(S.of(context).copied);
  }

  Future<String?> _savePath(String name, String ext) async {
    final location = await getSaveLocation(
      suggestedName: '$name.$ext',
      initialDirectory: documentsDirectory(),
      acceptedTypeGroups: <XTypeGroup>[XTypeGroup(label: ext.toUpperCase(), extensions: <String>[ext])],
    );
    if (location == null) return null;
    var path = location.path;
    if (!path.toLowerCase().endsWith('.$ext')) path = '$path.$ext';
    return path;
  }

  String get _baseName => sanitizeFileName(m.titleText.trim().isEmpty ? 'InkBeat' : m.titleText.trim());

  List<PlannedPost> _plan() => buildPostPlan(
        _input,
        release: _info.releaseDate ?? DateTime.now().add(const Duration(days: 7)),
        videos: _info.videos,
        teasersBefore: _info.teasers,
        everyDays: _info.everyDays,
        hour: _info.hour,
        language: _language,
      );

  Future<void> _exportPlan(bool ics) async {
    final s = S.of(context);
    final path = await _savePath('$_baseName - plan', ics ? 'ics' : 'csv');
    if (path == null || !mounted) return;
    try {
      final plan = _plan();
      final text = ics ? postPlanToIcs(plan, uidSeed: m.project.id) : postPlanToCsv(plan);
      await File(path).writeAsString(text, flush: true);
      if (mounted) _snack(s.savedTo(path));
    } on FileSystemException {
      if (mounted) _snack(s.saveFailed);
    }
  }

  Future<void> _saveQr() async {
    final s = S.of(context);
    final link = _info.link.trim();
    if (link.isEmpty) return;
    final path = await _savePath('$_baseName - QR', 'png');
    if (path == null || !mounted) return;
    try {
      final qr = QrCode.encode(link);
      const scale = 16;
      final sizePx = (qr.size + 8) * scale;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      paintQr(canvas, Size(sizePx.toDouble(), sizePx.toDouble()), qr);
      final image = await recorder.endRecording().toImage(sizePx, sizePx);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (png == null) throw const FileSystemException('png');
      await File(path).writeAsBytes(png.buffer.asUint8List(), flush: true);
      if (mounted) _snack(s.savedTo(path));
    } on Exception {
      if (mounted) _snack(s.saveFailed);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _info.releaseDate ?? now.add(const Duration(days: 7)),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (d != null) _update(_info.copyWith(releaseDate: d));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final drafts = generateDescriptions(_input).where((d) => d.language == _language).toList();
    final plan = _plan();
    String two(int v) => v.toString().padLeft(2, '0');
    QrCode? qr;
    String? qrError;
    if (_info.link.trim().isNotEmpty) {
      try {
        qr = QrCode.encode(_info.link.trim());
      } on QrException {
        qrError = s.qrTooLong;
      }
    }
    Widget card(String title, List<Widget> children) => Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(title, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: Space.m),
                ...children,
              ],
            ),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.promotion)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView(
              key: const Key('promoScroll'),
              padding: const EdgeInsets.all(Space.l),
              children: <Widget>[
                card(s.releaseInfo, <Widget>[
                  TextFormField(
                    key: const Key('promoLink'),
                    initialValue: _info.link,
                    decoration: InputDecoration(labelText: s.releaseLink, hintText: 'https://'),
                    onChanged: (v) => _update(_info.copyWith(link: v)),
                  ),
                  const SizedBox(height: Space.s),
                  Wrap(
                    spacing: Space.m,
                    runSpacing: Space.s,
                    children: <Widget>[
                      SizedBox(
                        width: 260,
                        child: TextFormField(
                          initialValue: _info.genre,
                          decoration: InputDecoration(labelText: s.genre),
                          onChanged: (v) => _update(_info.copyWith(genre: v)),
                        ),
                      ),
                      SizedBox(
                        width: 260,
                        child: TextFormField(
                          initialValue: _info.mood,
                          decoration: InputDecoration(labelText: s.mood),
                          onChanged: (v) => _update(_info.copyWith(mood: v)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.m),
                  Wrap(
                    spacing: Space.m,
                    runSpacing: Space.s,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      OutlinedButton.icon(
                        key: const Key('releaseDate'),
                        onPressed: _pickDate,
                        icon: const Icon(Icons.event_outlined),
                        label: Text(_info.releaseDate == null
                            ? s.pickReleaseDate
                            : s.releaseDateLabel('${_info.releaseDate!.year}-${two(_info.releaseDate!.month)}-${two(_info.releaseDate!.day)}')),
                      ),
                      SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const <ButtonSegment<String>>[
                          ButtonSegment<String>(value: 'uk', label: Text('UA')),
                          ButtonSegment<String>(value: 'en', label: Text('EN')),
                        ],
                        selected: <String>{_language},
                        onSelectionChanged: (v) => setState(() => _language = v.first),
                      ),
                    ],
                  ),
                ]),
                const SizedBox(height: Space.l),
                card(s.descriptions, <Widget>[
                  Text(s.descriptionsHint, style: TextStyle(color: c.muted)),
                  const SizedBox(height: Space.m),
                  for (final d in drafts)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.m),
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(8)),
                        child: Padding(
                          padding: const EdgeInsets.all(Space.m),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              Row(
                                children: <Widget>[
                                  Expanded(child: Text(s.descriptionKind(d.id), style: t.titleSmall)),
                                  IconButton(
                                    key: Key('copy-${d.id}'),
                                    tooltip: s.copy,
                                    onPressed: () => _copy(d.text),
                                    icon: const Icon(Icons.copy_outlined),
                                  ),
                                ],
                              ),
                              SelectableText(d.text),
                            ],
                          ),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: Space.l),
                card(s.postingPlan, <Widget>[
                  Text(s.postingPlanHint, style: TextStyle(color: c.muted)),
                  _StepperRow(label: s.planVideos, value: _info.videos, min: 1, max: 30, onChanged: (v) => _update(_info.copyWith(videos: v))),
                  _StepperRow(
                    label: s.planTeasers,
                    value: _info.teasers,
                    min: 0,
                    max: 10,
                    onChanged: (v) => _update(_info.copyWith(teasers: v)),
                  ),
                  _StepperRow(label: s.planEvery, value: _info.everyDays, min: 1, max: 14, onChanged: (v) => _update(_info.copyWith(everyDays: v))),
                  _StepperRow(label: s.planHour, value: _info.hour, min: 0, max: 23, onChanged: (v) => _update(_info.copyWith(hour: v))),
                  const SizedBox(height: Space.s),
                  for (final p in plan)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(switch (p.kind) {
                        PostKind.teaser => Icons.hourglass_top,
                        PostKind.release => Icons.rocket_launch_outlined,
                        PostKind.reminder => Icons.replay,
                        PostKind.story => Icons.auto_stories_outlined,
                      }),
                      title: Text('${p.at.year}-${two(p.at.month)}-${two(p.at.day)} ${two(p.at.hour)}:${two(p.at.minute)} · ${s.postKind(p.kind.name)}'),
                      subtitle: Text(s.planVideoN(p.videoIndex + 1)),
                    ),
                  Wrap(
                    spacing: Space.s,
                    runSpacing: Space.s,
                    children: <Widget>[
                      OutlinedButton.icon(
                        key: const Key('exportIcs'),
                        onPressed: () => _exportPlan(true),
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(s.exportIcs),
                      ),
                      OutlinedButton.icon(
                        key: const Key('exportCsv'),
                        onPressed: () => _exportPlan(false),
                        icon: const Icon(Icons.table_chart_outlined),
                        label: Text(s.exportCsv),
                      ),
                    ],
                  ),
                ]),
                const SizedBox(height: Space.l),
                card(s.qrCode, <Widget>[
                  Text(s.qrHint, style: TextStyle(color: c.muted)),
                  const SizedBox(height: Space.m),
                  if (qr != null)
                    Center(
                      child: SizedBox(
                        width: 220,
                        height: 220,
                        child: Semantics(
                          label: s.qrCode,
                          image: true,
                          child: CustomPaint(key: const Key('qrPreview'), painter: _QrPainter(qr)),
                        ),
                      ),
                    )
                  else
                    Text(qrError ?? s.qrNeedsLink, style: TextStyle(color: qrError == null ? c.muted : c.danger)),
                  const SizedBox(height: Space.m),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      key: const Key('saveQr'),
                      onPressed: qr == null ? null : _saveQr,
                      icon: const Icon(Icons.qr_code_2),
                      label: Text(s.saveQr),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void paintQr(Canvas canvas, Size size, QrCode qr) {
  canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
  final cell = size.shortestSide / (qr.size + 8);
  final paint = Paint()..color = const Color(0xFF000000);
  for (var y = 0; y < qr.size; y++) {
    for (var x = 0; x < qr.size; x++) {
      if (qr.isDark(x, y)) canvas.drawRect(Rect.fromLTWH((x + 4) * cell, (y + 4) * cell, cell + 0.5, cell + 0.5), paint);
    }
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.qr);

  final QrCode qr;

  @override
  void paint(Canvas canvas, Size size) => paintQr(canvas, size, qr);

  @override
  bool shouldRepaint(_QrPainter old) => !identical(old.qr, qr);
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({required this.label, required this.value, required this.min, required this.max, required this.onChanged});

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(child: Text(label)),
        IconButton(onPressed: value > min ? () => onChanged(value - 1) : null, icon: const Icon(Icons.remove)),
        SizedBox(width: 40, child: Text('$value', textAlign: TextAlign.center)),
        IconButton(onPressed: value < max ? () => onChanged(value + 1) : null, icon: const Icon(Icons.add)),
      ],
    );
  }
}
