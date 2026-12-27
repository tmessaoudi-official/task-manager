import 'package:timezone/timezone.dart';

import 'nag_plan.dart';
import 'zone.dart';

/// How a reminder run ended (NAG-013). `broken` arrives with M2, whose Decide card asks about it.
enum RunOutcome { kept, late, cancelled, released, moved }

/// What ends a run: the task was completed, or dropped, or the due, the reminder or the item was changed or deleted.
enum RunEnd { done, drop, changed }

/// A reminder that comes at a time (REM-002); Moments arrive with M4. Deleted ones are left out.
class TimedReminder {
  const TimedReminder.relative(this.id, int this.offsetMin, {required this.updatedAt, this.level, this.enabled = true})
    : wall = null,
      zone = null;

  const TimedReminder.absolute(
    this.id,
    DateTime this.wall, {
    required this.updatedAt,
    this.zone,
    this.level,
    this.enabled = true,
  }) : offsetMin = null;

  final String id;

  /// Minutes relative to the due, or null for a date and time of its own.
  final int? offsetMin;

  /// The wall-clock time, carried in a UTC [DateTime], and its zone; null means the zone of the phone.
  final DateTime? wall;
  final Location? zone;

  /// Null means the level of the task.
  final NagLevel? level;
  final bool enabled;
  final DateTime updatedAt;

  /// The same time with a level of its own, or with that of the task when [level] is null.
  TimedReminder withLevel(NagLevel? level) => switch (offsetMin) {
    final offset? => TimedReminder.relative(id, offset, updatedAt: updatedAt, level: level, enabled: enabled),
    null => TimedReminder.absolute(id, wall!, updatedAt: updatedAt, zone: zone, level: level, enabled: enabled),
  };

  TimedReminder stamped(DateTime now, {String? id}) => switch (offsetMin) {
    final offset? => TimedReminder.relative(id ?? this.id, offset, updatedAt: now, level: level, enabled: enabled),
    null => TimedReminder.absolute(id ?? this.id, wall!, updatedAt: now, zone: zone, level: level, enabled: enabled),
  };
}

/// What the rules below need to know of a task.
class RemindedTask {
  const RemindedTask({
    required this.updatedAt,
    this.dueDate,
    this.dueMinute,
    this.dueZone,
    this.level = NagLevel.nudge,
    this.reminders = const [],
    this.open = true,
  });

  /// Midnight UTC of the calendar date; [dueMinute] is null when the task is due all day.
  final DateTime? dueDate;
  final int? dueMinute;

  /// Null means the zone of the phone.
  final Location? dueZone;
  final NagLevel level;
  final List<TimedReminder> reminders;

  /// Neither completed, dropped nor deleted.
  final bool open;
  final DateTime updatedAt;

  RemindedTask copyWith({bool? open, NagLevel? level, List<TimedReminder>? reminders, DateTime? updatedAt}) =>
      RemindedTask(
        dueDate: dueDate,
        dueMinute: dueMinute,
        dueZone: dueZone,
        level: level ?? this.level,
        reminders: reminders ?? this.reminders,
        open: open ?? this.open,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}

/// The settings that the rules read (section 2.3 of the spec), in minutes after midnight.
class RunSettings {
  const RunSettings({this.dayStart = 0, this.allDayReminder = 9 * 60, this.allDayReminderChanged});

  final int dayStart, allDayReminder;
  final DateTime? allDayReminderChanged;
}

/// How long after its time a Done still keeps a promise.
const _grace = Duration(minutes: 60);

/// One time at which one reminder comes, and what became of it: a row of `reminder_runs`.
class Run {
  const Run({
    required this.reminder,
    required this.key,
    required this.scheduledAt,
    required this.level,
    required this.promise,
    this.id,
    this.chainStart,
    this.hourFrom,
    this.outcome,
    this.endedAt,
    this.posted,
    this.snoozeCount = 0,
  });

  /// Null for a run that is not stored yet.
  final String? id;
  final String reminder;

  /// The wall-clock time of the reminder, `YYYY-MM-DDTHH:MM`. It never depends on a zone.
  final String key;
  final DateTime scheduledAt;

  /// Where the chain started again after a snooze.
  final DateTime? chainStart;

  /// Where the hour for a kept promise starts after a snooze pressed in the first one; null means [scheduledAt].
  final DateTime? hourFrom;
  final NagLevel level;

  /// Whether the run counts in the scores (`in_ledger`).
  final bool promise;

  /// Null while the run is live.
  final RunOutcome? outcome;
  final DateTime? endedAt;

  /// Whether native code has posted the current chain; null when it has no row for this run.
  final bool? posted;
  final int snoozeCount;

  bool get isLive => outcome == null;
  DateTime get start => chainStart ?? scheduledAt;

  /// This live run after Snooze was pressed [at] an instant: it comes again [until]. [rang] is the time at which it really
  /// came, when native code knows better (REM-011). Pressed in the first hour, it gives a new one (NAG-013).
  Run snoozed({required DateTime until, required DateTime at, DateTime? rang}) => copyWith(
    scheduledAt: rang,
    chainStart: until,
    hourFrom: at.isAfter((rang ?? scheduledAt).add(_grace)) ? null : until,
    snoozeCount: snoozeCount + 1,
  );

  Run copyWith({
    DateTime? scheduledAt,
    DateTime? chainStart,
    DateTime? hourFrom,
    RunOutcome? outcome,
    DateTime? endedAt,
    bool? posted,
    int? snoozeCount,
    NagLevel? level,
    bool? promise,
  }) => Run(
    id: id,
    reminder: reminder,
    key: key,
    scheduledAt: scheduledAt ?? this.scheduledAt,
    level: level ?? this.level,
    promise: promise ?? this.promise,
    chainStart: chainStart ?? this.chainStart,
    hourFrom: hourFrom ?? this.hourFrom,
    outcome: outcome ?? this.outcome,
    endedAt: endedAt ?? this.endedAt,
    posted: posted ?? this.posted,
    snoozeCount: snoozeCount ?? this.snoozeCount,
  );
}

/// What a scheduler pass and an ending do to the runs of one task at the instant [now], without repeats and Moments.
/// Undo (UIX-010) puts back the rows that the undone write ended; it is no rule of a pass.
class RunRules {
  RunRules(this.task, {required this.zone, required this.now, this.settings = const RunSettings()});

  final RemindedTask task;
  final Location zone;
  final RunSettings settings;
  final DateTime now;

  static const _ahead = Duration(days: 14);

  /// The due instant, which only step 0 of a reminder with offset 0 would have (NAG-018).
  late final DateTime? _due = task.dueDate == null ? null : relativeInstant(_dueWall!, 0, _dueZone);
  late final DateTime? _dueWall = task.dueDate?.add(Duration(minutes: task.dueMinute ?? settings.allDayReminder));
  Location get _dueZone => task.dueZone ?? zone;

  /// The runs after a pass (REM-003, NAG-018), those that changed as new objects and new ones without an id at the end.
  List<Run> pass(List<Run> before) {
    final runs = [for (final run in before) run.isLive ? _corrected(run) : run];
    for (final reminder in task.reminders) {
      final step0 = _step0(reminder);
      if (step0 == null || !task.open || !reminder.enabled) continue;
      final own = [
        for (final (index, run) in runs.indexed)
          if (run.reminder == reminder.id) (index, run),
      ];
      if (own.any((entry) => entry.$2.isLive)) continue;
      final same = own.where((entry) => entry.$2.key == step0.key).firstOrNull;
      if (same != null && !_canReturn(same.$2, reminder) || !_isWanted(reminder, step0.at)) continue;
      final run = _runOf(reminder, step0, id: same?.$2.id);
      same == null ? runs.add(run) : runs[same.$1] = run;
    }
    return runs;
  }

  /// The runs after the task ended or changed (REM-020, NAG-013): all live ones, or only those of [reminders].
  List<Run> end(List<Run> before, RunEnd end, {Set<String>? reminders}) => [
    for (final run in before)
      run.isLive && (reminders == null || reminders.contains(run.reminder))
          ? run.copyWith(outcome: _outcome(run, end), endedAt: now)
          : run,
  ];

  /// "This time has passed: no reminder will come" (UIX-006, TSK-010): the open task as saved now has reminders, all past
  /// or over for that time, and none of its [runs] is live, for a snoozed one still rings.
  bool timeHasPassed(List<Run> runs) {
    if (!task.open || runs.any((run) => run.isLive)) return false;
    var timed = false;
    for (final reminder in task.reminders) {
      final step0 = _step0(reminder);
      if (step0 == null || !reminder.enabled) continue;
      final same = runs.where((run) => run.reminder == reminder.id && run.key == step0.key).firstOrNull;
      if (step0.at.isAfter(now) && (same == null || _canReturn(same, reminder))) return false;
      timed = true;
    }
    return timed;
  }

  RunOutcome _outcome(Run run, RunEnd end) {
    if (end == RunEnd.done) return isEarly(run) || !now.isAfter(_keptUntil(run)) ? RunOutcome.kept : RunOutcome.late;
    if (run.scheduledAt.isAfter(now)) return RunOutcome.cancelled;
    return end == RunEnd.drop ? RunOutcome.released : RunOutcome.moved;
  }

  /// The last instant at which a Done keeps the promise. A whole day was promised until its logical day ends.
  DateTime _keptUntil(Run run) {
    final hour = (run.hourFrom ?? run.scheduledAt).add(_grace);
    if (!run.promise || task.dueDate == null || task.dueMinute != null) return hour;
    final dayEnd = toInstant(task.dueDate!.add(Duration(days: 1, minutes: settings.dayStart)), _dueZone);
    final last = dayEnd.subtract(const Duration(milliseconds: 1));
    return last.isAfter(hour) ? last : hour;
  }

  /// An early run made no promise and lies before the due (NAG-018).
  bool isEarly(Run run) => !run.promise && _due != null && run.scheduledAt.isBefore(_due);

  Run _corrected(Run run) {
    if (isEarly(run) && !now.isBefore(_due!) && run.start.isBefore(_due)) return _cancelled(run);
    if (run.posted ?? !run.scheduledAt.isAfter(now)) return run;
    if (run.chainStart != null) return run;
    final reminder = task.reminders.where((reminder) => reminder.id == run.reminder && reminder.enabled).firstOrNull;
    final step0 = reminder == null || !task.open ? null : _step0(reminder);
    if (step0 == null) return _cancelled(run);
    if (step0.key != run.key) return step0.at.isAfter(now) ? _cancelled(run) : run;
    final again = _runOf(reminder!, step0, id: run.id, posted: run.posted);
    final same = again.scheduledAt == run.scheduledAt && again.level == run.level && again.promise == run.promise;
    return same ? run : again;
  }

  Run _cancelled(Run run) => run.copyWith(outcome: RunOutcome.cancelled, endedAt: now);

  Run _runOf(TimedReminder reminder, ({String key, DateTime at}) step0, {String? id, bool? posted}) => Run(
    id: id,
    reminder: reminder.id,
    key: step0.key,
    scheduledAt: step0.at,
    level: _level(reminder),
    promise: _promises(reminder),
    posted: posted,
  );

  /// Whether the ended [run] may go live again now that its reminder is wanted at the same clock time: it ended before its
  /// time; or its time came and the user has set it again since, which only another zone can put ahead of now.
  bool _canReturn(Run run, TimedReminder reminder) {
    final outcome = run.outcome, ended = run.endedAt!;
    if (ended.isBefore(run.scheduledAt)) return outcome == RunOutcome.cancelled || outcome == RunOutcome.kept;
    return (outcome == RunOutcome.cancelled || outcome == RunOutcome.moved) &&
        _written(reminder).any((written) => !written.isBefore(ended));
  }

  /// When what decides about the time of [reminder] was last saved.
  Iterable<DateTime> _written(TimedReminder reminder) =>
      [reminder.updatedAt, task.updatedAt, if (task.dueMinute == null) settings.allDayReminderChanged].nonNulls;

  /// Whether step 0 lies within the next 14 days, or passed unseen because no pass has run since it was set.
  bool _isWanted(TimedReminder reminder, DateTime at) {
    if (at.isAfter(now)) return !at.isAfter(now.add(_ahead));
    if (_due != null && at.isBefore(_due) && !now.isBefore(_due)) return false; // early, and the due has come
    return _written(reminder).every(at.isAfter);
  }

  NagLevel _level(TimedReminder reminder) => reminder.level ?? task.level;

  /// NAG-018: one promise for each due, made by the first reminder that is neither early nor a whisper.
  bool _promises(TimedReminder reminder) {
    if (_level(reminder) == NagLevel.whisper) return false;
    final due = _due;
    if (due == null) return true;
    TimedReminder? first;
    for (final other in task.reminders) {
      final at = _step0(other)?.at;
      if (at == null || !other.enabled || _level(other) == NagLevel.whisper || at.isBefore(due)) continue;
      if (first == null || at.isBefore(_step0(first)!.at)) first = other;
    }
    return first?.id == reminder.id;
  }

  /// REM-002: the wall-clock time of step 0 as a key, and its instant; null when it counts from a due that is not there.
  ({String key, DateTime at})? _step0(TimedReminder reminder) {
    final offset = reminder.offsetMin;
    if (offset == null) return (key: _key(reminder.wall!), at: toInstant(reminder.wall!, reminder.zone ?? zone));
    final due = _dueWall;
    if (due == null) return null;
    return (key: _key(due.add(Duration(minutes: offset))), at: relativeInstant(due, offset, _dueZone));
  }

  static String _key(DateTime wall) => wall.toIso8601String().substring(0, 16);
}
