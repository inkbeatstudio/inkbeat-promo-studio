import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart' hide Easing, TextBox;

import '../editor/editor_model.dart';
import '../export/exporter.dart';
import '../platform/platform_files.dart';
import '../strings.dart';
import '../theme.dart';

File campaignFile(EditorModel m) =>
    File('${m.store.projectDir(m.project.id).path}${Platform.pathSeparator}campaign.json');

Future<CampaignPlan?> loadCampaign(EditorModel m) async {
  try {
    final f = campaignFile(m);
    if (!await f.exists()) return null;
    return CampaignPlan.fromJson(jsonDecode(await f.readAsString()));
  } on FormatException {
    return null;
  } on FileSystemException {
    return null;
  }
}

Future<void> saveCampaign(EditorModel m, CampaignPlan plan) async {
  final f = campaignFile(m);
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(plan.toJson()), flush: true);
  if (await f.exists()) await f.delete();
  await tmp.rename(f.path);
}

String campaignFileName(String title, CampaignItem item) {
  final base = sanitizeFileName(title.trim().isEmpty ? 'InkBeat' : title.trim());
  final idx = (item.index + 1).toString().padLeft(2, '0');
  final sec = item.startUs ~/ microsPerSecond;
  final at = '${sec ~/ 60}m${(sec % 60).toString().padLeft(2, '0')}s';
  return '$base - $idx - ${item.templateId} - $at.mp4';
}

class CampaignScreen extends StatefulWidget {
  const CampaignScreen({super.key, required this.model, required this.brandKit, this.exporter});

  final EditorModel model;
  final BrandKit brandKit;
  final Exporter? exporter;

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends State<CampaignScreen> {
  int _count = 6;
  final Set<int> _lengths = <int>{15};
  final Set<String> _templates = <String>{'minimal', 'coverZoom', 'cinematic', 'spectrum', 'vinyl', 'bottomBar'};
  bool _useBrand = false;
  ExportPreset _preset = ExportPreset.vertical1080;
  String? _dir;
  CampaignPlan? _plan;
  bool _running = false;
  CancelToken? _cancel;
  int? _currentIndex;
  double _currentFraction = 0;

  EditorModel get m => widget.model;

  @override
  void initState() {
    super.initState();
    _dir = defaultVideosDirectory();
    loadCampaign(m).then((p) {
      if (mounted && p != null) {
        setState(() {
          _plan = p;
          _dir = p.outputDir;
          _preset = p.presetName == ExportPreset.vertical720.id ? ExportPreset.vertical720 : ExportPreset.vertical1080;
        });
      }
    });
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<void> _pickDir() async {
    final d = await chooseDirectory(_dir);
    if (d != null && mounted) setState(() => _dir = d);
  }

  Future<void> _makePlan() async {
    final dir = _dir;
    if (dir == null) return;
    final items = planCampaign(
      songDurationUs: m.songDurationUs,
      count: _count,
      lengthsUs: (_lengths.toList()..sort()).map((s) => s * microsPerSecond).toList(),
      templateIds: _templates.toList(),
      seed: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
      features: m.features,
      tempo: m.tempo,
    );
    final plan = CampaignPlan(seed: 0, outputDir: dir, presetName: _preset.id, items: List<CampaignItem>.unmodifiable(items));
    setState(() => _plan = plan);
    await saveCampaign(m, plan);
  }

  Future<void> _run() async {
    final start = _plan;
    if (start == null || _running) return;
    final s = S.of(context);
    final exporter = widget.exporter ?? Exporter(m.store);
    final token = CancelToken();
    setState(() {
      _running = true;
      _cancel = token;
    });
    await m.flush();
    final base = m.project;
    CampaignPlan current = start;
    try {
      await Directory(current.outputDir).create(recursive: true);
      for (final item in start.items) {
        if (token.isCancelled || !mounted) break;
        if (item.status == CampaignStatus.done) continue;
        setState(() {
          _currentIndex = item.index;
          _currentFraction = 0;
        });
        final out = '${current.outputDir}${Platform.pathSeparator}${campaignFileName(m.titleText, item)}';
        var cancelled = false;
        try {
          var variant = campaignVariant(base, item, label: s.teaserLabel);
          if (_useBrand) variant = applyBrandKit(variant, widget.brandKit);
          await exporter.export(
            variant,
            out,
            _preset,
            cancel: token,
            onProgress: (p) {
              if (mounted) setState(() => _currentFraction = p.fraction);
            },
          );
          current = current.withItem(item.copyWith(status: CampaignStatus.done, outputPath: out, clearError: true));
          if (isMobilePlatform) await saveToGallery(out);
        } on ExportCancelled {
          cancelled = true;
        } catch (e) {
          current = current.withItem(item.copyWith(status: CampaignStatus.failed, error: '$e'));
        }
        if (mounted) setState(() => _plan = current);
        await saveCampaign(m, current);
        if (cancelled) break;
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _cancel = null;
          _currentIndex = null;
        });
      }
    }
  }

  Future<void> _retry() async {
    final p = _plan;
    if (p == null) return;
    final next = p.retryFailed();
    setState(() => _plan = next);
    await saveCampaign(m, next);
    await _run();
  }

  Future<void> _openFolder() async {
    final d = _plan?.outputDir ?? _dir;
    if (d != null && Platform.isWindows) await Process.start('explorer.exe', <String>[d]);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final plan = _plan;
    final canPlan = !_running && _dir != null && m.project.audio != null && _templates.isNotEmpty && _lengths.isNotEmpty;
    return PopScope(
      canPop: !_running,
      child: Scaffold(
        appBar: AppBar(title: Text(s.campaign)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: ListView(
                key: const Key('campaignScroll'),
                padding: const EdgeInsets.all(Space.l),
                children: <Widget>[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.xl),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(s.campaignHint, style: TextStyle(color: c.muted)),
                          const SizedBox(height: Space.m),
                          Row(
                            children: <Widget>[
                              SizedBox(width: 150, child: Text(s.campaignCount(_count))),
                              Expanded(
                                child: Slider(
                                  key: const Key('campaignCount'),
                                  value: _count.toDouble(),
                                  min: minCampaignSize.toDouble(),
                                  max: maxCampaignSize.toDouble(),
                                  divisions: maxCampaignSize - minCampaignSize,
                                  label: '$_count',
                                  onChanged: _running ? null : (v) => setState(() => _count = v.round()),
                                ),
                              ),
                            ],
                          ),
                          Text(s.campaignLengths, style: t.labelLarge),
                          const SizedBox(height: Space.xs),
                          Wrap(
                            spacing: Space.s,
                            children: <Widget>[
                              for (final l in <int>[10, 15, 30, 60])
                                FilterChip(
                                  label: Text(s.seconds(l)),
                                  selected: _lengths.contains(l),
                                  onSelected: _running
                                      ? null
                                      : (v) => setState(() {
                                            if (v) {
                                              _lengths.add(l);
                                            } else if (_lengths.length > 1) {
                                              _lengths.remove(l);
                                            }
                                          }),
                                ),
                            ],
                          ),
                          const SizedBox(height: Space.m),
                          Text(s.campaignTemplates, style: t.labelLarge),
                          const SizedBox(height: Space.xs),
                          Wrap(
                            spacing: Space.s,
                            runSpacing: Space.s,
                            children: <Widget>[
                              for (final tpl in projectTemplates)
                                FilterChip(
                                  label: Text(s.templateName(tpl.id)),
                                  selected: _templates.contains(tpl.id),
                                  onSelected: _running
                                      ? null
                                      : (v) => setState(() {
                                            if (v) {
                                              _templates.add(tpl.id);
                                            } else {
                                              _templates.remove(tpl.id);
                                            }
                                          }),
                                ),
                            ],
                          ),
                          const SizedBox(height: Space.m),
                          SegmentedButton<ExportPreset>(
                            showSelectedIcon: false,
                            segments: <ButtonSegment<ExportPreset>>[
                              ButtonSegment<ExportPreset>(value: ExportPreset.vertical1080, label: Text(s.preset1080)),
                              ButtonSegment<ExportPreset>(value: ExportPreset.vertical720, label: Text(s.preset720)),
                            ],
                            selected: <ExportPreset>{_preset},
                            onSelectionChanged: _running ? null : (v) => setState(() => _preset = v.first),
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(s.applyBrandKit),
                            subtitle: Text(widget.brandKit.name.isEmpty ? s.brandKitHint : widget.brandKit.name),
                            value: _useBrand,
                            onChanged: _running ? null : (v) => setState(() => _useBrand = v),
                          ),
                          if (isMobilePlatform)
                            Text(s.campaignToGallery, style: TextStyle(color: c.muted))
                          else
                            Wrap(
                              spacing: Space.s,
                              runSpacing: Space.s,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                OutlinedButton.icon(
                                  onPressed: _running ? null : _pickDir,
                                  icon: const Icon(Icons.folder_open_outlined),
                                  label: Text(s.outputFolder),
                                ),
                                Text(_dir ?? s.noFolder, style: TextStyle(color: c.muted)),
                              ],
                            ),
                          const SizedBox(height: Space.m),
                          FilledButton.icon(
                            key: const Key('campaignPlan'),
                            onPressed: canPlan ? _makePlan : null,
                            icon: const Icon(Icons.auto_awesome_motion_outlined),
                            label: Text(plan == null ? s.campaignMakePlan : s.campaignRemakePlan),
                          ),
                          if (m.features == null)
                            Padding(
                              padding: const EdgeInsets.only(top: Space.s),
                              child: Text(s.campaignNoAnalysis, style: TextStyle(color: c.muted, fontSize: 12)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (plan != null) ...<Widget>[
                    const SizedBox(height: Space.l),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(Space.xl),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Text(s.campaignProgress(plan.done, plan.items.length, plan.failed), style: t.titleMedium),
                            const SizedBox(height: Space.m),
                            for (final item in plan.items)
                              ListTile(
                                key: Key('campaignItem-${item.index}'),
                                contentPadding: EdgeInsets.zero,
                                leading: switch (item.status) {
                                  CampaignStatus.done => Icon(Icons.check_circle, color: c.accent),
                                  CampaignStatus.failed => Icon(Icons.error_outline, color: c.danger),
                                  CampaignStatus.pending when _currentIndex == item.index =>
                                    SizedBox.square(dimension: 24, child: CircularProgressIndicator(value: _currentFraction, strokeWidth: 3)),
                                  CampaignStatus.pending => Icon(Icons.radio_button_unchecked, color: c.muted),
                                },
                                title: Text('${item.index + 1}. ${s.templateName(item.templateId)} · '
                                    '${formatTimecode(item.startUs, millis: false)} · ${s.seconds(item.durationUs ~/ microsPerSecond)}'),
                                subtitle: item.error != null
                                    ? Text(item.error!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.danger))
                                    : (item.outputPath != null ? Text(item.outputPath!, maxLines: 1, overflow: TextOverflow.ellipsis) : null),
                              ),
                            const SizedBox(height: Space.m),
                            Wrap(
                              spacing: Space.s,
                              runSpacing: Space.s,
                              children: <Widget>[
                                if (!_running)
                                  FilledButton.icon(
                                    key: const Key('campaignRun'),
                                    onPressed: plan.finished ? null : _run,
                                    icon: const Icon(Icons.play_arrow),
                                    label: Text(plan.done > 0 ? s.campaignResume : s.campaignStart),
                                  )
                                else
                                  OutlinedButton.icon(
                                    onPressed: () => _cancel?.cancel(),
                                    icon: const Icon(Icons.stop),
                                    label: Text(s.cancel),
                                  ),
                                if (!_running && plan.failed > 0)
                                  OutlinedButton.icon(onPressed: _retry, icon: const Icon(Icons.refresh), label: Text(s.retryFailed)),
                                if (Platform.isWindows)
                                  TextButton.icon(onPressed: _openFolder, icon: const Icon(Icons.folder_outlined), label: Text(s.openFolder)),
                                if (isMobilePlatform && plan.done > 0)
                                  TextButton.icon(onPressed: openGallery, icon: const Icon(Icons.photo_library_outlined), label: Text(s.openGallery)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: Space.l),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
