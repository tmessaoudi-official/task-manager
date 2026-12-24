import 'package:timezone/timezone.dart';

import 'zone.dart';

/// What the lists by day need to know of a task that is open or completed; dropped and deleted ones are not listed.
class ListedTask {
  const ListedTask({
    required this.id,
    required this.sortKey,
    this.priority = 4,
    this.dueDate,
    this.dueMinute,
    this.dueZone,
    this.liveRunAt,
    this.completedAt,
    this.inArchivedProject = false,
  });

  final String id, sortKey;

  /// 1 is the highest, 4 is none.
  final int priority;

  /// Midnight UTC of the calendar date; [dueMinute] is null when the task is due all day.
  final DateTime? dueDate;
  final int? dueMinute;

  /// Null means the zone of the phone.
  final Location? dueZone;

  /// When the first live run of the task comes or came: the earliest `reminder_runs.scheduled_at`.
  final DateTime? liveRunAt;

  /// Null means open.
  final DateTime? completedAt;
  final bool inArchivedProject;
}

/// The groups of Today in the order of the screen (TSK-008).
enum TodayGroup { overdue, timed, allDay, unanswered, done }

/// The one-tap choices of Reschedule (TSK-010) in the order of the menu.
enum DayChoice { today, tomorrow, weekend, nextWeek }

/// The words shown in place of a date (UIX-016).
enum DayWord { yesterday, today, tomorrow }

/// One day of Upcoming, or one week after the seven single days (TSK-009).
typedef UpcomingGroup = ({DateTime first, DateTime last, List<ListedTask> tasks});

/// The lists that go by the logical day (DAT-008) at the instant [now], seen from the [zone] of the phone.
class DayLists {
  DayLists({required this.now, required this.zone, this.dayStart = 0, this.weekStart = DateTime.monday});

  final DateTime now;
  final Location zone;

  /// Minutes after midnight, and a weekday as [DateTime.weekday] counts them.
  final int dayStart, weekStart;

  static const _singleDays = 7;

  late final DateTime _today = _dayOf(now);

  /// The groups of Today that hold a task. A task is in the first group that fits.
  Map<TodayGroup, List<ListedTask>> today(Iterable<ListedTask> tasks) {
    final groups = <TodayGroup, List<_Entry>>{};
    for (final entry in tasks.map(_entryOf)) {
      final group = _groupOf(entry);
      if (group != null) (groups[group] ??= []).add(entry);
    }
    return {
      for (final group in TodayGroup.values)
        if (groups[group] case final entries?)
          group: _sorted(entries, switch (group) {
            TodayGroup.unanswered => (a, b) => a.task.liveRunAt!.compareTo(b.task.liveRunAt!),
            TodayGroup.done => (a, b) => b.task.completedAt!.compareTo(a.task.completedAt!),
            _ => _byDue,
          }),
    };
  }

  /// The open tasks due after today, by day and then by week. Days and weeks without a task are left out.
  List<UpcomingGroup> upcoming(Iterable<ListedTask> tasks) {
    final groups = <DateTime, List<_Entry>>{};
    for (final entry in tasks.map(_entryOf)) {
      final day = entry.day;
      if (day != null && _isListedOpen(entry.task) && day.isAfter(_today)) (groups[_startOf(day)] ??= []).add(entry);
    }
    return [
      for (final first in groups.keys.toList()..sort())
        (first: first, last: _endOf(first), tasks: _sorted(groups[first]!, _byDue)),
    ];
  }

  /// Whether a reminder of [task] has rung and waits for an answer.
  bool hasBell(ListedTask task) => task.liveRunAt != null && !task.liveRunAt!.isAfter(now);

  /// What Reschedule offers, with the logical day that each choice names. On Saturday and Sunday the weekend is here.
  Map<DayChoice, DateTime> get choices => {
    DayChoice.today: _today,
    DayChoice.tomorrow: _today.add(const Duration(days: 1)),
    if (_today.weekday < DateTime.saturday)
      DayChoice.weekend: _today.add(Duration(days: DateTime.saturday - _today.weekday)),
    DayChoice.nextWeek: weekOf(_today, weekStart).add(const Duration(days: 7)),
  };

  /// The due date that puts [task] under the logical day [day] when its time of day stays (TSK-010): the first date on
  /// which that time comes at or after the start of the day.
  DateTime dueDateOn(DateTime day, ListedTask task) {
    if (task.dueMinute == null) return day;
    final start = toInstant(day.add(Duration(minutes: dayStart)), zone);
    var date = day.subtract(const Duration(days: 1));
    while (_dueOn(date, task).isBefore(start)) {
      date = date.add(const Duration(days: 1));
    }
    return date;
  }

  TodayGroup? _groupOf(_Entry entry) {
    final (:task, :day, :at) = entry;
    final rings = hasBell(task);
    if (task.completedAt != null) return _dayOf(task.completedAt!) == _today ? TodayGroup.done : null;
    if (!_isListedOpen(task) && !rings) return null; // what rings can be found (TSK-005)
    if (day != null && day.isBefore(_today)) return TodayGroup.overdue;
    if (day == _today) return at == null ? TodayGroup.allDay : TodayGroup.timed;
    return rings ? TodayGroup.unanswered : null;
  }

  bool _isListedOpen(ListedTask task) => task.completedAt == null && !task.inArchivedProject;

  late final DateTime _firstWeek = _today.add(const Duration(days: _singleDays + 1));

  /// The first day of the group of Upcoming that holds [day].
  DateTime _startOf(DateTime day) {
    if (day.isBefore(_firstWeek)) return day;
    final week = weekOf(day, weekStart);
    return week.isBefore(_firstWeek) ? _firstWeek : week;
  }

  DateTime _endOf(DateTime first) =>
      first.isBefore(_firstWeek) ? first : weekOf(first, weekStart).add(const Duration(days: 6));

  /// The word for the calendar date [date], or null when the date itself is shown.
  DayWord? wordOf(DateTime date) => switch (date.difference(_today).inDays) {
    -1 => DayWord.yesterday,
    0 => DayWord.today,
    1 => DayWord.tomorrow,
    _ => null,
  };

  DateTime _dayOf(DateTime instant) => logicalDay(instant, zone, dayStart: dayStart);

  DateTime _dueOn(DateTime date, ListedTask task) =>
      toInstant(date.add(Duration(minutes: task.dueMinute!)), task.dueZone ?? zone);

  _Entry _entryOf(ListedTask task) {
    final date = task.dueDate;
    if (date == null || task.dueMinute == null) return (task: task, day: date, at: null);
    final at = _dueOn(date, task);
    return (task: task, day: _dayOf(at), at: at);
  }
}

/// A task with the logical day it is due on, and the instant when it has a time.
typedef _Entry = ({ListedTask task, DateTime? day, DateTime? at});

/// Day by day, and inside a day those with a time first.
int _byDue(_Entry a, _Entry b) {
  final day = a.day!.compareTo(b.day!);
  if (day != 0) return day;
  return switch ((a.at, b.at)) {
    (final x?, final y?) => x.compareTo(y),
    (final x, final y) => (x == null ? 1 : 0) - (y == null ? 1 : 0),
  };
}

/// By [order]; what is equal by it goes by priority, then by hand (DAT-009).
List<ListedTask> _sorted(List<_Entry> entries, Comparator<_Entry> order) {
  entries.sort((a, b) {
    for (final compare in [
      () => order(a, b),
      () => a.task.priority.compareTo(b.task.priority),
      () => a.task.sortKey.compareTo(b.task.sortKey),
    ]) {
      final result = compare();
      if (result != 0) return result;
    }
    return a.task.id.compareTo(b.task.id);
  });
  return [for (final entry in entries) entry.task];
}
