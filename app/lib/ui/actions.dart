import 'package:material_ui/material_ui.dart';

import '../domain/day_lists.dart';
import '../l10n/strings.g.dart';
import 'format.dart';
import 'session.dart';

/// Says what an action did and offers its Undo for 5 seconds, or without a limit for a screen reader (UIX-010).
void _report(ScaffoldMessengerState messenger, Session session, Strings strings, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(
    SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 5),
      persist: MediaQuery.accessibleNavigationOf(messenger.context),
      action: SnackBarAction(label: strings.undo, onPressed: session.undo),
    ),
  );

/// An edit in place has no message of its own; an older Undo would now take back the wrong thing.
void editQuietly(BuildContext context, VoidCallback edit) {
  ScaffoldMessenger.of(context).clearSnackBars();
  edit();
}

Future<void> toggleDone(BuildContext context, Session session, Entry entry) async {
  final messenger = ScaffoldMessenger.of(context), strings = Strings.of(context);
  if (entry.completedAt != null) {
    session.reopen(entry.id);
    return _report(messenger, session, strings, strings.reopened);
  }
  final open = session.openSubtasks(entry.id);
  final all = open == 0
      ? false
      : await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            content: Text(strings.subtasksToo(open)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: Text(strings.no)),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(strings.yes)),
            ],
          ),
        );
  if (all == null) return;
  session.complete(entry.id, all: all);
  _report(messenger, session, strings, strings.completed);
}

void delete(BuildContext context, Session session, Entry entry) {
  session.delete(entry.id);
  final strings = Strings.of(context);
  _report(ScaffoldMessenger.of(context), session, strings, strings.deleted);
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
