import 'package:material_ui/material_ui.dart';

import '../domain/day_lists.dart';
import '../l10n/strings.g.dart';
import 'dialogs.dart';
import 'format.dart';
import 'session.dart';

/// Says what an action did and offers its Undo for 5 seconds, or without a limit for a screen reader (UIX-010).
/// Silent when it did nothing; that it could not be saved is said by the shell.
void _report(ScaffoldMessengerState messenger, Session session, Strings strings, String text) {
  if (!session.didIt) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 5),
        persist: MediaQuery.accessibleNavigationOf(messenger.context),
        action: SnackBarAction(label: strings.undo, onPressed: session.undo),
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
  final all = await _subtasksToo(context, session, entry, strings.subtasksToo);
  if (all == null) return;
  session.complete(entry.id, all: all);
  _report(messenger, session, strings, strings.completed);
}

Future<void> drop(BuildContext context, Session session, Entry entry) async {
  final messenger = ScaffoldMessenger.of(context), strings = Strings.of(context);
  final all = await _subtasksToo(context, session, entry, strings.subtasksDropToo);
  if (all == null) return;
  session.drop(entry.id, all: all);
  _report(messenger, session, strings, strings.dropped);
}

/// Whether the open sub-tasks go along (TSK-004); null when the user goes back.
Future<bool?> _subtasksToo(BuildContext context, Session session, Entry entry, String Function(int) question) async {
  final open = session.openSubtasks(entry.id), strings = Strings.of(context);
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

void delete(BuildContext context, Session session, Entry entry) {
  session.delete(entry.id);
  final strings = Strings.of(context);
  _report(ScaffoldMessenger.of(context), session, strings, strings.deleted);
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
Future<void> reschedule(BuildContext context, Session session, Entry entry) async {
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
  if (chosen == null) return;
  if (chosen.$1 case final day?) {
    session.moveToDay(entry.id, day);
  } else {
    if (!context.mounted) return;
    final date = await pickDate(context, session, entry.task.dueDate);
    if (date == null) return;
    session.setDue(entry.id, date, entry.task.dueMinute);
  }
  final moved = session[entry.id]!;
  final due = moved.task.dueDate!;
  _report(
    messenger,
    session,
    strings,
    session.timeHasPassed(moved) ? strings.passed : strings.movedTo(format.day(due)),
  );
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
