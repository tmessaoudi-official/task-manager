import 'package:timezone/timezone.dart';

import 'nag_plan.dart';
import 'runs.dart';

/// A reminder that counts from the due of a task that has none (DAT-010, invariants 2 and 3).
class ReminderWithoutDue implements Exception {
  const ReminderWithoutDue();
}

/// What an edit does to a task, its reminders and its runs, to be written in one transaction. A pass has to follow.
///
/// Where nothing changes, the very objects given come back, and nothing is to be recorded.
class TaskEdit {
  const TaskEdit(this.task, this.runs, {required this.zone, required this.now});

  final RemindedTask task;
  final List<Run> runs;
  final Location zone;
  final DateTime now;

  /// Another due, or none (TSK-007). [automatic] is the id for the reminder that comes with a due time (REM-004); null
  /// while the setting is off.
  (RemindedTask, List<Run>) due(DateTime? date, int? minute, {Location? dueZone, String? automatic}) {
    if (date == task.dueDate && minute == task.dueMinute && dueZone == task.dueZone) return (task, runs);
    final counting = {
      for (final reminder in task.reminders)
        if (reminder.offsetMin != null) reminder.id,
    };
    final wanted =
        automatic != null &&
        minute != null &&
        task.dueMinute == null &&
        !task.reminders.any((reminder) => reminder.offsetMin == 0);
    return (
      RemindedTask(
        dueDate: date,
        dueMinute: minute,
        dueZone: dueZone,
        level: task.level,
        open: task.open,
        updatedAt: now,
        reminders: [
          for (final reminder in task.reminders)
            if (date != null || reminder.offsetMin == null) reminder,
          if (wanted) TimedReminder.relative(automatic, 0, updatedAt: now),
        ],
      ),
      _end(counting),
    );
  }

  /// Another level (NAG-002). A reminder that has come keeps the one it came with.
  (RemindedTask, List<Run>) level(NagLevel level) =>
      level == task.level ? (task, runs) : (task.copyWith(level: level, updatedAt: now), runs);

  /// The reminders as the editor leaves them (REM-020). Those that changed are stamped.
  (RemindedTask, List<Run>) reminders(List<TimedReminder> next) {
    if (task.dueDate == null && next.any((reminder) => reminder.offsetMin != null)) throw const ReminderWithoutDue();
    final old = {for (final reminder in task.reminders) reminder.id: reminder};
    final ended = {...old.keys};
    var same = next.length == old.length;
    final stamped = <TimedReminder>[];
    for (final reminder in next) {
      final before = old[reminder.id];
      final sameTime =
          before != null &&
          before.offsetMin == reminder.offsetMin &&
          before.wall == reminder.wall &&
          before.zone == reminder.zone;
      if (sameTime && reminder.enabled) ended.remove(reminder.id);
      final untouched = sameTime && before.enabled == reminder.enabled && before.level == reminder.level;
      same = same && untouched;
      stamped.add(untouched ? before : reminder.stamped(now));
    }
    return same ? (task, runs) : (task.copyWith(reminders: stamped, updatedAt: now), _end(ended));
  }

  List<Run> _end(Set<String> reminders) =>
      RunRules(task, zone: zone, now: now).end(runs, RunEnd.changed, reminders: reminders);
}
