import 'package:timezone/timezone.dart';

import 'entry.dart';
import 'item_tree.dart';
import 'runs.dart';
import 'zone.dart';

/// How far back the scores look, in logical days with today included (chapter 7).
const _scoredDays = 90;

/// Whether a deleted item has no day left in Trash, so that [leftOf] says what becomes of it.
bool isPurgeDue(Entry entry, DateTime now) => entry.deletedAt != null && !isInTrash(entry.deletedAt, now);

/// What stays of an item that is deleted for good (DAT-005): nothing, or a row without a word of its text, for as long
/// as the scores still read one of its reminders.
Entry? leftOf(Entry entry, {required DateTime now, required Location zone, required int dayStart}) {
  final since = logicalDay(now, zone, dayStart: dayStart).subtract(const Duration(days: _scoredDays));
  bool counts(Run run) =>
      run.promise &&
      run.outcome != null &&
      run.outcome != RunOutcome.cancelled &&
      logicalDay(run.scheduledAt, zone, dayStart: dayStart).isAfter(since);
  final runs = [...entry.runs.where(counts)];
  if (runs.isEmpty) return null;
  final named = {for (final run in runs) run.reminder};
  return Entry(
    id: entry.id,
    title: '-', // not shown: the screens name it by what it is
    sortKey: entry.sortKey,
    isNote: entry.isNote,
    priority: entry.priority,
    runs: runs,
    completedAt: entry.completedAt,
    isDropped: entry.isDropped,
    deletedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    task: entry.task.copyWith(
      open: false,
      reminders: [...entry.task.reminders.where((reminder) => named.contains(reminder.id))],
    ),
  );
}
