import 'package:material_ui/material_ui.dart';

import '../domain/names.dart';
import '../l10n/strings.g.dart';
import 'actions.dart' show editQuietly;
import 'dialogs.dart';
import 'lists.dart';
import 'selection.dart';
import 'session.dart';

/// The colour of a project, 3:1 against the page in both themes. Its name always stands beside it (UIX-015).
Color projectColor(Brightness brightness, ProjectColor color) {
  final (light, dark) = switch (color) {
    ProjectColor.slate => (0xFF546E7A, 0xFFB0BEC5),
    ProjectColor.red => (0xFFC62828, 0xFFFF8A80),
    ProjectColor.orange => (0xFFC2410C, 0xFFFFAB91),
    ProjectColor.amber => (0xFF8D6E00, 0xFFFFD54F),
    ProjectColor.green => (0xFF2E7D32, 0xFFA5D6A7),
    ProjectColor.teal => (0xFF00796B, 0xFF80CBC4),
    ProjectColor.blue => (0xFF1565C0, 0xFF90CAF9),
    ProjectColor.violet => (0xFF6A1B9A, 0xFFCE93D8),
    ProjectColor.pink => (0xFFAD1457, 0xFFF48FB1),
  };
  return Color(brightness == Brightness.dark ? dark : light);
}

Color colorOf(BuildContext context, Session session, String projectId) =>
    projectColor(Theme.of(context).brightness, session.colors[projectId] ?? ProjectColor.slate);

String _colorName(Strings strings, ProjectColor color) => switch (color) {
  ProjectColor.slate => strings.colorSlate,
  ProjectColor.red => strings.colorRed,
  ProjectColor.orange => strings.colorOrange,
  ProjectColor.amber => strings.colorAmber,
  ProjectColor.green => strings.colorGreen,
  ProjectColor.teal => strings.colorTeal,
  ProjectColor.blue => strings.colorBlue,
  ProjectColor.violet => strings.colorViolet,
  ProjectColor.pink => strings.colorPink,
};

/// Another project, a new one or the Inbox (null); null as a whole when the user goes back.
Future<(String?,)?> chooseProject(BuildContext context, Session session, (String?,)? current) async {
  const added = ''; // no id is empty
  final strings = Strings.of(context);
  final chosen = await chooseOne<String?>(
    context,
    title: strings.project,
    values: {
      null: strings.tabInbox,
      // An archived project is offered to nobody but the item that is in it (TSK-005).
      for (final MapEntry(key: id, value: name) in session.projects.entries)
        if (id == current?.$1 || !session.archived.contains(id)) id: name,
      added: strings.newProject,
    },
    current: current == null ? added : current.$1,
    icon: (id) => switch (id) {
      null => const Icon(Icons.inbox),
      added => const Icon(Icons.add),
      _ => Icon(Icons.folder, color: colorOf(context, session, id)),
    },
  );
  if (chosen == null || chosen.$1 != added) return chosen;
  if (!context.mounted) return null;
  final name = await askName(context, title: strings.newProject, names: session.projects, isTag: false);
  if (name == null) return null;
  final id = session.addProject(name);
  return session.didIt ? (id,) : null;
}

/// Browse → Projects, or → Archived projects (TSK-005, UIX-011).
class ProjectList extends StatelessWidget {
  const ProjectList({super.key, required this.session, this.archived = false});

  final Session session;
  final bool archived;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final shown = [
      for (final MapEntry(key: id, value: name) in session.projects.entries)
        if (session.archived.contains(id) == archived) (id, name),
    ];
    return ListView(
      children: [
        if (shown.isEmpty) Empty(archived ? strings.archivedEmpty : strings.projectsEmpty),
        for (final (id, name) in shown)
          ListTile(
            leading: Icon(archived ? Icons.archive_outlined : Icons.folder, color: colorOf(context, session, id)),
            title: Text(name),
            subtitle: Text(strings.projectOpen(session.openInProject(id))),
            onTap: () => _open(context, ProjectPage(session: session, id: id)),
          ),
        if (!archived)
          ListTile(
            leading: const Icon(Icons.add),
            title: Text(strings.newProject),
            onTap: () async {
              final name = await askName(context, title: strings.newProject, names: session.projects, isTag: false);
              if (name != null && context.mounted) editQuietly(context, () => session.addProject(name));
            },
          ),
        listEnd,
      ],
    );
  }
}

/// Browse → Tags (TSK-006, UIX-011).
class TagList extends StatelessWidget {
  const TagList({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final tags = session.tags.entries.toList()..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    return ListView(
      children: [
        if (tags.isEmpty) Empty(strings.tagsEmpty),
        for (final MapEntry(key: id, value: name) in tags)
          ListTile(
            leading: const Icon(Icons.sell_outlined),
            title: Text(name),
            subtitle: Text(strings.projectOpen(session.openWithTag(id))),
            onTap: () => _open(context, TagPage(session: session, id: id)),
          ),
        listEnd,
      ],
    );
  }
}

void _open(BuildContext context, Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

PopupMenuItem<VoidCallback> _item(String text, VoidCallback action) => PopupMenuItem(value: action, child: Text(text));

/// The open tasks and the notes of a project (TSK-005, NTE-004).
class ProjectPage extends StatelessWidget {
  const ProjectPage({super.key, required this.session, required this.id});

  final Session session;
  final String id;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final name = session.projects[id], strings = Strings.of(context);
      if (name == null) return const Scaffold();
      final isArchived = session.archived.contains(id);
      return SelectionScaffold(
        session: session,
        appBar: AppBar(
          title: Text(name),
          actions: [
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                _item(strings.rename, () => _rename(context)),
                _item(strings.color, () => _color(context)),
                _item(
                  isArchived ? strings.unarchive : strings.archive,
                  () => editQuietly(context, () => session.setArchived(id, value: !isArchived)),
                ),
                _item(strings.delete, () => _delete(context)),
              ],
            ),
          ],
        ),
        body: _Items(
          session: session,
          tasks: session.ofProject(id),
          notes: session.notesOf(id),
          title: isArchived ? strings.archived : null,
          nameProject: false,
        ),
      );
    },
  );

  Future<void> _rename(BuildContext context) async {
    final strings = Strings.of(context);
    final name = await askName(context, title: strings.rename, names: session.projects, by: id, isTag: false);
    if (name != null && context.mounted) editQuietly(context, () => session.renameProject(id, name));
  }

  Future<void> _color(BuildContext context) async {
    final strings = Strings.of(context);
    final brightness = Theme.of(context).brightness;
    final chosen = await chooseOne(
      context,
      title: strings.color,
      values: {for (final color in ProjectColor.values) color: _colorName(strings, color)},
      current: session.colors[id] ?? ProjectColor.slate,
      icon: (color) => Icon(Icons.circle, color: projectColor(brightness, color)),
    );
    if (chosen case (final color,)? when context.mounted) editQuietly(context, () => session.setColor(id, color));
  }

  Future<void> _delete(BuildContext context) async {
    final strings = Strings.of(context), navigator = Navigator.of(context), count = session.itemsOf(id);
    // Written before: while the question closes, the project is gone already.
    final text = [
      strings.deleteProjectText(session.projects[id]!),
      if (count > 0) strings.deleteProjectItems(count),
    ].join('\n\n');
    final deleteItems = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(strings.cancel)),
          if (count > 0) TextButton(onPressed: () => Navigator.pop(context, true), child: Text(strings.toTrash)),
          FilledButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(count > 0 ? strings.toInbox : strings.delete),
          ),
        ],
      ),
    );
    if (deleteItems == null || !context.mounted) return;
    editQuietly(context, () => session.deleteProject(id, deleteItems: deleteItems));
    if (session.didIt) navigator.pop();
  }
}

/// The open tasks and the notes with a tag (TSK-006, NTE-004).
class TagPage extends StatelessWidget {
  const TagPage({super.key, required this.session, required this.id});

  final Session session;
  final String id;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final name = session.tags[id], strings = Strings.of(context);
      if (name == null) return const Scaffold();
      return SelectionScaffold(
        session: session,
        appBar: AppBar(
          title: Text('@$name'),
          actions: [
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                _item(strings.rename, () => _rename(context)),
                _item(strings.delete, () => _delete(context)),
              ],
            ),
          ],
        ),
        body: _Items(session: session, tasks: session.ofTag(id), notes: session.notesTagged(id)),
      );
    },
  );

  Future<void> _rename(BuildContext context) async {
    final strings = Strings.of(context);
    final name = await askName(context, title: strings.rename, names: session.tags, by: id, isTag: true);
    if (name != null && context.mounted) editQuietly(context, () => session.renameTag(id, name));
  }

  Future<void> _delete(BuildContext context) async {
    final strings = Strings.of(context), navigator = Navigator.of(context);
    if (!await confirm(context, text: strings.deleteTagText(session.tags[id]!), action: strings.delete)) return;
    if (!context.mounted) return;
    editQuietly(context, () => session.deleteTag(id));
    if (session.didIt) navigator.pop();
  }
}

class _Items extends StatelessWidget {
  const _Items({required this.session, required this.tasks, required this.notes, this.title, this.nameProject = true});

  final Session session;
  final List<Entry> tasks, notes;
  final String? title;
  final bool nameProject;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    return CustomScrollView(
      slivers: [
        SliverList.list(
          children: [if (title case final title?) Heading(title), if (tasks.isEmpty) Empty(strings.projectEmpty)],
        ),
        OrderedRows(session: session, entries: tasks, nameProject: nameProject),
        SliverList.list(
          children: [
            if (notes.isNotEmpty) Heading(strings.notes),
            ...entryRows(session, notes, nameProject: nameProject),
            listEnd,
          ],
        ),
      ],
    );
  }
}
