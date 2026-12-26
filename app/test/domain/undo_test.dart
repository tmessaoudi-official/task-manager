import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/runs.dart';
import 'package:nagdone/domain/undo.dart';
import 'package:nagdone/domain/zone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart';

late final Location _paris;

DateTime day(int day) => DateTime.utc(2026, 12, day);

/// A task with its runs on one phone. Dart runs a pass after each change.
class World {
  World(this.task, this.now, [this.runs = const []]);

  RemindedTask task;
  DateTime now;
  List<Run> runs;

  World copy() => World(task, now, [...runs]);
  RunRules get _rules => RunRules(task, zone: _paris, now: now);

  void pass([DateTime? at]) {
    now = at ?? now;
    runs = _rules.pass(runs);
    for (final (index, run) in runs.indexed) {
      if (run.id == null) runs[index] = _named(run);
    }
  }

  /// The database gives a new row its id.
  Run _named(Run run) => Run(
    id: '${run.reminder} ${run.key}',
    reminder: run.reminder,
    key: run.key,
    scheduledAt: run.scheduledAt,
    level: run.level,
    promise: run.promise,
  );

  /// An action of the user and the pass after it.
  TaskUndo act(RemindedTask becomes, RunEnd end, {Set<String>? of}) {
    final before = task, runsBefore = runs;
    runs = _rules.end(runs, end, reminders: of);
    task = becomes.copyWith(updatedAt: now);
    final undo = TaskUndo(before: before, after: task, runs: runsBefore);
    pass();
    return undo;
  }

  /// Done on a notification.
  void done() {
    runs = _rules.end(runs, RunEnd.done);
    task = task.copyWith(open: false, updatedAt: now);
  }

  Set<String> get ringing => {
    for (final run in runs)
      if (run.isLive && !run.start.isAfter(now)) run.id!,
  };

  void snooze(Set<String> ids) => runs = [
    for (final run in runs)
      ids.contains(run.id) ? run.snoozed(until: now.add(const Duration(minutes: 10)), at: now) : run,
  ];

  void undo(TaskUndo undo) {
    final (oldTask, oldRuns) = undo.apply(task, runs, now: now);
    task = oldTask;
    runs = oldRuns;
    pass();
  }

  /// All runs that a person could notice. A cancelled one says that nothing happened.
  String show() => ([
    for (final run in runs)
      if (run.outcome != RunOutcome.cancelled)
        '${run.reminder} ${run.key} ${run.scheduledAt} ${run.chainStart} ${run.level.name} ${run.promise} '
            '${run.outcome?.name} ${run.endedAt} ${run.snoozeCount}',
  ]..sort()).join('\n');
}

RemindedTask due(int date, int minute, {DateTime? saved, List<TimedReminder>? reminders}) => RemindedTask(
  dueDate: day(date),
  dueMinute: minute,
  updatedAt: saved ?? day(1),
  reminders: reminders ?? [TimedReminder.relative('r', 0, updatedAt: saved ?? day(1))],
);

RemindedTask move(RemindedTask task, DateTime? date, int? minute, {NagLevel? level}) => RemindedTask(
  dueDate: date,
  dueMinute: minute,
  level: level ?? task.level,
  reminders: task.reminders,
  updatedAt: task.updatedAt,
);

void main() {
  initializeTimeZones();
  _paris = getLocation('Europe/Paris');
  DateTime at(int date, int hour, [int minute = 0]) => toInstant(DateTime.utc(2026, 12, date, hour, minute), _paris);
  List<(String, RunOutcome?)> outcomes(World world) => [for (final run in world.runs) (run.key, run.outcome)];

  test('UIX-010: moving a task whose reminder has fired, and undoing it, leaves one live run, that of today', () {
    final world = World(due(2, 15 * 60), at(2, 8))..pass();
    world.pass(at(2, 15, 20));
    final undo = world.act(move(world.task, day(3), 15 * 60), RunEnd.changed);
    expect(outcomes(world), [('2026-12-02T15:00', RunOutcome.moved), ('2026-12-03T15:00', null)]);
    world.undo(undo);
    expect(outcomes(world), [('2026-12-02T15:00', null), ('2026-12-03T15:00', RunOutcome.cancelled)]);
    expect((world.task.dueDate, world.runs.last.endedAt), (day(2), at(2, 15, 20)));
  });

  test('UIX-010: undoing the move of a task whose due time had passed before it was captured leaves no run', () {
    final world = World(due(2, 15 * 60, saved: at(2, 20)), at(2, 20, 30))..pass();
    expect(world.runs, isEmpty);
    world.undo(world.act(move(world.task, day(3), 15 * 60), RunEnd.changed));
    expect(outcomes(world), [('2026-12-03T15:00', RunOutcome.cancelled)]);
  });

  test('UIX-010: an untouched run that waits for an answer stays live, with the snooze it got meanwhile', () {
    final reminders = [
      TimedReminder.relative('r', 0, updatedAt: day(1)),
      TimedReminder.absolute('own', DateTime.utc(2026, 12, 2, 9), updatedAt: day(1)),
    ];
    final world = World(due(4, 15 * 60, reminders: reminders), at(2, 8))..pass();
    world.pass(at(2, 9, 5));
    final undo = world.act(move(world.task, day(5), 15 * 60), RunEnd.changed, of: {'r'});
    world.runs = [
      for (final run in world.runs) run.reminder == 'own' ? run.snoozed(until: at(2, 9, 16), at: at(2, 9, 6)) : run,
    ];
    world.undo(undo);
    final own = world.runs.singleWhere((run) => run.reminder == 'own');
    expect((own.outcome, own.chainStart, own.snoozeCount), (null, at(2, 9, 16), 1));
  });

  test('NAG-013: the new hour that a snooze gave outlives an undo', () {
    final own = TimedReminder.absolute('own', DateTime.utc(2026, 12, 2, 9), updatedAt: day(1));
    for (final (minute, outcome) in [(16, RunOutcome.kept), (17, RunOutcome.late)]) {
      final world = World(due(2, 8 * 60 + 30, reminders: [own]), at(2, 8))..pass();
      world.pass(at(2, 9, 5));
      final undo = world.act(move(world.task, day(2), 8 * 60), RunEnd.changed, of: {});
      world.runs = [world.runs.single.snoozed(until: at(2, 9, 16), at: at(2, 9, 6))];
      world.undo(undo);
      expect((world.runs.single.promise, world.runs.single.chainStart), (true, at(2, 9, 16)));
      world
        ..now = at(2, 10, minute)
        ..done();
      expect(world.runs.single.outcome, outcome, reason: 'done at 10:$minute');
    }
  });

  test('UIX-010: a reminder that fired before the undo takes its level and its place in the scores back', () {
    final own = TimedReminder.absolute('own', DateTime.utc(2026, 12, 2, 20), updatedAt: day(1));
    final world = World(due(2, 15 * 60, reminders: [own]), at(2, 8))..pass();
    expect(world.runs.single.promise, isTrue);
    final undo = world.act(move(world.task, day(3), 15 * 60, level: NagLevel.nag), RunEnd.changed, of: {});
    expect((world.runs.single.promise, world.runs.single.level), (false, NagLevel.nag), reason: 'it is early now');
    world.pass(at(2, 20, 5));
    final done = world.copy()..done();
    world.undo(undo);
    final run = world.runs.single;
    expect((run.outcome, run.promise, run.level), (null, true, NagLevel.nudge));
    done.undo(undo);
    final kept = done.runs.single;
    expect((kept.outcome, kept.promise, kept.level), (RunOutcome.kept, true, NagLevel.nudge));
  });

  test('UIX-010: a waiting reminder that a pass has cancelled since waits again, with its snooze', () {
    final own = TimedReminder.absolute('own', DateTime.utc(2026, 12, 2, 9), updatedAt: day(1));
    final world = World(due(4, 15 * 60, reminders: [own]), at(2, 8))..pass();
    world.pass(at(2, 9, 5));
    final undo = world.act(move(world.task, day(2), 9 * 60 + 17), RunEnd.changed, of: {});
    world.runs = [world.runs.single.copyWith(chainStart: at(2, 9, 16), snoozeCount: 1)];
    world.pass(at(2, 9, 17));
    expect(world.runs.single.outcome, RunOutcome.cancelled, reason: 'it is early, and the due has come');
    final done = World(world.task, world.now, world.runs)..done();
    world.undo(undo);
    final run = world.runs.single;
    expect((run.outcome, run.chainStart, run.snoozeCount), (null, at(2, 9, 16), 1));
    done.undo(undo);
    expect(done.runs.single.outcome, RunOutcome.cancelled, reason: 'the task was completed meanwhile');
  });

  test('UIX-010: an item completed from a notification in between stays completed, without a live run', () {
    final world = World(due(2, 15 * 60), at(2, 8))..pass();
    world.pass(at(2, 15, 20));
    final undo = world.act(move(world.task, day(2), 15 * 60 + 21), RunEnd.changed);
    world.pass(at(2, 15, 21));
    world.done();
    world.undo(undo);
    expect((world.task.open, world.task.dueMinute, world.task.updatedAt), (false, 15 * 60, at(2, 15, 21)));
    expect(outcomes(world), [('2026-12-02T15:00', RunOutcome.moved), ('2026-12-02T15:21', RunOutcome.kept)]);
  });

  test('TSK-002: undoing a completion opens the task again', () {
    final world = World(due(2, 15 * 60), at(2, 8))..pass();
    world.undo(world.act(world.task.copyWith(open: false), RunEnd.done));
    expect((world.task.open, world.task.updatedAt), (true, day(1)));
    expect(outcomes(world), [('2026-12-02T15:00', null)]);
  });

  test('UIX-010: any action, undone, leaves what would be there without it', () {
    final random = Random(5);
    int hour() => 60 * random.nextInt(24);
    var undoneAfterAFire = 0, snoozed = 0;
    for (var round = 0; round < 20000; round++) {
      var task = RemindedTask(
        dueDate: random.nextInt(6) == 0 ? null : day(2 + random.nextInt(2)),
        dueMinute: random.nextInt(4) == 0 ? null : hour(),
        updatedAt: at(1 + random.nextInt(2), random.nextInt(12)),
        reminders: [
          for (var i = 0; i < random.nextInt(4); i++)
            random.nextBool()
                ? TimedReminder.relative(
                    '$i',
                    -60 * random.nextInt(30),
                    updatedAt: day(1),
                    enabled: random.nextInt(5) > 0,
                  )
                : TimedReminder.absolute(
                    '$i',
                    DateTime.utc(2026, 12, 2 + random.nextInt(2), random.nextInt(24)),
                    updatedAt: day(1),
                  ),
        ],
      );
      final relative = {
        for (final reminder in task.reminders)
          if (reminder.offsetMin != null) reminder.id,
      };
      final world = World(task, at(2, 0))..pass();
      world.pass(at(2, random.nextInt(24), random.nextInt(60)));
      if (random.nextInt(4) == 0) {
        world.snooze(world.ringing);
      }
      if (random.nextInt(3) == 0) {
        world.act(task.copyWith(open: false), RunEnd.done);
        world.act(move(task, day(2 + random.nextInt(2)), hour()), RunEnd.changed, of: relative);
        task = world.task;
      }
      final other = world.copy();
      final (what, undo) = switch (random.nextInt(6)) {
        0 => ('done', world.act(task.copyWith(open: false), RunEnd.done)),
        1 => ('dropped', world.act(task.copyWith(open: false), RunEnd.drop)),
        2 => ('deleted', world.act(task.copyWith(open: false), RunEnd.changed)),
        3 => ('reminders removed', world.act(task.copyWith(reminders: const []), RunEnd.changed)),
        _ => ('moved', world.act(move(task, day(2 + random.nextInt(3)), hour()), RunEnd.changed, of: relative)),
      };
      final start = world.now;
      for (var passes = random.nextInt(3); passes > 0; passes--) {
        final next = world.now.add(Duration(minutes: random.nextInt(90)));
        world.pass(next);
        other.pass(next);
        if (random.nextInt(3) == 0) {
          final both = world.ringing.intersection(other.ringing);
          world.snooze(both);
          other.snooze(both);
          snoozed += both.length;
        }
      }
      world.undo(undo);
      other.pass();
      final fired = other.runs.any((run) => run.scheduledAt.isAfter(start) && !run.scheduledAt.isAfter(other.now));
      undoneAfterAFire += fired ? 1 : 0;
      expect(world.show(), other.show(), reason: 'round $round, $what at $start, undone at ${world.now}');
      expect((world.task.open, world.task.dueDate, world.task.dueMinute), (true, task.dueDate, task.dueMinute));
    }
    expect(undoneAfterAFire, greaterThan(200));
    expect(snoozed, greaterThan(200));
  });
}
