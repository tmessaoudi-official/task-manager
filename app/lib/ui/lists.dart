import 'package:material_ui/material_ui.dart';

import '../domain/day_lists.dart';
import '../domain/health.dart';
import '../domain/item_tree.dart';
import '../domain/ports.dart';
import '../domain/settings.dart';
import '../domain/zone.dart';
import '../l10n/strings.g.dart';
import 'actions.dart';
import 'format.dart';
import 'selection.dart';
import 'session.dart';
import 'task_page.dart';

/// The colour of a priority, 3:1 against the page in both themes; the row also names it (UIX-015).
Color? priorityColor(BuildContext context, int priority) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (priority) {
    1 => dark ? const Color(0xFFFF8A80) : const Color(0xFFC62828),
    2 => dark ? const Color(0xFFFFB74D) : const Color(0xFFB45309),
    3 => dark ? const Color(0xFF90CAF9) : const Color(0xFF1565C0),
    _ => null,
  };
}

void openEntry(BuildContext context, Session session, Entry entry) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => TaskPage(session: session, id: entry.id),
  ),
);

/// A row of UIX-004: tick, title, one line of facts. A swipe right completes, a swipe left reschedules (TSK-010), and
/// the same is there for a tap.
class EntryRow extends StatelessWidget {
  const EntryRow({
    super.key,
    required this.session,
    required this.entry,
    this.nameParent = true,
    this.nameProject = true,
    this.handle,
  });

  final Session session;
  final Entry entry;

  /// Moves the row by hand, where the order is made by hand (TSK-011).
  final Widget? handle;

  /// Not where the page is named after it.
  final bool nameParent, nameProject;

  @override
  Widget build(BuildContext context) {
    final format = Format(context, session.days), strings = format.strings;
    final task = entry.task, isDone = entry.completedAt != null || entry.isDropped;
    final color = priorityColor(context, entry.priority);
    // A note shows how it begins, a task only that there is more to read (NTE-004, UIX-004).
    final preview = entry.isNote
        ? entry.body.split('\n').map((line) => line.trim()).firstWhere((line) => line.isNotEmpty, orElse: () => '')
        : '';
    final facts = [
      if (entry.priority < 4) 'P${entry.priority}', // not shown: the mark of UIX-004, the same in every language
      if (task.dueDate case final date?) format.due(date, task.dueMinute),
      if (nameProject) ?session.projects[entry.projectId],
      if (nameParent)
        if (session[entry.parentId ?? ''] case final parent?) strings.partOf(parent.title),
      for (final tag in session.tagNames(entry)) '@$tag',
      if (!entry.isNote && task.reminders.isNotEmpty && task.level != session.setting(Setting.defaultLevel))
        format.level(task.level),
      if (session.timeHasPassed(entry)) strings.passed,
    ];
    final selection = SelectionScope.of(context), isSelecting = selection?.ids.isNotEmpty ?? false;
    final isSelected = isSelecting && selection!.ids.contains(entry.id);
    final row = ListTile(
      selected: isSelected,
      selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
      selectedColor: Theme.of(context).colorScheme.onSecondaryContainer,
      onLongPress: selection == null ? null : () => selection.toggle(entry.id),
      leading: isSelecting
          ? SizedBox.square(dimension: 48, child: Icon(isSelected ? Icons.check_circle : Icons.circle_outlined))
          : entry.isNote
          ? const SizedBox.square(dimension: 48, child: Icon(Icons.notes))
          : entry.isDropped
          ? IconButton(
              icon: const Icon(Icons.do_not_disturb_on_outlined),
              tooltip: strings.reopen,
              onPressed: () => toggleDone(context, session, entry),
            )
          : Checkbox(
              value: isDone,
              semanticLabel: isDone ? strings.reopen : strings.complete,
              side: BorderSide(color: color ?? Theme.of(context).colorScheme.outline, width: 2),
              activeColor: color,
              onChanged: (_) => toggleDone(context, session, entry),
            ),
      title: Text(
        entry.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: isDone ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
      ),
      subtitle: entry.isNote
          ? facts.isEmpty && preview.isEmpty
                ? null
                : Text(
                    [preview, facts.join(' · ')].where((line) => line.isNotEmpty).join('\n'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  )
          : facts.isEmpty && entry.body.isEmpty
          ? null
          : Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: facts.join(' · ')),
                  if (entry.body.isNotEmpty)
                    const WidgetSpan(
                      child: Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.notes, size: 16)),
                    ),
                ],
              ),
            ),
      trailing: entry.isNote || isDone || isSelecting
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (session.days.hasBell(session.listed(entry)))
                  Icon(
                    Icons.notifications_active,
                    semanticLabel: strings.bell,
                    color: Theme.of(context).colorScheme.error,
                  ),
                IconButton(
                  icon: const Icon(Icons.edit_calendar_outlined),
                  tooltip: strings.reschedule,
                  onPressed: () => reschedule(context, session, [entry]),
                ),
                ?handle,
              ],
            ),
      contentPadding: const EdgeInsets.only(left: 4, right: 4),
      onTap: () => isSelecting ? selection!.toggle(entry.id) : openEntry(context, session, entry),
    );
    if (entry.isNote || isDone || isSelecting) return row;
    return Dismissible(
      key: ValueKey(entry.id),
      background: _swipe(context, Icons.check, Alignment.centerLeft),
      secondaryBackground: _swipe(context, Icons.edit_calendar_outlined, Alignment.centerRight),
      confirmDismiss: (direction) async {
        await (direction == DismissDirection.startToEnd
            ? toggleDone(context, session, entry)
            : reschedule(context, session, [entry]));
        return false;
      },
      child: row,
    );
  }

  Widget _swipe(BuildContext context, IconData icon, Alignment side) => ColoredBox(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Align(
      alignment: side,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Icon(icon, color: Theme.of(context).colorScheme.onSecondaryContainer),
      ),
    ),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.inset = 16});

  final String text;
  final double inset;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(inset, 16, 16, 4),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    ),
  );
}

class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
    child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
  );
}

/// Room for the add button under the last row.
const listEnd = SizedBox(height: 96);

/// The groups of TSK-008.
class TodayList extends StatelessWidget {
  const TodayList({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context), groups = session.today;
    return CustomScrollView(
      slivers: [
        SliverList.list(
          children: [
            if (session.isExample) _ExampleNote(session: session) else _Obstacle(session: session),
            if (groups.isEmpty) Empty(strings.todayEmpty),
          ],
        ),
        for (final MapEntry(key: group, value: tasks) in groups.entries)
          if (group == TodayGroup.done)
            SliverToBoxAdapter(
              child: ExpansionTile(
                key: const PageStorageKey(TodayGroup.done),
                title: Text(strings.groupDone(tasks.length)),
                children: [for (final task in tasks) _row(task)],
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: Heading(switch (group) {
                TodayGroup.overdue => strings.groupOverdue,
                TodayGroup.timed => strings.groupTimed,
                TodayGroup.allDay => strings.groupAllDay,
                TodayGroup.unanswered || TodayGroup.done => strings.groupUnanswered,
              }),
            ),
            if (group == TodayGroup.allDay)
              // The other groups go by the clock. Here priority comes first, so a row moves among its equals only.
              for (final priority in {for (final task in tasks) task.priority})
                OrderedRows(
                  session: session,
                  entries: [
                    for (final task in tasks)
                      if (task.priority == priority) session[task.id]!,
                  ],
                  withSubtasks: false,
                )
            else
              SliverList.list(children: [for (final task in tasks) _row(task)]),
          ],
        const SliverToBoxAdapter(child: listEnd),
      ],
    );
  }

  Widget _row(ListedTask task) => EntryRow(session: session, entry: session[task.id]!);
}

/// Says on the first screen that this is an example, and what its clock shows.
class _ExampleNote extends StatelessWidget {
  const _ExampleNote({required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final format = Format(context, session.days), strings = format.strings;
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.onTertiaryContainer),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.exampleNote),
              if (session.ahead > Duration.zero)
                Text(
                  strings.exampleClock(format.fullMoment(session.wallNow)),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What stands in the way of the reminders, with the button that leads to the remedy (REM-016).
class _Obstacle extends StatelessWidget {
  const _Obstacle({required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context), colors = Theme.of(context).colorScheme;
    final (text, screen) = switch (session.obstacle) {
      FixIt.notificationsOff => (strings.fixNotifications, PhoneScreen.notifications),
      FixIt.channelBlocked => (strings.fixChannel, PhoneScreen.notifications),
      FixIt.noExactAlarms => (strings.fixExact, PhoneScreen.exactAlarms),
      FixIt.heldBack => (strings.fixHeldBack, PhoneScreen.app),
      _ when session.notArmed => (strings.notArmed, null),
      _ => (null, null),
    };
    if (text == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: TextStyle(color: colors.onErrorContainer)),
            if (screen == null)
              const SizedBox(height: 8)
            else
              TextButton(
                style: TextButton.styleFrom(foregroundColor: colors.onErrorContainer),
                onPressed: () => session.phone!.openScreen(screen),
                child: Text(strings.openSettings),
              ),
          ],
        ),
      ),
    );
  }
}

/// When each reminder came, the latest first (REM-014).
class DeliveryLog extends StatefulWidget {
  const DeliveryLog({super.key, required this.session});

  final Session session;

  @override
  State<DeliveryLog> createState() => _DeliveryLogState();
}

class _DeliveryLogState extends State<DeliveryLog> {
  late final Future<List<Delivery>> _deliveries = widget.session.phone!.deliveries();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _deliveries,
    builder: (context, snapshot) {
      final session = widget.session, format = Format(context, session.days), strings = format.strings;
      final deliveries = snapshot.data;
      if (deliveries == null) return const SizedBox.shrink();
      return ListView(
        children: [
          if (deliveries.isEmpty) Empty(strings.logEmpty),
          for (final delivery in deliveries)
            ListTile(
              title: Text(session.titleOfRun(delivery.run) ?? strings.logGone),
              subtitle: Text(
                [
                  format.moment(toWall(delivery.planned, session.zone)),
                  _lateness(delivery.fired.difference(delivery.planned), format),
                ].join(' · '),
              ),
            ),
          listEnd,
        ],
      );
    },
  );

  static String _lateness(Duration late, Format format) => late <= const Duration(seconds: 5)
      ? format.strings.logOnTime
      : format.strings.logLate(
          late < const Duration(minutes: 1)
              ? format.strings.seconds(late.inSeconds)
              : format.length(late.inMinutes < 60 ? late.inMinutes : late.inHours * 60),
        );
}

/// The rows, each with its open sub-tasks under it.
List<Widget> entryRows(
  Session session,
  List<Entry> entries, {
  bool nameProject = true,
  bool nameParent = true,
  bool withSubtasks = true,
  Widget? handle,
}) => [
  for (final entry in entries) ...[
    EntryRow(session: session, entry: entry, nameProject: nameProject, nameParent: nameParent, handle: handle),
    if (withSubtasks && entry.isOpen)
      for (final sub in session.subtasks(entry.id))
        if (sub.isOpen)
          Padding(
            padding: const EdgeInsets.only(left: 32),
            child: EntryRow(session: session, entry: sub, nameParent: false, nameProject: nameProject),
          ),
  ],
];

/// Rows whose order is made by hand: by dragging the handle, or with one tap from its menu (TSK-011, WCAG 2.5.7).
class OrderedRows extends StatelessWidget {
  const OrderedRows({
    super.key,
    required this.session,
    required this.entries,
    this.nameProject = true,
    this.nameParent = true,
    this.withSubtasks = true,
  });

  final Session session;
  final List<Entry> entries;
  final bool nameProject, nameParent;

  /// Whether open sub-tasks stand under their parent; in Today each has a row of its own.
  final bool withSubtasks;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context), ids = [for (final entry in entries) entry.id];
    void move(int from, int to) => editQuietly(context, () => session.reorder(ids, from, to));
    Widget handle(int row) => ReorderableDragStartListener(
      index: row,
      child: PopupMenuButton<int>(
        icon: const Icon(Icons.drag_handle),
        tooltip: strings.moveRow(entries[row].title),
        onSelected: (to) => move(row, to),
        itemBuilder: (_) => [
          if (row > 0) PopupMenuItem(value: row - 1, child: Text(strings.moveUp)),
          if (row < ids.length - 1) PopupMenuItem(value: row + 1, child: Text(strings.moveDown)),
        ],
      ),
    );
    return SliverReorderableList(
      itemCount: ids.length,
      onReorderItem: move,
      proxyDecorator: (child, _, _) => Material(elevation: 6, child: child),
      itemBuilder: (context, row) => Material(
        key: ValueKey(ids[row]),
        type: MaterialType.transparency,
        child: Column(
          children: entryRows(
            session,
            [entries[row]],
            nameProject: nameProject,
            nameParent: nameParent,
            withSubtasks: withSubtasks,
            handle: ids.length > 1 ? handle(row) : null,
          ),
        ),
      ),
    );
  }
}

class EntryList extends StatelessWidget {
  const EntryList({super.key, required this.session, required this.entries, required this.empty});

  final Session session;
  final List<Entry> entries;
  final String empty;

  @override
  Widget build(BuildContext context) =>
      ListView(children: [if (entries.isEmpty) Empty(empty), ...entryRows(session, entries), listEnd]);
}

/// A page of Browse that follows the session.
class SessionPage extends StatelessWidget {
  const SessionPage({super.key, required this.session, required this.title, required this.body, this.actions});

  final Session session;
  final String title;
  final Widget Function(BuildContext) body;
  final List<Widget> Function(BuildContext)? actions;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => SelectionScaffold(
      session: session,
      appBar: AppBar(title: Text(title), actions: actions?.call(context)),
      body: body(context),
    ),
  );
}

class UpcomingList extends StatelessWidget {
  const UpcomingList({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final format = Format(context, session.days), groups = session.upcoming;
    return ListView(
      children: [
        if (groups.isEmpty) Empty(format.strings.upcomingEmpty),
        for (final group in groups) ...[
          Heading(
            group.first == group.last
                ? format.day(group.first)
                : '${format.day(group.first)} – ${format.day(group.last)}',
          ),
          for (final task in group.tasks) EntryRow(session: session, entry: session[task.id]!),
        ],
        listEnd,
      ],
    );
  }
}

class TrashList extends StatelessWidget {
  const TrashList({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context), trash = session.trash;
    return ListView(
      children: [
        if (trash.isEmpty) Empty(strings.trashEmpty),
        for (final entry in trash)
          ListTile(
            title: Text(entry.title),
            subtitle: Text(strings.daysLeft(daysLeftInTrash(entry.deletedAt!, session.now))),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(onPressed: () => restore(context, session, entry), child: Text(strings.restore)),
                IconButton(
                  icon: const Icon(Icons.delete_forever_outlined),
                  tooltip: strings.deleteForever,
                  onPressed: () => deleteForever(context, session, entry),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
