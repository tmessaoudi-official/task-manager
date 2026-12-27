import 'package:material_ui/material_ui.dart';

import '../domain/settings.dart';
import 'actions.dart';
import 'format.dart';
import 'lists.dart';
import 'session.dart';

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
  final _subtask = TextEditingController();

  Session get _session => widget.session;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _subtask.dispose();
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
            if (!entry.isNote)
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
              maxLength: 500,
              keyboardType: TextInputType.text,
              style: Theme.of(context).textTheme.titleLarge,
              decoration: InputDecoration(
                labelText: strings.fieldTitle,
                counterText: '',
                errorText: _title.text.trim().isEmpty ? strings.titleEmpty : null,
              ),
              onChanged: (text) {
                if (text.trim().isNotEmpty) _edit(() => _session.edit(entry.id, title: text.trim()));
                setState(() {});
              },
            ),
            const SizedBox(height: 8),
            if (!entry.isNote) ..._taskFields(context, entry),
            _projectField(context, entry),
            const SizedBox(height: 16),
            TextField(
              controller: _body,
              maxLines: null,
              minLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: strings.fieldBody, border: const OutlineInputBorder()),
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
          title: Text(reminderText(reminder.offsetMin ?? 0)),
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
      if (date != null)
        Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<int>(
            onSelected: (offset) => _edit(() => _session.addReminder(entry.id, offset)),
            itemBuilder: (_) => [
              for (final offset in const [0, -5, -15, -30, -60, -1440])
                if (!offsets.contains(offset)) PopupMenuItem(value: offset, child: Text(reminderText(offset))),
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
      if (entry.estimate case final minutes?)
        Padding(padding: const EdgeInsets.only(top: 12), child: Text(strings.estimate(format.length(minutes)))),
      const SizedBox(height: 8),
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
        final chosen = await showDialog<(String?,)>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(strings.project),
            children: [
              for (final (id, name) in [
                (null, strings.tabInbox),
                for (final MapEntry(key: id, value: name) in _session.projects.entries) (id, name),
              ])
                ListTile(
                  title: Text(name),
                  selected: id == entry.projectId,
                  trailing: id == entry.projectId ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(context, (id,)),
                ),
            ],
          ),
        );
        if (chosen != null && mounted) _edit(() => _session.moveTo(entry.id, chosen.$1));
      },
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
