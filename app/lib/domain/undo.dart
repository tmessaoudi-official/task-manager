import 'runs.dart';

/// What was there before one action on one task, kept while its Undo is offered (UIX-010).
class TaskUndo {
  TaskUndo({required this.before, required this.after, required this.runs})
    : assert(runs.every((run) => run.id != null), 'only stored runs can be put back');

  /// The task just before the action, and just after it.
  final RemindedTask before, after;

  /// All its runs just before the action.
  final List<Run> runs;

  /// The task and its runs as if the action had not happened. A pass has to follow.
  (RemindedTask, List<Run>) apply(RemindedTask task, List<Run> runs, {required DateTime now}) {
    // From a notification, since the action.
    final completedSince = after.open && !task.open;
    final old = {for (final run in this.runs) run.id: run};
    Run undone(Run run) {
      final before = old[run.id];
      if (before == null) return run.isLive ? run.copyWith(outcome: RunOutcome.cancelled, endedAt: now) : run;
      if (!before.isLive) return before;
      // A pass may have judged the run by the undone state, and it never corrects a run that has fired.
      if (completedSince) return run.copyWith(level: before.level, promise: before.promise);
      return before.copyWith(chainStart: run.chainStart, hourFrom: run.hourFrom, snoozeCount: run.snoozeCount);
    }

    return (
      completedSince ? before.copyWith(open: false, updatedAt: task.updatedAt) : before,
      [for (final run in runs) undone(run)],
    );
  }
}
