import 'dart:io';
import 'dart:isolate';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart';

import 'about_screen.dart';
import 'app_services.dart';
import 'editor/editor_model.dart';
import 'editor/editor_screen.dart';
import 'folders.dart';
import 'help_screen.dart';
import 'logo.dart';
import 'settings.dart';
import 'settings_screen.dart';
import 'strings.dart';
import 'theme.dart';
import 'update/update_dialog.dart';
import 'update/updater.dart';

enum _ProjectAction { rename, duplicate, exportPackage, archive, restore, deleteForever, showFolder }

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, required this.services, required this.settings, required this.onSettingsChanged});

  final AppServices services;
  final AppSettings settings;
  final Future<void> Function(AppSettings next) onSettingsChanged;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  final TextEditingController _search = TextEditingController();
  List<ProjectSummary>? _items;
  bool _failed = false;
  bool _showArchive = false;
  String? _busy;
  ReleaseInfo? _update;

  ProjectStore get _store => widget.services.store;

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearch);
    _reload();
    if (widget.settings.checkUpdates && widget.services.fetchRelease != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdate());
    }
  }

  Future<void> _checkForUpdate() async {
    final fetch = widget.services.fetchRelease;
    if (fetch == null) return;
    ReleaseInfo? release;
    try {
      release = await fetch();
    } on Exception {
      return;
    }
    if (release == null || !mounted || !isNewer(release)) return;
    if (widget.settings.skippedVersion == release.version.toString()) return;
    setState(() => _update = release);
  }

  Future<void> _skipUpdate() async {
    final r = _update;
    if (r == null) return;
    setState(() => _update = null);
    await widget.onSettingsChanged(widget.settings.copyWith(skippedVersion: r.version.toString()));
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SettingsScreen(
        services: widget.services,
        settings: widget.settings,
        onChanged: widget.onSettingsChanged,
      ),
    ));
  }

  @override
  void dispose() {
    _search.removeListener(_onSearch);
    _search.dispose();
    super.dispose();
  }

  void _onSearch() => setState(() {});

  Future<void> _reload() async {
    try {
      final items = await _store.list();
      if (!mounted) return;
      setState(() {
        _items = items;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<T?> _guard<T>(String label, Future<T> Function() action, {required String failure}) async {
    setState(() => _busy = label);
    try {
      return await action();
    } catch (_) {
      if (mounted) _snack(failure);
      return null;
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _openEditor(Project project) async {
    final model = EditorModel(
      store: _store,
      project: project,
      analyzer: widget.services.analyzer,
      imageValidator: widget.services.imageValidator,
    );
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EditorScreen(model: model, brandKit: widget.settings.brandKit),
    ));
    await model.flush();
    final last = model.project;
    model.dispose();
    await _collectGarbage(last);
    await _reload();
  }

  Future<void> _collectGarbage(Project project) async {
    try {
      await _store.collectGarbage(project);
    } on FileSystemException {
      return;
    }
  }

  Future<void> _open(ProjectSummary summary) async {
    final s = S.of(context);
    final project = await _guard(s.opening, () async => (await _store.load(summary.id)).project, failure: s.brokenProject);
    if (project == null || !mounted) return;
    await _openEditor(project);
  }

  Future<void> _create() async {
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => _TitleDialog(
        heading: S.of(ctx).newProject,
        action: S.of(ctx).create,
        fieldKey: const Key('newProjectTitle'),
        actionKey: const Key('createProjectButton'),
      ),
    );
    if (title == null || !mounted) return;
    final project = await _store.create(title: title.trim());
    if (!mounted) return;
    await _openEditor(project);
  }

  Future<void> _rename(ProjectSummary item) async {
    final s = S.of(context);
    final title = await showDialog<String>(
      context: context,
      builder: (_) => _TitleDialog(
        heading: s.rename,
        action: s.save,
        initial: item.title,
        fieldKey: const Key('renameTitle'),
        actionKey: const Key('renameConfirm'),
      ),
    );
    if (title == null || !mounted) return;
    final text = title.trim();
    await _guard(s.saving, () async {
      final p = (await _store.load(item.id)).project;
      final layers = <Layer>[
        for (final l in p.layers)
          if (l.id == titleLayerId && l is TextLayer) l.copyWith(text: text) else l,
      ];
      await _store.save(p.copyWith(title: text, layers: layers));
    }, failure: s.saveFailed);
    await _reload();
  }

  Future<void> _duplicate(ProjectSummary item) async {
    final s = S.of(context);
    final copy = await _guard(s.duplicating, () => _store.duplicate(item.id, title: s.copyOf(item.title.isEmpty ? s.untitled : item.title)),
        failure: s.duplicateFailed);
    if (copy != null && mounted) _snack(s.duplicated);
    await _reload();
  }

  Future<void> _setArchived(ProjectSummary item, bool archived) async {
    final s = S.of(context);
    final r = await _guard(s.saving, () => _store.setArchived(item.id, archived), failure: s.saveFailed);
    if (r != null && mounted) _snack(archived ? s.archivedDone : s.restoredDone);
    await _reload();
  }

  Future<void> _deleteForever(ProjectSummary item) async {
    final s = S.of(context);
    final name = item.title.isEmpty ? s.untitled : item.title;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deleteForeverTitle),
        content: Text(s.deleteForeverBody(name)),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(s.cancel)),
          FilledButton(
            key: const Key('deleteForeverConfirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.deleteForever),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await _guard(s.deleting, () async {
      await _store.deletePermanently(item.id);
      return true;
    }, failure: s.deleteFailed);
    if (ok == true && mounted) _snack(s.deletedDone);
    await _reload();
  }

  Future<void> _exportPackage(ProjectSummary item) async {
    final s = S.of(context);
    final base = sanitizeFileName(item.title.trim().isEmpty ? 'InkBeat' : item.title.trim());
    final location = await getSaveLocation(
      suggestedName: '$base.$packageExtension',
      initialDirectory: documentsDirectory(),
      acceptedTypeGroups: <XTypeGroup>[XTypeGroup(label: s.packageType, extensions: const <String>[packageExtension])],
    );
    if (location == null || !mounted) return;
    var path = location.path;
    if (!path.toLowerCase().endsWith('.$packageExtension')) path = '$path.$packageExtension';
    final rootPath = _store.root.path;
    final id = item.id;
    final ok = await _guard(s.packing, () async {
      await _exportInBackground(rootPath, id, path);
      return true;
    }, failure: s.packageExportFailed);
    if (ok == true && mounted) _snack(s.packageSaved(path));
  }

  Future<void> _importPackage() async {
    final s = S.of(context);
    final file = await openFile(
      initialDirectory: documentsDirectory(),
      acceptedTypeGroups: <XTypeGroup>[XTypeGroup(label: s.packageType, extensions: const <String>[packageExtension])],
    );
    if (file == null || !mounted) return;
    final rootPath = _store.root.path;
    final path = file.path;
    String? problem;
    setState(() => _busy = s.unpacking);
    Project? imported;
    try {
      imported = await _importInBackground(rootPath, path);
    } on PackageException catch (e) {
      problem = e.message;
    } catch (e) {
      problem = '$e';
    } finally {
      if (mounted) setState(() => _busy = null);
    }
    if (!mounted) return;
    if (imported == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.packageImportFailed),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(s.packageImportFailedBody),
              const SizedBox(height: Space.s),
              SelectableText(problem ?? '', style: TextStyle(color: InkBeatThemeColors.of(ctx).muted)),
            ],
          ),
          actions: <Widget>[FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(s.close))],
        ),
      );
      return;
    }
    setState(() => _showArchive = false);
    _snack(s.packageImported(imported.title.isEmpty ? s.untitled : imported.title));
    await _reload();
  }

  Future<void> _showFolder(ProjectSummary item) async {
    if (!Platform.isWindows) return;
    await Process.start('explorer.exe', <String>[_store.projectDir(item.id).path]);
  }

  Future<void> _onAction(ProjectSummary item, _ProjectAction action) async {
    switch (action) {
      case _ProjectAction.rename:
        await _rename(item);
      case _ProjectAction.duplicate:
        await _duplicate(item);
      case _ProjectAction.exportPackage:
        await _exportPackage(item);
      case _ProjectAction.archive:
        await _setArchived(item, true);
      case _ProjectAction.restore:
        await _setArchived(item, false);
      case _ProjectAction.deleteForever:
        await _deleteForever(item);
      case _ProjectAction.showFolder:
        await _showFolder(item);
    }
  }

  String _date(DateTime? d) {
    if (d == null) return '';
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}.${two(l.month)}.${l.year} ${two(l.hour)}:${two(l.minute)}';
  }

  List<ProjectSummary> _visible(List<ProjectSummary> all) {
    final q = _search.text.trim().toLowerCase();
    return <ProjectSummary>[
      for (final i in all)
        if (i.archived == _showArchive)
          if (q.isEmpty || i.title.toLowerCase().contains(q) || i.artist.toLowerCase().contains(q)) i,
    ];
  }

  List<PopupMenuEntry<_ProjectAction>> _menu(S s, ProjectSummary item) {
    PopupMenuItem<_ProjectAction> entry(_ProjectAction a, IconData icon, String label, {Color? color}) =>
        PopupMenuItem<_ProjectAction>(
          key: Key('action-${a.name}'),
          value: a,
          child: Row(
            children: <Widget>[
              Icon(icon, size: 20, color: color),
              const SizedBox(width: Space.m),
              Flexible(child: Text(label, style: color == null ? null : TextStyle(color: color))),
            ],
          ),
        );
    final danger = InkBeatThemeColors.of(context).danger;
    return <PopupMenuEntry<_ProjectAction>>[
      if (item.isBroken) ...<PopupMenuEntry<_ProjectAction>>[
        if (Platform.isWindows) entry(_ProjectAction.showFolder, Icons.folder_open_outlined, s.showProjectFolder),
      ] else if (item.archived) ...<PopupMenuEntry<_ProjectAction>>[
        entry(_ProjectAction.restore, Icons.unarchive_outlined, s.restore),
        entry(_ProjectAction.exportPackage, Icons.ios_share_outlined, s.exportPackage),
        if (Platform.isWindows) entry(_ProjectAction.showFolder, Icons.folder_open_outlined, s.showProjectFolder),
        const PopupMenuDivider(),
        entry(_ProjectAction.deleteForever, Icons.delete_forever_outlined, s.deleteForever, color: danger),
      ] else ...<PopupMenuEntry<_ProjectAction>>[
        entry(_ProjectAction.rename, Icons.edit_outlined, s.rename),
        entry(_ProjectAction.duplicate, Icons.copy_all_outlined, s.duplicate),
        entry(_ProjectAction.exportPackage, Icons.ios_share_outlined, s.exportPackage),
        if (Platform.isWindows) entry(_ProjectAction.showFolder, Icons.folder_open_outlined, s.showProjectFolder),
        const PopupMenuDivider(),
        entry(_ProjectAction.archive, Icons.archive_outlined, s.archive),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final items = _items;
    final busy = _busy != null;
    final activeCount = items?.where((i) => !i.archived).length ?? 0;
    final archivedCount = items?.where((i) => i.archived).length ?? 0;
    final visible = items == null ? const <ProjectSummary>[] : _visible(items);

    Widget emptyCard(String text, Key key) => Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.xl),
            child: Text(text, key: key, style: t.bodyLarge?.copyWith(color: c.muted)),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: Space.l,
        title: Row(
          children: <Widget>[
            InkBeatLogo(size: 32, fill: isDark ? const Color(0xFF08090B) : c.text, stroke: c.muted),
            const SizedBox(width: Space.m),
            const Flexible(
              child: Text('INKBEAT',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 4)),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('helpButton'),
            tooltip: s.help,
            icon: const Icon(Icons.help_outline),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HelpScreen())),
          ),
          IconButton(
            key: const Key('aboutButton'),
            tooltip: s.about,
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
          ),
          IconButton(
            key: const Key('themeToggle'),
            tooltip: isDark ? s.themeToLight : s.themeToDark,
            icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: () => widget.onSettingsChanged(
              widget.settings.copyWith(themeMode: isDark ? ThemeMode.light : ThemeMode.dark),
            ),
          ),
          IconButton(
            key: const Key('settingsButton'),
            tooltip: s.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
          const SizedBox(width: Space.s),
        ],
        bottom: busy
            ? PreferredSize(
                preferredSize: const Size.fromHeight(4),
                child: Semantics(label: _busy, child: const LinearProgressIndicator(key: Key('projectsBusy'))),
              )
            : null,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView(
              key: const Key('projectsScroll'),
              padding: const EdgeInsets.all(Space.l),
              children: <Widget>[
                if (_update != null) ...<Widget>[
                  _UpdateBanner(
                    release: _update!,
                    onUpdate: () => showUpdateDialog(context, widget.services, _update!),
                    onLater: () => setState(() => _update = null),
                    onSkip: _skipUpdate,
                  ),
                  const SizedBox(height: Space.l),
                ],
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Space.l,
                  runSpacing: Space.m,
                  children: <Widget>[
                    Text(s.projects, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                    Wrap(
                      spacing: Space.m,
                      runSpacing: Space.s,
                      children: <Widget>[
                        OutlinedButton.icon(
                          key: const Key('importPackageButton'),
                          onPressed: busy ? null : _importPackage,
                          icon: const Icon(Icons.move_to_inbox_outlined),
                          label: Text(s.importPackage),
                        ),
                        FilledButton.icon(
                          key: const Key('newProjectButton'),
                          onPressed: busy ? null : _create,
                          icon: const Icon(Icons.add),
                          label: Text(s.newProject),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: Space.l),
                if (items != null && items.isNotEmpty) ...<Widget>[
                  Wrap(
                    spacing: Space.l,
                    runSpacing: Space.m,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420, minWidth: 220),
                        child: TextField(
                          key: const Key('projectSearch'),
                          controller: _search,
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Icons.search),
                            hintText: s.searchProjects,
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    key: const Key('clearSearch'),
                                    tooltip: s.clearSearch,
                                    icon: const Icon(Icons.close),
                                    onPressed: _search.clear,
                                  ),
                          ),
                        ),
                      ),
                      SegmentedButton<bool>(
                        key: const Key('archiveToggle'),
                        showSelectedIcon: false,
                        segments: <ButtonSegment<bool>>[
                          ButtonSegment<bool>(value: false, label: Text(s.activeProjects(activeCount))),
                          ButtonSegment<bool>(value: true, label: Text(s.archiveView(archivedCount))),
                        ],
                        selected: <bool>{_showArchive},
                        onSelectionChanged: (v) => setState(() => _showArchive = v.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.l),
                ],
                if (_failed)
                  Text(s.loadFailed, style: t.bodyLarge?.copyWith(color: c.danger))
                else if (items == null)
                  const Padding(
                    padding: EdgeInsets.all(Space.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (items.isEmpty)
                  emptyCard(s.noProjects, const Key('emptyProjects'))
                else if (visible.isEmpty)
                  emptyCard(
                    _search.text.trim().isNotEmpty ? s.nothingFound : (_showArchive ? s.archiveEmpty : s.allArchived),
                    const Key('emptyFiltered'),
                  )
                else
                  for (final item in visible)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.m),
                      child: Card(
                        child: ListTile(
                          key: Key('project-${item.id}'),
                          minVerticalPadding: Space.m,
                          leading: Icon(
                            item.isBroken
                                ? Icons.error_outline
                                : (item.archived ? Icons.inventory_2_outlined : Icons.movie_outlined),
                            color: item.isBroken ? c.danger : (item.archived ? c.muted : c.accent),
                          ),
                          title: Text(
                            item.isBroken ? s.brokenProject : (item.title.isEmpty ? s.untitled : item.title),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            <String>[
                              if (item.artist.isNotEmpty) item.artist,
                              if (item.updatedAt != null) s.updated(_date(item.updatedAt)),
                              if (item.recoveredFromBackup) s.recovered,
                            ].join(' · '),
                          ),
                          trailing: item.isBroken && !Platform.isWindows
                              ? null
                              : PopupMenuButton<_ProjectAction>(
                                  key: Key('projectMenu-${item.id}'),
                                  tooltip: s.projectActions,
                                  enabled: !busy,
                                  icon: const Icon(Icons.more_vert),
                                  onSelected: (a) => _onAction(item, a),
                                  itemBuilder: (_) => _menu(s, item),
                                ),
                          onTap: item.isBroken || busy ? null : () => _open(item),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _exportInBackground(String rootPath, String id, String path) =>
    Isolate.run(() => exportProjectPackage(ProjectStore(Directory(rootPath)), id, File(path)));

Future<Project> _importInBackground(String rootPath, String path) =>
    Isolate.run(() => importProjectPackage(ProjectStore(Directory(rootPath)), File(path)));

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({required this.release, required this.onUpdate, required this.onLater, required this.onSkip});

  final ReleaseInfo release;
  final VoidCallback onUpdate;
  final VoidCallback onLater;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    return Card(
      key: const Key('updateBanner'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: c.accent),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.system_update_alt_outlined, color: c.accent),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Text(s.updateAvailable(release.version.toString()),
                      style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: Space.s),
            Text(s.updateBannerBody, style: t.bodyMedium?.copyWith(color: c.muted)),
            const SizedBox(height: Space.m),
            Wrap(
              spacing: Space.s,
              runSpacing: Space.s,
              children: <Widget>[
                FilledButton(key: const Key('updateNow'), onPressed: onUpdate, child: Text(s.updateNow)),
                TextButton(key: const Key('updateLater'), onPressed: onLater, child: Text(s.later)),
                TextButton(key: const Key('updateSkip'), onPressed: onSkip, child: Text(s.skipVersion)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TitleDialog extends StatefulWidget {
  const _TitleDialog({
    required this.heading,
    required this.action,
    required this.fieldKey,
    required this.actionKey,
    this.initial = '',
  });

  final String heading;
  final String action;
  final String initial;
  final Key fieldKey;
  final Key actionKey;

  @override
  State<_TitleDialog> createState() => _TitleDialogState();
}

class _TitleDialogState extends State<_TitleDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(widget.heading),
      content: TextField(
        key: widget.fieldKey,
        controller: _controller,
        autofocus: true,
        maxLength: maxTextLength,
        decoration: InputDecoration(labelText: s.projectTitle),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.cancel)),
        FilledButton(
          key: widget.actionKey,
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.action),
        ),
      ],
    );
  }
}
