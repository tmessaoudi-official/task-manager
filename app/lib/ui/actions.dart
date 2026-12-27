import 'package:material_ui/material_ui.dart';

import '../domain/day_lists.dart';
import '../l10n/strings.g.dart';
import 'dialogs.dart';
import 'format.dart';
import 'places.dart';
import 'session.dart';

/// Says what an action did and offers its Undo for 5 seconds, or without a limit for a screen reader (UIX-010).
/// Silent when it did nothing; that it could not be saved is said by the shell.
void _report(ScaffoldMessengerState messenger, Session session, Strings strings, String text) {
  if (!session.didIt) return;
  final action = session.action;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 5),
        persist: MediaQuery.accessibleNavigationOf(messenger.context),
        action: SnackBarAction(label: strings.undo, onPressed: () => session.undo(action)),
      ),
    );
}

/// An edit in place has no message of its own; an older Undo would now take back the wrong thing.
void editQuietly(BuildContext context, VoidCallback edit) {
  ScaffoldMessenger.of(context).clearSnackBars();
  edit();
}

Future<void> toggleDone(BuildContext context, Session session, Entry entry) async {
  final messenger = ScaffoldMessenger.of(context), strings = Strings.of(context);
  if (!entry.isOpen) {
    session.reopen(entry.id);
    return _report(messenger, session, strings, strings.reopened);
  }
  await complete(context, session, [entry]);
}

/// Each of these actions tells whether it was carried out.
Future<bool> complete(BuildContext context, Session session, List<Entry> entries) async {
  final messenger = ScaffoldMessenger.of(context), strings = Strings.of(context), ids = _ids(entries);
  final all = await _subtasksToo(context, session, ids, strings.subtasksToo);
  if (all == null) return false;
  session.completeAll(ids, subtasks: all);
  _report(messenger, session, strings, ids.length == 1 ? strings.completed : strings.bulkCompleted(ids.length));
  return !session.wasRefused;
}

List<String> _ids(List<Entry> entries) => [for (final entry in entries) entry.id];

Future<void> drop(BuildContext context, Session session, Entry entry) async {
  final messenger = ScaffoldMessenger.of(context), strings = Strings.of(context);
  final all = await _subtasksToo(context, session, [entry.id], strings.subtasksDropToo);
  if (all == null) return;
  session.drop(entry.id, all: all);
  _report(messenger, session, strings, strings.dropped);
}

/// Whether the open sub-tasks go along (TSK-004); null when the user goes back.
Future<bool?> _subtasksToo(
  BuildContext context,
  Session session,
  List<String> ids,
  String Function(int) question,
) async {
  final open = session.openSubtasksOf(ids), strings = Strings.of(context);
  if (open == 0) return false;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      content: Text(question(open)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(strings.no)),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(strings.yes)),
      ],
    ),
  );
}

/// Asks first, for there is no way back (TSK-014).
Future<void> deleteForever(BuildContext context, Session session, Entry entry) async {
  final messenger = ScaffoldMessenger.of(context), strings = Strings.of(context);
  final text = [
    strings.deleteForeverText(entry.title),
    if (session.stillCounts(entry.id)) strings.deleteForeverScores,
  ].join('\n\n');
  if (!await confirm(context, text: text, action: strings.deleteForever)) return;
  session.deleteForever(entry.id);
  if (!session.didIt) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(strings.deletedForever)));
}

bool delete(BuildContext context, Session session, List<Entry> entries) {
  session.deleteAll(_ids(entries));
  final strings = Strings.of(context), count = entries.length;
  _report(ScaffoldMessenger.of(context), session, strings, count == 1 ? strings.deleted : strings.bulkDeleted(count));
  return !session.wasRefused;
}

Future<bool> moveToProject(BuildContext context, Session session, List<Entry> entries) async {
  final messenger = ScaffoldMessenger.of(context), strings = Strings.of(context);
  final homes = {for (final entry in entries) entry.projectId};
  final chosen = await chooseProject(context, session, homes.length == 1 ? (homes.single,) : null);
  if (chosen == null) return false;
  final name = session.projects[chosen.$1] ?? strings.tabInbox;
  session.moveAllTo(_ids(entries), chosen.$1);
  final moved = entries.where((entry) => entry.projectId != chosen.$1).length;
  _report(messenger, session, strings, strings.bulkProject(moved, name));
  return !session.wasRefused;
}

/// A copy, and the way to take it back (UIX-005).
void duplicate(BuildContext context, Session session, Entry entry) {
  session.duplicate(entry.id);
  final strings = Strings.of(context);
  _report(ScaffoldMessenger.of(context), session, strings, strings.duplicated);
}

void restore(BuildContext context, Session session, Entry entry) {
  session.restore(entry.id);
  final strings = Strings.of(context);
  _report(ScaffoldMessenger.of(context), session, strings, strings.restored);
}

/// The one-tap days of TSK-010 and a calendar.
Future<bool> reschedule(BuildContext context, Session session, List<Entry> entries) async {
  final messenger = ScaffoldMessenger.of(context);
  final format = Format(context, session.days), strings = format.strings;
  final chosen = await showModalBottomSheet<(DateTime?,)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final MapEntry(key: choice, value: day) in session.days.choices.entries)
              ListTile(
                title: Text(format.choice(choice)),
                subtitle: session.days.wordOf(day) == null ? Text(format.day(day)) : null,
                onTap: () => Navigator.pop(context, (day,)),
              ),
            ListTile(
              leading: const Icon(Icons.calendar_month),
              title: Text(strings.pickDate),
              onTap: () => Navigator.pop(context, (null,)),
            ),
          ],
        ),
      ),
    ),
  );
  if (chosen == null) return false;
  final ids = _ids(entries);
  if (chosen.$1 case final day?) {
    session.moveAllToDay(ids, day);
  } else {
    if (!context.mounted) return false;
    final date = await pickDate(context, session, entries.length == 1 ? entries.single.task.dueDate : null);
    if (date == null) return false;
    session.moveAllToDate(ids, date);
  }
  if (!session.didIt) return !session.wasRefused;
  final moved = [
    for (final entry in entries)
      if (session[entry.id]! case final now when now.task.dueDate != entry.task.dueDate) now,
  ];
  final passed = moved.where(session.timeHasPassed).length;
  // The night can put one of them on another date than the rest: the message names the first day (DAT-008).
  final day = format.day(moved.map((entry) => entry.task.dueDate!).reduce((a, b) => b.isBefore(a) ? b : a));
  _report(
    messenger,
    session,
    strings,
    moved.length > 1
        ? [strings.bulkMovedTo(moved.length, day), if (passed > 0) strings.bulkPassed(passed)].join('. ')
        : passed > 0
        ? strings.passed
        : strings.movedTo(day),
  );
  return true;
}

Future<DateTime?> pickDate(BuildContext context, Session session, DateTime? date) async {
  final today = session.days.choices[DayChoice.today]!;
  final picked = await showDatePicker(
    context: context,
    initialDate: date ?? today,
    currentDate: today,
    firstDate: DateTime.utc(today.year - 1),
    lastDate: DateTime.utc(today.year + 20),
  );
  return picked == null ? null : DateTime.utc(picked.year, picked.month, picked.day);
}

Future<int?> pickMinute(BuildContext context, int minute) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
  );
  return picked == null ? null : picked.hour * 60 + picked.minute;
}
