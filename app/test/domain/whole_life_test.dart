import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/drain.dart';
import 'package:nagdone/domain/runs.dart';
import 'package:nagdone/domain/task_edit.dart';
import 'package:nagdone/domain/zone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart';

/// Every rule about reminders at once: a task lives for days, and what rings is compared, minute by minute, with a plain
/// count of what should. Undo is not here (undo_test.dart compares it with a world without the action), nor are zones.
/// An edit silences what it ends at once, also when the pass comes late; docs/resume/reminder_model.py has the stale alarm.
void main() {
  initializeTimeZones();

  test('PRD-002, REM-003, REM-011, REM-020: every reminder rings once, on time, and nothing else does', () {
    final happened = <String, int>{};
    for (var round = 0; round < 20000; round++) {
      final life = _Life(Random(round), happened)..play();
      expect(life.rang, life.expected, reason: 'round $round:\n${life.story.join('\n')}');
    }
    for (final what in [
      'late pass',
      'crash',
      'snooze',
      'done outside',
      'reopen',
      'due',
      'reminders',
      'ring',
      'overdue',
    ]) {
      expect(happened[what] ?? 0, greaterThan(1000), reason: what);
    }
  });
}

final _paris = getLocation('Europe/Paris');
final _day0 = DateTime.utc(2026, 12, 2);

/// Minutes count from the first midnight. What the user does happens half a minute after a possible alarm.
DateTime _alarm(int minute) => toInstant(_day0.add(Duration(minutes: minute)), _paris);
int _minute(DateTime instant) => instant.difference(_alarm(0)).inMinutes;

/// The row that native code keeps for a run.
class _Row {
  _Row(this.reminder, this.step0, this.start, {required this.posted});

  final String reminder;
  final int step0;
  int start, snoozes = 0;
  bool posted;
}

class _Life {
  _Life(this.random, this.happened);

  final Random random;
  final Map<String, int> happened;
  final story = <String>[];
  int minute = 0, ids = 0;
  DateTime get now => _alarm(minute).add(const Duration(seconds: 30));

  // The app, and native code.
  RemindedTask task = RemindedTask(updatedAt: _alarm(0));
  List<Run> runs = [];
  Set<String> applied = {};
  final inbox = <InboxAction>[];
  final rows = <String, _Row>{};
  final fired = <String, int>{};
  final rang = <(int, String)>{};

  // What the user asked for: the due and the reminders in minutes, never read back from the app.
  bool open = true;
  int? due;
  bool timed = false;
  Map<String, _Wish> wishes = {};

  // What should ring: `unmade` reminders wait for a pass, `owed` ones have missed their time meanwhile.
  final expected = <(int, String)>{}, unmade = <String>{}, owed = <String>{};
  final snoozed = <String, int>{};
  bool doneOutside = false;

  void play() {
    for (var step = 0; step < 14; step++) {
      switch (random.nextInt(8)) {
        case 0:
          pass();
        case 1 || 2 when rows.values.any((row) => row.posted):
          press();
        case _:
          pass();
          act();
          random.nextInt(4) > 0 ? pass() : count('late pass');
      }
      for (var left = random.nextInt(400); left > 0; left--) {
        tick();
      }
    }
    pass();
  }

  void count(String what) {
    happened[what] = (happened[what] ?? 0) + 1;
    story.add('$minute $what');
  }

  // What should happen, in plain minutes.

  int? timeOf(String id) => switch (wishes[id]) {
    _Wish(enabled: true, :final offset?) => open ? due! + offset : null,
    _Wish(enabled: true, :final at?) => open ? at : null,
    _ => null,
  };

  void tick() {
    minute++;
    for (final id in wishes.keys) {
      if (timeOf(id) == minute) unmade.contains(id) ? owed.add(id) : expect_(id);
      if (snoozed[id] == minute) expect_(id);
    }
    for (final MapEntry(key: id, value: row) in rows.entries) {
      if (!row.posted && row.start == minute) ring(id, row);
    }
  }

  void expect_(String reminder) => expected.add((minute, reminder));

  void ring(String id, _Row row) {
    row.posted = true;
    fired[id] = minute;
    if (!rang.add((minute, row.reminder))) rang.add((minute, '${row.reminder} twice'));
    count('ring');
  }

  // The app: draining, then a pass, then native code takes the set of live runs.

  void pass() {
    if (doneOutside) {
      open = doneOutside = false;
      snoozed.clear();
    }
    drain();
    if (inbox.isNotEmpty && random.nextInt(4) == 0) {
      count('crash'); // before the acknowledgement
      drain();
    }
    inbox.clear();
    // A crash must not apply an action twice: both sides have counted the same snoozes.
    for (final run in runs.where((run) => run.isLive && rows.containsKey(run.id))) {
      expect(run.snoozeCount, rows[run.id]!.snoozes, reason: story.join('\n'));
    }
    // These lives never meet a live run of another time or without a row; runs_test.dart has those.
    for (final run in runs.where((run) => run.isLive)) {
      expect(
        (timeOf(run.reminder), rows.containsKey(run.id)),
        (_minute(run.scheduledAt), true),
        reason: story.join('\n'),
      );
    }
    for (final id in owed) {
      final at = timeOf(id);
      if (at == null || due != null && at < due! && due! <= minute) continue; // an early one has nothing more to tell
      expect_(id);
      count('overdue');
    }
    owed.clear();
    unmade.clear();

    runs = [
      for (final run in RunRules(
        task,
        zone: _paris,
        now: now,
      ).pass([for (final run in runs) run.copyWith(posted: rows[run.id]?.posted)]))
        run.id == null ? _stored(run) : run,
    ];
    expect({for (final run in runs) (run.reminder, run.key)}, hasLength(runs.length));
    dropEnded();
    for (final run in runs.where((run) => run.isLive)) {
      final id = run.id!, start = _minute(run.start);
      if (rows[id]?.start == start) continue;
      final row = rows[id] = _Row(run.reminder, _minute(run.scheduledAt), start, posted: start <= (fired[id] ?? -1));
      if (!row.posted && start <= minute) ring(id, row);
    }
  }

  void drain() {
    var state =
        Drain(
          {'task': DrainedItem(task: task, runs: runs)},
          zone: _paris,
          applied: applied,
        ).adopt([
          for (final MapEntry(key: id, value: row) in rows.entries)
            NativeRun(id, step0: _alarm(row.step0), snoozeCount: row.snoozes),
        ]);
    for (final action in inbox) {
      state = state.apply(action).$1;
    }
    take((state.items['task']!.task, state.items['task']!.runs));
    applied = state.applied;
  }

  void take((RemindedTask, List<Run>) written) {
    task = written.$1;
    runs = written.$2;
  }

  Run _stored(Run run) => Run(
    id: '${ids++}',
    reminder: run.reminder,
    key: run.key,
    scheduledAt: run.scheduledAt,
    level: run.level,
    promise: run.promise,
  );

  /// The write that ends a run and the pass after it are taken as one here: what no longer lives does not ring.
  void dropEnded() {
    final live = {
      for (final run in runs)
        if (run.isLive) run.id,
    };
    rows.removeWhere((id, _) => !live.contains(id));
  }

  // The user.

  void press() {
    final posted = [...rows.entries.where((entry) => entry.value.posted)];
    final MapEntry(key: id, value: row) = posted[random.nextInt(posted.length)];
    if (random.nextBool()) {
      count('done outside');
      inbox.add(InboxAction.done('${ids++}', at: now, item: 'task', run: id));
      rows.remove(id);
      doneOutside = true;
    } else {
      count('snooze');
      final until = minute + 1 + random.nextInt(200);
      inbox.add(InboxAction.snooze('${ids++}', at: now, run: id, until: _alarm(until)));
      snoozed[row.reminder] = until;
      row
        ..start = until
        ..posted = false
        ..snoozes += 1;
    }
  }

  void act() {
    final edit = TaskEdit(task, runs, zone: _paris, now: now);
    switch (random.nextInt(6)) {
      case 0 when open:
        final end = random.nextBool() ? RunEnd.done : RunEnd.drop;
        count(end.name);
        runs = RunRules(task, zone: _paris, now: now).end(runs, end);
        task = task.copyWith(open: false, updatedAt: now);
        open = false;
        snoozed.clear();
      case 0 || 1 when !open:
        count('reopen');
        task = task.copyWith(open: true, updatedAt: now);
        open = true;
        unmade.addAll(wishes.keys);
      case 1 || 2:
        final day = random.nextInt(8) == 0 ? null : minute ~/ 1440 + random.nextInt(2);
        final at = day == null || random.nextInt(5) == 0 ? null : 5 * random.nextInt(288);
        final date = day == null ? null : _day0.add(Duration(days: day));
        if (date == task.dueDate && at == task.dueMinute) return;
        final automatic = random.nextInt(4) == 0 ? null : '${ids++}';
        story.add('$day $at');
        count('due');
        if (day == null) wishes.removeWhere((_, wish) => wish.offset != null);
        if (automatic != null && at != null && !timed && !wishes.values.any((wish) => wish.offset == 0)) {
          wishes[automatic] = const _Wish(offset: 0);
        }
        take(edit.due(date, at, automatic: automatic));
        due = day == null ? null : 1440 * day + (at ?? 9 * 60);
        timed = at != null;
        touch((_, wish) => wish.offset != null);
      case _:
        final before = {...wishes};
        for (final id in before.keys) {
          final wish = switch (random.nextInt(8)) {
            0 || 1 => null,
            2 => _wish(),
            3 => _Wish(offset: before[id]!.offset, at: before[id]!.at, enabled: !before[id]!.enabled),
            _ => before[id],
          };
          wish == null ? wishes.remove(id) : wishes[id] = wish;
        }
        if (wishes.length < 4 && random.nextInt(4) > 0) wishes['${ids++}'] = _wish();
        story.add('$wishes');
        count('reminders');
        final old = {for (final reminder in task.reminders) reminder.id: reminder};
        take(edit.reminders([for (final MapEntry(key: id, value: wish) in wishes.entries) wish.reminder(id, old[id])]));
        touch((id, wish) => wish != before[id]);
    }
    snoozed.removeWhere((id, _) => !wishes.containsKey(id));
    dropEnded();
  }

  /// Their time has changed: what was snoozed is over, and the next pass makes their runs.
  void touch(bool Function(String, _Wish) changed) {
    for (final MapEntry(key: id, value: wish) in wishes.entries) {
      if (!changed(id, wish)) continue;
      unmade.add(id);
      snoozed.remove(id);
    }
  }

  _Wish _wish() => due != null && random.nextBool()
      ? _Wish(offset: 5 * (random.nextInt(60) - 50), enabled: random.nextInt(5) > 0)
      : _Wish(at: minute + random.nextInt(900) - 60, enabled: random.nextInt(5) > 0);
}

/// A reminder as the user means it, in minutes.
class _Wish {
  const _Wish({this.offset, this.at, this.enabled = true});

  final int? offset, at;
  final bool enabled;

  /// As the editor hands it over: with the stamp that it had.
  TimedReminder reminder(String id, TimedReminder? old) {
    final stamp = old?.updatedAt ?? _alarm(0);
    if (offset case final offset?) return TimedReminder.relative(id, offset, updatedAt: stamp, enabled: enabled);
    return TimedReminder.absolute(
      id,
      _day0.add(Duration(minutes: at!)),
      updatedAt: stamp,
      enabled: enabled,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _Wish && other.offset == offset && other.at == at && other.enabled == enabled;
  @override
  int get hashCode => Object.hash(offset, at, enabled);
  @override
  String toString() => '${offset == null ? 'at $at' : 'due $offset'}${enabled ? '' : ' off'}';
}
