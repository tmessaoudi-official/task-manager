import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/runs.dart';
import 'package:nagdone/domain/task_edit.dart';
import 'package:nagdone/domain/zone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart';

late final Location _paris;

DateTime day(int day) => DateTime.utc(2026, 12, day);
DateTime at(int date, int hour, [int minute = 0]) => toInstant(DateTime.utc(2026, 12, date, hour, minute), _paris);

/// A task on a phone: each edit is followed by a pass.
class Desk {
  Desk(this.task, this.now) {
    pass();
  }

  RemindedTask task;
  DateTime now;
  List<Run> runs = [];

  TaskEdit get edit => TaskEdit(task, runs, zone: _paris, now: now);

  void apply((RemindedTask, List<Run>) result) {
    task = result.$1;
    runs = result.$2;
    pass();
  }

  void pass([DateTime? at]) {
    now = at ?? now;
    runs = RunRules(task, zone: _paris, now: now).pass(runs);
  }

  List<(String, RunOutcome?)> get outcomes => [for (final run in runs) (run.key, run.outcome)];
}

RemindedTask task({int? date, int? minute, List<TimedReminder> reminders = const []}) =>
    RemindedTask(dueDate: date == null ? null : day(date), dueMinute: minute, updatedAt: day(1), reminders: reminders);

void main() {
  initializeTimeZones();
  _paris = getLocation('Europe/Paris');
  final onTime = TimedReminder.relative('r', 0, updatedAt: day(1));
  final own = TimedReminder.absolute('own', DateTime.utc(2026, 12, 2, 12), updatedAt: day(1));

  test('TSK-007: a new due time cancels the run before it fired, and marks it moved afterwards', () {
    for (final (minute, outcome) in [(-1, RunOutcome.cancelled), (20, RunOutcome.moved)]) {
      final desk = Desk(task(date: 2, minute: 15 * 60, reminders: [onTime]), at(2, 8));
      desk.pass(at(2, 15).add(Duration(minutes: minute)));
      desk.apply(desk.edit.due(day(3), 15 * 60));
      expect(desk.outcomes, [('2026-12-02T15:00', outcome), ('2026-12-03T15:00', null)]);
      expect(desk.task.updatedAt, desk.now);
    }
  });

  test('TSK-007: a reminder with a time of its own does not move, and waits on', () {
    final desk = Desk(task(date: 2, minute: 15 * 60, reminders: [onTime, own]), at(2, 8))..pass(at(2, 12, 5));
    desk.apply(desk.edit.due(day(3), 15 * 60));
    expect(desk.outcomes, contains(('2026-12-02T12:00', null)));
  });

  test('TSK-007: saving the same due again changes nothing; another zone is another time', () {
    final desk = Desk(task(date: 2, minute: 15 * 60, reminders: [onTime]), at(2, 8));
    final (same, runs) = desk.edit.due(day(2), 15 * 60, automatic: 'a');
    expect((identical(same, desk.task), identical(runs, desk.runs)), (true, true));
    desk.apply(desk.edit.due(day(2), 15 * 60, dueZone: getLocation('America/New_York')));
    expect(desk.runs.where((run) => run.isLive).single.scheduledAt, at(2, 21));
  });

  test('TSK-007: a new due changes nothing else of the task', () {
    final before = RemindedTask(updatedAt: day(1), level: NagLevel.alarm, open: false);
    final (after, _) = TaskEdit(before, const [], zone: _paris, now: at(2, 8)).due(day(3), 60);
    expect((after.level, after.open), (NagLevel.alarm, false));
  });

  test('REM-020: a reminder at the same clock time in another zone is another time', () {
    final there = TimedReminder.absolute('own', own.wall!, updatedAt: day(1), zone: getLocation('America/New_York'));
    final desk = Desk(task(reminders: [own]), at(2, 8))..pass(at(2, 12, 5));
    desk.apply(desk.edit.reminders([there]));
    expect(desk.outcomes, [('2026-12-02T12:00', null)]);
    expect(desk.runs.single.scheduledAt, at(2, 18));
  });

  test('REM-004: a due time brings a reminder when there was none, once, and only while the setting is on', () {
    List<int?> offsets(RemindedTask from, DateTime? date, int? minute, {String? automatic = 'a'}) => [
      for (final reminder in TaskEdit(
        from,
        const [],
        zone: _paris,
        now: at(2, 8),
      ).due(date, minute, automatic: automatic).$1.reminders)
        reminder.offsetMin,
    ];
    final hourBefore = TimedReminder.relative('h', -60, updatedAt: day(1));
    expect(offsets(task(), day(3), 15 * 60), [0]);
    expect(offsets(task(date: 3), day(3), 15 * 60), [0]);
    expect(offsets(task(), day(3), null), isEmpty);
    expect(offsets(task(), day(3), 15 * 60, automatic: null), isEmpty);
    expect(offsets(task(date: 3, minute: 15 * 60), day(4), 15 * 60), isEmpty, reason: 'the user removed it');
    expect(offsets(task(date: 3, reminders: [onTime]), day(3), 15 * 60), [0]);
    expect(offsets(task(date: 3, reminders: [hourBefore]), day(3), 15 * 60), [-60, 0]);
    expect(offsets(task(reminders: [own]), day(3), 15 * 60), [null, 0]);
  });

  test('DAT-010: a task without a due keeps no reminder that counts from it, and gets none', () {
    final desk = Desk(task(date: 2, minute: 15 * 60, reminders: [onTime, own]), at(2, 8));
    desk.apply(desk.edit.due(null, null));
    expect(desk.task.reminders, [own]);
    expect(desk.outcomes, unorderedEquals([('2026-12-02T15:00', RunOutcome.cancelled), ('2026-12-02T12:00', null)]));
    expect(() => desk.edit.reminders([own, onTime]), throwsA(isA<ReminderWithoutDue>()));
  });

  test('REM-020: deleting, disabling or moving a reminder ends its run and no other', () {
    final off = TimedReminder.absolute('own', own.wall!, updatedAt: day(1), enabled: false);
    final later = TimedReminder.absolute('own', DateTime.utc(2026, 12, 2, 18), updatedAt: day(1));
    for (final (next, live) in [
      ([onTime], ['2026-12-02T15:00']),
      ([onTime, off], ['2026-12-02T15:00']),
      ([later, onTime], ['2026-12-02T15:00', '2026-12-02T18:00']),
    ]) {
      final desk = Desk(task(date: 2, minute: 15 * 60, reminders: [onTime, own]), at(2, 8))..pass(at(2, 12, 5));
      desk.apply(desk.edit.reminders(next));
      expect(desk.runs.singleWhere((run) => run.key == '2026-12-02T12:00').outcome, RunOutcome.moved);
      expect([
        for (final run in desk.runs)
          if (run.isLive) run.key,
      ], live);
      expect(desk.task.reminders.first.updatedAt, next.first == onTime ? day(1) : desk.now);
    }
  });

  test('NAG-002: another level is no other time: the run stays, and rings at the new level', () {
    final desk = Desk(task(date: 2, minute: 15 * 60, reminders: [onTime]), at(2, 8));
    desk.apply(desk.edit.reminders([TimedReminder.relative('r', 0, updatedAt: day(1), level: NagLevel.nag)]));
    expect(desk.runs.map((run) => (run.key, run.outcome, run.level)), [('2026-12-02T15:00', null, NagLevel.nag)]);
    final (same, runs) = desk.edit.reminders([...desk.task.reminders]);
    expect((identical(same, desk.task), identical(runs, desk.runs)), (true, true));
  });

  test('NAG-002: another level is for the reminders ahead that have none of their own', () {
    final desk = Desk(
      task(
        date: 2,
        minute: 15 * 60,
        reminders: [
          TimedReminder.relative('own', -60, updatedAt: day(1), level: NagLevel.alarm),
          TimedReminder.relative('r', 0, updatedAt: day(1)),
        ],
      ),
      at(2, 10),
    );
    List<NagLevel> levels() => [for (final run in desk.runs) run.level];
    expect(levels(), [NagLevel.alarm, NagLevel.nudge]);
    desk.apply(desk.edit.level(NagLevel.nag));
    expect(levels(), [NagLevel.alarm, NagLevel.nag]);
    desk.pass(at(2, 15, 1));
    desk.apply(desk.edit.level(NagLevel.whisper));
    expect(levels(), [NagLevel.alarm, NagLevel.nag], reason: 'both have come');
    expect(identical(desk.edit.level(NagLevel.whisper).$1, desk.task), isTrue);
    expect(desk.task.updatedAt, desk.now);
  });

  test('REM-020, REM-003: after any edits each reminder ahead has its run, and none is left without a reminder', () {
    final random = Random(11);
    int hour() => 60 * random.nextInt(24);
    var ids = 0, waited = 0;
    TimedReminder reminder(String id) => random.nextBool()
        ? TimedReminder.relative(id, -60 * random.nextInt(30), updatedAt: day(1), enabled: random.nextInt(4) > 0)
        : TimedReminder.absolute(
            id,
            DateTime.utc(2026, 12, 2 + random.nextInt(3), random.nextInt(24)),
            updatedAt: day(1),
            enabled: random.nextInt(4) > 0,
          );
    for (var round = 0; round < 3000; round++) {
      final desk = Desk(task(date: 3, minute: hour()), at(2, 0));
      for (var step = 0; step < 12; step++) {
        final runs = desk.runs, current = desk.task.reminders;
        switch (random.nextInt(5)) {
          case 0:
            desk.apply(desk.edit.due(null, null));
          case 1:
            final timed = random.nextInt(3) > 0;
            desk.apply(desk.edit.due(day(2 + random.nextInt(3)), timed ? hour() : null, automatic: 'n${ids++}'));
          case 2 || 3:
            final next = [
              for (final old in current)
                if (random.nextInt(4) > 0) random.nextInt(3) == 0 ? reminder(old.id) : old,
              reminder('n${ids++}'),
            ]..removeWhere((reminder) => desk.task.dueDate == null && reminder.offsetMin != null);
            desk.apply(desk.edit.reminders(next));
          case _:
            desk.pass(desk.now.add(Duration(minutes: random.nextInt(600))));
        }
        final now = desk.now, saved = desk.task, why = 'round $round, step $step, $now';
        for (final (index, run) in runs.indexed) {
          final after = desk.runs[index].outcome;
          if (!run.isLive || after == null || after == RunOutcome.cancelled) continue;
          expect((after, run.scheduledAt.isAfter(now)), (RunOutcome.moved, false), reason: why);
        }
        for (final reminder in saved.reminders) {
          final wall =
              reminder.wall ?? saved.dueDate?.add(Duration(minutes: (saved.dueMinute ?? 540) + reminder.offsetMin!));
          expect(wall, isNotNull, reason: why);
          final live = desk.runs.where((run) => run.isLive && run.reminder == reminder.id).toList();
          final ahead = reminder.enabled && toInstant(wall!, _paris).isAfter(now);
          expect(live.length, lessThanOrEqualTo(reminder.enabled ? 1 : 0), reason: why);
          if (ahead) expect(live.single.key, wall.toIso8601String().substring(0, 16), reason: why);
          if (!ahead && live.isNotEmpty) waited++;
        }
        final known = {for (final reminder in saved.reminders) reminder.id};
        expect(desk.runs.where((run) => run.isLive && !known.contains(run.reminder)), isEmpty, reason: why);
      }
    }
    expect(waited, greaterThan(500));
  });
}
