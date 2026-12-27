import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/nag_plan.dart';
import '../domain/runs.dart' show TimedReminder;
import '../domain/settings.dart';
import 'actions.dart';
import 'dialogs.dart';
import 'format.dart';
import 'lists.dart';
import 'places.dart';
import 'session.dart';

/// Refuses what would make the text too long; nothing is cut, and what stands there stays (NTE-003).
class _Limit extends TextInputFormatter {
  _Limit(this.most, this.onRefused);

  final int most;
  final void Function(bool) onRefused;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    // As the database counts.
    final length = newValue.text.runes.length, refused = length > most && length > oldValue.text.runes.length;
    if (newValue.text != oldValue.text) onRefused(refused);
    return refused ? oldValue : newValue;
  }
}

/// A task or a note, edited in place (UIX-005, UIX-008). What changes is kept at once.
class TaskPage extends StatefulWidget {
  const TaskPage({super.key, required this.session, required this.id});

  final Session session;
  final String id;

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  late final _title = TextEditingController(text: _session[widget.id]!.title);
  late final _body = TextEditingController(text: _session[widget.id]!.body);
  final _subtask = TextEditingController(), _history = UndoHistoryController();
  var _titleTooLong = false, _bodyTooLong = false;

  Session get _session => widget.session;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _subtask.dispose();
    _history.dispose();
    super.dispose();
  }

  void _edit(VoidCallback edit) => editQuietly(context, edit);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final entry = _session[widget.id];
      if (entry == null || entry.deletedAt != null) return const Scaffold();
      final strings = Format(context, _session.days).strings;
      return Scaffold(
        appBar: AppBar(
          actions: [
            if (entry.isNote)
              ValueListenableBuilder(
                valueListenable: _history,
                builder: (_, history, _) => Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.undo),
                      tooltip: strings.undo,
                      onPressed: history.canUndo ? _history.undo : null,
                    ),
                    IconButton(
                      icon: const Icon(Icons.redo),
                      tooltip: strings.redo,
                      onPressed: history.canRedo ? _history.redo : null,
                    ),
                  ],
                ),
              )
            else
              TextButton.icon(
                icon: Icon(entry.isOpen ? Icons.check : Icons.undo),
                label: Text(entry.isOpen ? strings.complete : strings.reopen),
                onPressed: () => toggleDone(context, _session, entry),
              ),
            PopupMenuButton<void Function()>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                if (!entry.isNote && entry.isOpen)
                  PopupMenuItem(value: () => drop(context, _session, entry), child: Text(strings.drop)),
                if (!entry.isNote)
                  PopupMenuItem(value: () => duplicate(context, _session, entry), child: Text(strings.duplicate)),
                PopupMenuItem(
                  value: () {
                    Navigator.pop(context);
                    delete(context, _session, entry);
                  },
                  child: Text(strings.delete),
                ),
              ],
            ),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 48 + MediaQuery.paddingOf(context).bottom),
          children: [
            TextField(
              controller: _title,
              maxLines: null,
              inputFormatters: [_Limit(500, (refused) => setState(() => _titleTooLong = refused))],
              keyboardType: TextInputType.text,
              style: Theme.of(context).textTheme.titleLarge,
              decoration: InputDecoration(
                labelText: strings.fieldTitle,
                errorMaxLines: 3,
                errorText: _titleTooLong
                    ? strings.titleTooLong
                    : _title.text.trim().isEmpty
                    ? strings.titleEmpty
                    : null,
              ),
              onChanged: (text) {
                if (text.trim().isNotEmpty) _edit(() => _session.edit(entry.id, title: text.trim()));
                setState(() {});
              },
            ),
            const SizedBox(height: 8),
            if (!entry.isNote) ..._taskFields(context, entry),
            _projectField(context, entry),
            _tagField(context, entry),
            if (!entry.isNote) ..._priorityAndEstimate(context, entry),
            const SizedBox(height: 16),
            TextField(
              controller: _body,
              undoController: _history,
              inputFormatters: [_Limit(100000, (refused) => setState(() => _bodyTooLong = refused))],
              maxLines: null,
              minLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: strings.fieldBody,
                border: const OutlineInputBorder(),
                errorMaxLines: 3,
                errorText: _bodyTooLong ? strings.bodyTooLong : null,
              ),
              onChanged: (text) => _edit(() => _session.edit(entry.id, body: text)),
            ),
            if (!entry.isNote && entry.parentId == null) ..._subtasks(context, entry),
          ],
        ),
      );
    },
  );

  List<Widget> _taskFields(BuildContext context, Entry entry) {
    final format = Format(context, _session.days), strings = format.strings;
    final task = entry.task, date = task.dueDate, minute = task.dueMinute;
    final allDayAt = _session.setting(Setting.allDayReminder);
    final fires = _session.fires(entry);
    final offsets = {for (final reminder in task.reminders) reminder.offsetMin};
    String reminderText(int offset) => offset == 0
        ? minute == null
              ? strings.reminderDay(format.minute(allDayAt))
              : strings.reminderAt
        : strings.reminderBefore(format.length(-offset));
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.event),
        title: Text(date == null ? strings.noDue : format.day(date)),
        subtitle: Text(strings.due),
        trailing: date == null
            ? null
            : IconButton(
                icon: const Icon(Icons.close),
                tooltip: strings.removeDue,
                onPressed: () => _edit(() => _session.setDue(entry.id, null, null)),
              ),
        onTap: () => reschedule(context, _session, entry),
      ),
      if (date != null)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.schedule),
          title: Text(minute == null ? strings.allDay : format.minute(minute)),
          subtitle: Text(strings.time),
          trailing: minute == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: strings.removeTime,
                  onPressed: () => _edit(() => _session.setDue(entry.id, date, null)),
                ),
          onTap: () async {
            final picked = await pickMinute(context, minute ?? 9 * 60);
            if (picked != null && mounted) _edit(() => _session.setDue(entry.id, date, picked));
          },
        ),
      Heading(strings.reminders, inset: 0),
      if (task.reminders.isEmpty) Text(strings.silent),
      for (final reminder in task.reminders)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.notifications_outlined),
          title: Text(switch (reminder.offsetMin) {
            final offset? => reminderText(offset),
            null => format.moment(reminder.wall!),
          }),
          subtitle: reminder.level == null ? null : Text(format.level(reminder.level!)),
          onTap: () => _chooseReminderLevel(context, entry, reminder),
          trailing: IconButton(
            icon: const Icon(Icons.close),
            tooltip: strings.removeReminder,
            onPressed: () => _edit(() => _session.removeReminder(entry.id, reminder.id)),
          ),
        ),
      if (_session.timeHasPassed(entry)) Text(strings.passed, style: _errorStyle(context)),
      if (fires.isNotEmpty)
        Text(
          (fires.length == 1 ? strings.wouldComeOnce : strings.wouldCome)(
            [
              format.moment(fires.first),
              for (final (index, at) in fires.indexed.skip(1))
                at.day == fires[index - 1].day ? format.time(at) : format.moment(at),
            ].join(', '),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: PopupMenuButton<VoidCallback>(
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            if (date != null) ...[
              for (final offset in const [0, -5, -15, -30, -60, -1440])
                if (!offsets.contains(offset))
                  PopupMenuItem(
                    value: () => _edit(() => _session.addReminder(entry.id, offset)),
                    child: Text(reminderText(offset)),
                  ),
              PopupMenuItem(value: () => _reminderBefore(context, entry), child: Text(strings.reminderCustom)),
            ],
            PopupMenuItem(value: () => _reminderAt(context, entry), child: Text(strings.reminderOwn)),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add),
                const SizedBox(width: 8),
                Flexible(child: Text(strings.addReminder)),
              ],
            ),
          ),
        ),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.campaign_outlined),
        title: Text(format.level(task.level)),
        subtitle: Text(strings.level),
        onTap: () async {
          final chosen = await chooseOne(
            context,
            title: strings.level,
            values: {for (final level in NagLevel.values) level: format.level(level)},
            current: task.level,
          );
          if (chosen case (final level,)? when mounted) _edit(() => _session.setLevel(entry.id, level));
        },
      ),
    ];
  }

  Future<void> _reminderBefore(BuildContext context, Entry entry) async {
    final strings = Format(context, _session.days).strings;
    final minutes = await askLength(
      context,
      title: strings.reminderCustom,
      most: 28 * 1440,
      mostText: strings.mostBefore,
    );
    if (minutes == null || !mounted) return;
    if (_session[entry.id]!.task.reminders.any((reminder) => reminder.offsetMin == -minutes)) return;
    _edit(() => _session.addReminder(entry.id, -minutes));
  }

  Future<void> _reminderAt(BuildContext context, Entry entry) async {
    final date = await pickDate(context, _session, entry.task.dueDate);
    if (date == null || !context.mounted) return;
    final minute = await pickMinute(context, entry.task.dueMinute ?? 9 * 60);
    if (minute != null && mounted) _edit(() => _session.addReminderAt(entry.id, date.add(Duration(minutes: minute))));
  }

  Future<void> _chooseReminderLevel(BuildContext context, Entry entry, TimedReminder reminder) async {
    final format = Format(context, _session.days);
    final chosen = await chooseOne<NagLevel?>(
      context,
      title: format.strings.level,
      values: {
        null: format.strings.levelOfTask(format.level(entry.task.level)),
        for (final level in NagLevel.values) level: format.level(level),
      },
      current: reminder.level,
    );
    if (chosen case (final level,)? when mounted) {
      _edit(() => _session.setReminderLevel(entry.id, reminder.id, level));
    }
  }

  List<Widget> _priorityAndEstimate(BuildContext context, Entry entry) {
    final format = Format(context, _session.days), strings = format.strings;
    const own = -1;
    return [
      Heading(strings.priority, inset: 0),
      Wrap(
        spacing: 8,
        children: [
          for (final priority in const [1, 2, 3, 4])
            ChoiceChip(
              // not shown: the marks of UIX-004 are the same in every language
              label: Text(priority == 4 ? strings.priorityNone : 'P$priority'), // not shown: the mark of UIX-004
              selected: entry.priority == priority,
              onSelected: (_) => _edit(() => _session.edit(entry.id, priority: priority)),
            ),
        ],
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.hourglass_empty),
        title: Text(entry.estimate == null ? strings.estimateNone : format.length(entry.estimate!)),
        subtitle: Text(strings.estimateField),
        onTap: () async {
          final chosen = await chooseOne<int?>(
            context,
            title: strings.estimateField,
            values: {
              null: strings.estimateNone,
              for (final minutes in const [5, 10, 15, 30, 45, 60, 120, 240]) minutes: format.length(minutes),
              own: strings.custom,
            },
            current: entry.estimate,
          );
          if (chosen == null || !context.mounted) return;
          final minutes = chosen.$1 == own
              ? await askLength(context, title: strings.estimateField, most: 1440, mostText: strings.mostEstimate)
              : chosen.$1;
          if (minutes == null && chosen.$1 == own || !mounted) return;
          _edit(() => _session.setEstimate(entry.id, minutes));
        },
      ),
    ];
  }

  Widget _projectField(BuildContext context, Entry entry) {
    final strings = Format(context, _session.days).strings;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.folder_outlined),
      title: Text(_session.projects[entry.projectId] ?? strings.tabInbox),
      subtitle: Text(strings.project),
      onTap: () async {
        const added = ''; // no id is empty
        final chosen = await chooseOne<String?>(
          context,
          title: strings.project,
          values: {
            null: strings.tabInbox,
            // An archived project is offered to nobody but the item that is in it (TSK-005).
            for (final MapEntry(key: id, value: name) in _session.projects.entries)
              if (id == entry.projectId || !_session.archived.contains(id)) id: name,
            added: strings.newProject,
          },
          current: entry.projectId,
          icon: (id) => id == null
              ? const Icon(Icons.inbox)
              : id == added
              ? const Icon(Icons.add)
              : Icon(Icons.folder, color: colorOf(context, _session, id)),
        );
        if (chosen == null || !context.mounted) return;
        var id = chosen.$1;
        if (id == added) {
          final name = await askName(context, title: strings.newProject, names: _session.projects, isTag: false);
          if (name == null || !mounted) return;
          id = _session.addProject(name);
          if (!_session.didIt) return;
        }
        _edit(() => _session.moveTo(entry.id, id));
      },
    );
  }

  Widget _tagField(BuildContext context, Entry entry) {
    final strings = Format(context, _session.days).strings;
    return Wrap(
      spacing: 8,
      children: [
        for (final id in entry.tags)
          if (_session.tags[id] case final name?)
            InputChip(
              label: Text('@$name'),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              deleteButtonTooltipMessage: strings.removeTag(name),
              onDeleted: () => _edit(() => _session.removeTag(entry.id, id)),
            ),
        ActionChip(
          avatar: const Icon(Icons.add),
          label: Text(strings.addTag),
          materialTapTargetSize: MaterialTapTargetSize.padded,
          onPressed: () async {
            final name = await askName(
              context,
              title: strings.addTag,
              names: {
                for (final MapEntry(key: id, value: name) in _session.tags.entries)
                  if (!entry.tags.contains(id)) id: name,
              },
              isTag: true,
              known: true,
            );
            if (name != null && mounted) _edit(() => _session.addTag(entry.id, name));
          },
        ),
      ],
    );
  }

  List<Widget> _subtasks(BuildContext context, Entry entry) {
    final strings = Format(context, _session.days).strings;
    return [
      Heading(strings.subtasks, inset: 0),
      for (final sub in _session.subtasks(entry.id)) EntryRow(session: _session, entry: sub, nameParent: false),
      if (entry.isOpen)
        TextField(
          controller: _subtask,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: strings.addSubtask),
          onEditingComplete: () {},
          onSubmitted: (text) {
            final draft = _session.parse(text);
            if (draft.titleProblem != null) return;
            _edit(() => _session.capture([draft], parentId: entry.id));
            _subtask.clear();
          },
        ),
    ];
  }

  TextStyle _errorStyle(BuildContext context) => TextStyle(color: Theme.of(context).colorScheme.error);
}
