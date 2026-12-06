import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart';

import 'about_screen.dart';
import 'app_services.dart';
import 'editor/editor_model.dart';
import 'editor/editor_screen.dart';
import 'logo.dart';
import 'strings.dart';
import 'theme.dart';

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key, required this.services, required this.onToggleTheme});

  final AppServices services;
  final void Function(Brightness current) onToggleTheme;

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  List<ProjectSummary>? _items;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final items = await widget.services.store.list();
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

  Future<void> _openEditor(Project project) async {
    final model = EditorModel(
      store: widget.services.store,
      project: project,
      analyzer: widget.services.analyzer,
      imageValidator: widget.services.imageValidator,
    );
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => EditorScreen(model: model),
    ));
    await model.flush();
    model.dispose();
    await _reload();
  }

  Future<void> _open(ProjectSummary summary) async {
    final result = await widget.services.store.load(summary.id);
    if (!mounted) return;
    await _openEditor(result.project);
  }

  Future<void> _create() async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) => const _NewProjectDialog(),
    );
    if (title == null || !mounted) return;
    final project = await widget.services.store.create(title: title.trim());
    if (!mounted) return;
    await _openEditor(project);
  }

  String _date(DateTime? d) {
    if (d == null) return '';
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}.${two(l.month)}.${l.year} ${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final items = _items;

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
            key: const Key('aboutButton'),
            tooltip: s.about,
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutScreen())),
          ),
          IconButton(
            key: const Key('themeToggle'),
            tooltip: isDark ? s.themeToLight : s.themeToDark,
            icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: () => widget.onToggleTheme(brightness),
          ),
          const SizedBox(width: Space.s),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: ListView(
              padding: const EdgeInsets.all(Space.l),
              children: <Widget>[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Space.l,
                  runSpacing: Space.m,
                  children: <Widget>[
                    Text(s.projects, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                    FilledButton.icon(
                      key: const Key('newProjectButton'),
                      onPressed: _create,
                      icon: const Icon(Icons.add),
                      label: Text(s.newProject),
                    ),
                  ],
                ),
                const SizedBox(height: Space.l),
                if (_failed)
                  Text(s.loadFailed, style: t.bodyLarge?.copyWith(color: c.danger))
                else if (items == null)
                  const Padding(
                    padding: EdgeInsets.all(Space.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (items.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.xl),
                      child: Text(s.noProjects, key: const Key('emptyProjects'), style: t.bodyLarge?.copyWith(color: c.muted)),
                    ),
                  )
                else
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.m),
                      child: Card(
                        child: ListTile(
                          key: Key('project-${item.id}'),
                          minVerticalPadding: Space.m,
                          leading: Icon(item.isBroken ? Icons.error_outline : Icons.movie_outlined,
                              color: item.isBroken ? c.danger : c.accent),
                          title: Text(
                            item.isBroken ? s.brokenProject : (item.title.isEmpty ? s.untitled : item.title),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            <String>[
                              if (item.updatedAt != null) s.updated(_date(item.updatedAt)),
                              if (item.recoveredFromBackup) s.recovered,
                            ].join(' · '),
                          ),
                          trailing: item.isBroken ? null : const Icon(Icons.chevron_right),
                          onTap: item.isBroken ? null : () => _open(item),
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

class _NewProjectDialog extends StatefulWidget {
  const _NewProjectDialog();

  @override
  State<_NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<_NewProjectDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      title: Text(s.newProject),
      content: TextField(
        key: const Key('newProjectTitle'),
        controller: _controller,
        autofocus: true,
        maxLength: maxTextLength,
        decoration: InputDecoration(labelText: s.projectTitle),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.cancel)),
        FilledButton(
          key: const Key('createProjectButton'),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(s.create),
        ),
      ],
    );
  }
}
