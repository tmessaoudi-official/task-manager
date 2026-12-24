import 'runs.dart';

/// What one action wrote on one task, kept while its Undo is offered (UIX-010).
class TaskUndo {
  const TaskUndo({required this.before, required this.after, required this.runsBefore, required this.runsAfter});

  /// The task and its runs just before the action, and just after it, before the pass that follows.
  final RemindedTask before, after;
  final List<Run> runsBefore, runsAfter;

  /// The task and its runs as if the action had not happened. A pass has to follow.
  (RemindedTask, List<Run>) apply(RemindedTask task, List<Run> runs, {required DateTime now}) {
    // From a notification, since the action.
    final completedSince = after.open && !task.open;
    final old = {for (final run in runsBefore) run.id: run};
    final written = {
      for (final (index, run) in runsBefore.indexed)
        if (!identical(run, runsAfter[index])) run.id,
    };
    Run undone(Run run) {
      final before = old[run.id];
      if (before != null && written.contains(run.id)) return completedSince && before.isLive ? run : before;
      if (before != null && before.isLive) {
        // It stays as it is, but a pass may have judged it by the undone state, and never corrects a run that has fired.
        return run.outcome == RunOutcome.cancelled && !completedSince
            ? before.copyWith(chainStart: run.chainStart, snoozeCount: run.snoozeCount)
            : run.copyWith(level: before.level, promise: before.promise);
      }
      return run.isLive ? run.copyWith(outcome: RunOutcome.cancelled, endedAt: now) : run;
    }

    return (
      completedSince ? before.copyWith(open: false, updatedAt: task.updatedAt) : before,
      [for (final run in runs) undone(run)],
    );
  }
}
