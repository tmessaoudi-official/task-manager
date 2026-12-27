import 'package:timezone/timezone.dart';

import 'runs.dart';

enum _Kind { done, snooze, signal }

/// What the user pressed outside the app, or what native code reports: a row of `action_inbox` (REM-011).
class InboxAction {
  /// From a notification, or from the widget, which names no [run].
  const InboxAction.done(this.id, {required this.at, required String this.item, this.run})
    : _kind = _Kind.done,
      until = null,
      step0 = null;

  const InboxAction.snooze(
    this.id, {
    required this.at,
    required String this.run,
    required DateTime this.until,
    this.step0,
  }) : _kind = _Kind.snooze,
       item = null;

  /// `chain_ended` and `pass_needed`, which only ask for the pass that follows every drain.
  const InboxAction.signal(this.id, {required this.at})
    : _kind = _Kind.signal,
      item = null,
      run = null,
      until = null,
      step0 = null;

  final _Kind _kind;
  final String id;

  /// What was pressed, as `applied_actions` keeps it.
  String get name => _kind.name;

  /// The instant of the press.
  final DateTime at;
  final String? item, run;
  final DateTime? until;

  /// With the first snooze of a run, the time at which it rang: the plan that held it is replaced (REM-010).
  final DateTime? step0;
}

/// What native code knows of a run: a row of `run_state`.
class NativeRun {
  const NativeRun(this.id, {required this.step0, required this.snoozeCount});

  final String id;
  final DateTime step0;
  final int snoozeCount;
}

class DrainedItem {
  const DrainedItem({required this.task, required this.runs, this.completedAt});

  final RemindedTask task;
  final List<Run> runs;
  final DateTime? completedAt;
}

/// `refused` is logged: the action could not be applied any more. `repeated` was applied before a crash.
enum DrainEffect { none, completed, snoozed, refused, repeated }

/// The items that waiting actions name, and what those actions do to them (REM-011).
class Drain {
  Drain(this.items, {required this.zone, this.settings = const RunSettings(), this.applied = const {}});

  final Map<String, DrainedItem> items;
  final Location zone;
  final RunSettings settings;

  /// The ids in `applied_actions`.
  final Set<String> applied;

  /// First step: native code may have moved a floating reminder to a new zone, and the outcome is judged from the time at
  /// which it fired. The plan of a snoozed run starts at the snooze, so it says nothing about that time.
  Drain adopt(Iterable<NativeRun> states) {
    final step0 = {
      for (final state in states)
        if (state.snoozeCount == 0) state.id: state.step0,
    };
    return _with({
      for (final MapEntry(:key, value: item) in items.entries)
        key: DrainedItem(
          task: item.task,
          completedAt: item.completedAt,
          runs: [
            for (final run in item.runs)
              run.isLive && run.chainStart == null ? run.copyWith(scheduledAt: step0[run.id]) : run,
          ],
        ),
    });
  }

  /// The state after [action], to be written in one transaction with its id. Actions come oldest first.
  (Drain, DrainEffect) apply(InboxAction action) {
    if (applied.contains(action.id)) return (this, DrainEffect.repeated);
    final (changed, effect) = switch (action._kind) {
      _Kind.done => _done(action),
      _Kind.snooze => _snooze(action),
      _Kind.signal => (items, DrainEffect.none),
    };
    return (_with(changed, applied: {...applied, action.id}), effect);
  }

  (Map<String, DrainedItem>, DrainEffect) _done(InboxAction action) {
    final item = items[action.item], at = action.at;
    final completed = item?.runs.any(
      (run) => run.id == action.run && (run.outcome == RunOutcome.kept || run.outcome == RunOutcome.late),
    );
    if (item == null || !item.task.open || completed!) return (items, DrainEffect.refused);
    final stamp = at.isAfter(item.task.updatedAt) ? at : item.task.updatedAt;
    final after = DrainedItem(
      task: item.task.copyWith(open: false, updatedAt: stamp),
      completedAt: at,
      runs: RunRules(item.task, zone: zone, now: at, settings: settings).end(item.runs, RunEnd.done),
    );
    return ({...items, action.item!: after}, DrainEffect.completed);
  }

  (Map<String, DrainedItem>, DrainEffect) _snooze(InboxAction action) {
    for (final MapEntry(:key, value: item) in items.entries) {
      if (!item.task.open) continue;
      final index = item.runs.indexWhere((run) => run.id == action.run && run.isLive);
      if (index < 0) continue;
      final run = item.runs[index];
      final runs = [
        ...item.runs,
      ]..[index] = run.snoozed(until: action.until!, at: action.at, rang: run.chainStart == null ? action.step0 : null);
      return ({...items, key: DrainedItem(task: item.task, runs: runs)}, DrainEffect.snoozed);
    }
    return (items, DrainEffect.refused);
  }

  Drain _with(Map<String, DrainedItem> items, {Set<String>? applied}) =>
      Drain(items, zone: zone, settings: settings, applied: applied ?? this.applied);
}
