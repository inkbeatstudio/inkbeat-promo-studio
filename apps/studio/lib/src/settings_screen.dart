import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'app_services.dart';
import 'editor/layer_panel.dart' show ColorRow;
import 'fonts.dart';
import 'platform/platform_files.dart';
import 'settings.dart';
import 'strings.dart';
import 'theme.dart';
import 'update/update_dialog.dart';
import 'update/updater.dart';
import 'version.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.services, required this.settings, required this.onChanged});

  final AppServices services;
  final AppSettings settings;
  final Future<void> Function(AppSettings next) onChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

enum _CheckState { idle, checking, upToDate, failed }

class _SettingsScreenState extends State<SettingsScreen> {
  late AppSettings _settings = widget.settings;
  _CheckState _check = _CheckState.idle;
  String _checkError = '';

  void _set(AppSettings next) {
    setState(() => _settings = next);
    unawaited(widget.onChanged(next));
  }

  Future<void> _checkNow() async {
    final fetch = widget.services.fetchRelease;
    if (fetch == null) return;
    setState(() => _check = _CheckState.checking);
    ReleaseInfo? release;
    try {
      release = await fetch();
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _check = _CheckState.failed;
        _checkError = '$e';
      });
      return;
    }
    if (!mounted) return;
    if (release == null || !isNewer(release)) {
      setState(() => _check = _CheckState.upToDate);
      return;
    }
    setState(() => _check = _CheckState.idle);
    if (_settings.skippedVersion != null) _set(_settings.copyWith(clearSkipped: true));
    await showUpdateDialog(context, widget.services, release);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final root = widget.services.store.root.path;

    Widget section(String title, List<Widget> children) => Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: Space.l),
                ...children,
              ],
            ),
          ),
        );

    final checkText = switch (_check) {
      _CheckState.idle => null,
      _CheckState.checking => s.checkingUpdates,
      _CheckState.upToDate => s.upToDate(appVersion),
      _CheckState.failed => s.updateCheckFailed(_checkError),
    };

    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              key: const Key('settingsScroll'),
              padding: const EdgeInsets.all(Space.l),
              children: <Widget>[
                section(s.appearance, <Widget>[
                  Text(s.theme, style: t.labelLarge?.copyWith(color: c.muted)),
                  const SizedBox(height: Space.s),
                  SegmentedButton<ThemeMode>(
                    key: const Key('themeMode'),
                    showSelectedIcon: false,
                    segments: <ButtonSegment<ThemeMode>>[
                      ButtonSegment<ThemeMode>(value: ThemeMode.system, label: Text(s.themeSystem)),
                      ButtonSegment<ThemeMode>(value: ThemeMode.light, label: Text(s.themeLight)),
                      ButtonSegment<ThemeMode>(value: ThemeMode.dark, label: Text(s.themeDark)),
                    ],
                    selected: <ThemeMode>{_settings.themeMode},
                    onSelectionChanged: (v) => _set(_settings.copyWith(themeMode: v.first)),
                  ),
                ]),
                const SizedBox(height: Space.l),
                section(s.performance, <Widget>[
                  Text(s.performanceHint, style: t.bodyMedium?.copyWith(color: c.muted)),
                  const SizedBox(height: Space.m),
                  SegmentedButton<PreviewQuality>(
                    key: const Key('previewQuality'),
                    showSelectedIcon: false,
                    segments: <ButtonSegment<PreviewQuality>>[
                      ButtonSegment<PreviewQuality>(value: PreviewQuality.auto, label: Text(s.perfAuto)),
                      ButtonSegment<PreviewQuality>(value: PreviewQuality.quality, label: Text(s.perfQuality)),
                      ButtonSegment<PreviewQuality>(value: PreviewQuality.saver, label: Text(s.perfSaver)),
                    ],
                    selected: <PreviewQuality>{_settings.previewQuality},
                    onSelectionChanged: (v) => _set(_settings.copyWith(previewQuality: v.first)),
                  ),
                  const SizedBox(height: Space.s),
                  Text(
                    switch (_settings.previewQuality) {
                      PreviewQuality.auto => s.perfAutoHint,
                      PreviewQuality.quality => s.perfQualityHint,
                      PreviewQuality.saver => s.perfSaverHint,
                    },
                    style: t.bodySmall?.copyWith(color: c.muted),
                  ),
                ]),
                if (!isMobilePlatform) ...<Widget>[
                const SizedBox(height: Space.l),
                section(s.updates, <Widget>[
                  SwitchListTile(
                    key: const Key('checkUpdatesSwitch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.checkUpdatesOnStart),
                    subtitle: Text(s.checkUpdatesHint),
                    value: _settings.checkUpdates,
                    onChanged: (v) => _set(_settings.copyWith(checkUpdates: v)),
                  ),
                  const SizedBox(height: Space.m),
                  Wrap(
                    spacing: Space.l,
                    runSpacing: Space.s,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      OutlinedButton.icon(
                        key: const Key('checkUpdatesNow'),
                        onPressed: widget.services.fetchRelease == null || _check == _CheckState.checking ? null : _checkNow,
                        icon: const Icon(Icons.system_update_alt_outlined),
                        label: Text(s.checkNow),
                      ),
                      Text(s.currentVersion(appVersionLabel), style: t.bodyMedium?.copyWith(color: c.muted)),
                    ],
                  ),
                  if (checkText != null) ...<Widget>[
                    const SizedBox(height: Space.m),
                    Text(checkText,
                        key: const Key('updateCheckResult'),
                        style: t.bodyMedium?.copyWith(color: _check == _CheckState.failed ? c.danger : c.muted)),
                  ],
                ]),
                ],
                const SizedBox(height: Space.l),
                section(s.brandKit, <Widget>[
                  Text(s.brandKitHint, style: t.bodyMedium?.copyWith(color: c.muted)),
                  const SizedBox(height: Space.m),
                  TextFormField(
                    key: const Key('brandName'),
                    initialValue: _settings.brandKit.name,
                    maxLength: 60,
                    decoration: InputDecoration(labelText: s.brandName),
                    onChanged: (v) => _set(_settings.copyWith(brandKit: _settings.brandKit.copyWith(name: v))),
                  ),
                  TextFormField(
                    key: const Key('brandHandle'),
                    initialValue: _settings.brandKit.handle,
                    maxLength: 60,
                    decoration: InputDecoration(labelText: s.brandHandle, hintText: '@inkbeat'),
                    onChanged: (v) => _set(_settings.copyWith(brandKit: _settings.brandKit.copyWith(handle: v))),
                  ),
                  DropdownButtonFormField<String>(
                    key: Key('brandFont-${_settings.brandKit.font}'),
                    initialValue: fontByFamily(_settings.brandKit.font).family,
                    decoration: InputDecoration(labelText: s.font),
                    items: <DropdownMenuItem<String>>[
                      for (final f in bundledFonts)
                        DropdownMenuItem<String>(value: f.family, child: Text(f.family, style: TextStyle(fontFamily: f.family))),
                    ],
                    onChanged: (v) {
                      if (v != null) _set(_settings.copyWith(brandKit: _settings.brandKit.copyWith(font: v)));
                    },
                  ),
                  ColorRow(
                    label: s.textColor,
                    color: _settings.brandKit.textColor,
                    onChanged: (v) => _set(_settings.copyWith(brandKit: _settings.brandKit.copyWith(textColor: v))),
                  ),
                  ColorRow(
                    label: s.accentColor,
                    color: _settings.brandKit.accentColor,
                    onChanged: (v) => _set(_settings.copyWith(brandKit: _settings.brandKit.copyWith(accentColor: v))),
                  ),
                  ColorRow(
                    label: s.backgroundColor,
                    color: _settings.brandKit.backgroundColor,
                    onChanged: (v) => _set(_settings.copyWith(brandKit: _settings.brandKit.copyWith(backgroundColor: v))),
                  ),
                ]),
                const SizedBox(height: Space.l),
                section(s.storage, <Widget>[
                  Text(widget.services.portable ? s.portableMode : s.installedMode, style: t.bodyMedium),
                  const SizedBox(height: Space.m),
                  Text(s.projectsFolder, style: t.labelLarge?.copyWith(color: c.muted)),
                  const SizedBox(height: Space.xs),
                  SelectableText(root, style: t.bodyMedium),
                  if (Platform.isWindows) ...<Widget>[
                    const SizedBox(height: Space.m),
                    OutlinedButton.icon(
                      key: const Key('openProjectsFolder'),
                      onPressed: () async {
                        await Directory(root).create(recursive: true);
                        await Process.start('explorer.exe', <String>[root]);
                      },
                      icon: const Icon(Icons.folder_open_outlined),
                      label: Text(s.openFolder),
                    ),
                  ],
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
