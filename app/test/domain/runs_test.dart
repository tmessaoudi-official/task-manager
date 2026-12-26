import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/runs.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/domain/zone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart';

import 'corpus.dart';

const _minute = Duration(minutes: 1);

/// When everything here was last saved, unless a test says otherwise.
final _saved = DateTime.utc(2026, 10);

/// `2026-12-04 09:00`, or a date alone, as wall-clock time.
DateTime wall(String text) => DateTime.parse('${text.length == 10 ? '$text 00:00' : text}:00Z');

String short(DateTime wall) => wall.toIso8601String().substring(5, 16).replaceFirst('T', ' ');

/// One task on a phone: it posts what is due, and Dart runs a pass after every change and at the start of the day.
class Phone {
  Phone(this.task, this.start, this.zone, {this.settings = const RunSettings(dayStart: 4 * 60)})
    : now = toInstant(wall(start), zone) {
    task = task.copyWith(updatedAt: now); // it is saved now
    pass();
  }

  RemindedTask task;
  final String start;
  final Location zone;
  RunSettings settings;
  DateTime now;
  List<Run> runs = [];
  final alerts = <String>[];

  RunRules get rules => RunRules(task, zone: zone, settings: settings, now: now);
  DateTime at(String text) => toInstant(wall(text), zone);

  void pass() => runs = rules.pass(runs);

  void end(RunEnd end, {RemindedTask? becomes, Set<String>? of}) {
    runs = rules.end(runs, end, reminders: of);
    task = becomes ?? task;
    pass();
  }

  /// Snooze on the notification that came last.
  void snooze(int minutes) {
    final last = runs.lastIndexWhere((run) => run.isLive && run.posted == true);
    final again = now.add(_minute * minutes);
    runs[last] = runs[last].snoozed(until: again, at: now).copyWith(posted: false);
  }

  void until(String text, [Map<String, void Function()> actions = const {}]) {
    for (; !now.isAfter(at(text)); now = now.add(_minute)) {
      final clock = toWall(now, zone);
      var changed = minuteOfDay(clock) == settings.dayStart;
      for (final (index, run) in runs.indexed) {
        if (!run.isLive || run.posted == true || run.start.isAfter(now)) continue;
        alerts.add('${short(clock)} ${run.level.steps.first.$2.name}');
        runs[index] = run.copyWith(posted: true);
        changed = true;
      }
      if (changed) pass();
      for (final MapEntry(key: time, value: act) in actions.entries) {
        if (at(time) == now) act();
      }
    }
  }

  /// In the notation of the corpus.
  String get outcomes {
    final seen =
        runs
            .where((run) => run.scheduledAt.isBefore(now) || run.outcome != null && run.outcome != RunOutcome.cancelled)
            .toList()
          ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    return seen
        .map(
          (run) =>
              '${short(toWall(run.scheduledAt, zone))} ${run.outcome?.name ?? 'live'}'
              '${run.promise ? '' : '/info'}',
        )
        .join(', ');
  }
}

TimedReminder reminder(String text, int index) {
  final [time, ...level] = text.split('!');
  final offset = int.tryParse(time);
  final own = level.isEmpty ? null : NagLevel.values.byName(level.single);
  return offset != null
      ? TimedReminder.relative('r$index', offset, level: own, updatedAt: _saved)
      : TimedReminder.absolute('r$index', wall(time), level: own, updatedAt: _saved);
}

RemindedTask taskOf(String due, String reminders, {NagLevel level = NagLevel.nudge}) => RemindedTask(
  updatedAt: _saved,
  dueDate: due == '-' ? null : dateOf(wall(due)),
  dueMinute: due.length == 16 ? minuteOfDay(wall(due)) : null,
  level: level,
  reminders: [
    if (reminders != '-')
      for (final (index, text) in reminders.split(',').indexed) reminder(text, index),
  ],
);

void main() {
  initializeTimeZones();
  final paris = getLocation('Europe/Paris');

  final rows = readCorpus('outcomes').where((row) => row['since'] == 'M1').toList();
  test('DAT-008: the day starts at midnight unless the caller says otherwise, as the setting does', () {
    expect(const RunSettings().dayStart, Setting.dayStart.read(null));
  });

  test('DAT-008: with a day that starts at midnight, done at half past midnight is the next day', () {
    String outcome(int dayStart) {
      final phone = Phone(
        taskOf('2026-12-02', '0'),
        '2026-12-02 08:00',
        paris,
        settings: RunSettings(dayStart: dayStart),
      );
      phone.until('2026-12-03 01:00', {'2026-12-03 00:30': () => phone.end(RunEnd.done)});
      return phone.outcomes;
    }

    expect(outcome(const RunSettings().dayStart), '12-02 09:00 late');
    expect(outcome(4 * 60), '12-02 09:00 kept');
  });

  test('QLT-003: the corpus has rows of M1', () => expect(rows, isNotEmpty));
  for (final row in rows) {
    test('NAG-013, NAG-018: ${row['id']} ${row['note']}', () {
      final task = taskOf(row['due']!, row['reminders']!, level: NagLevel.values.byName(row['level']!));
      final phone = Phone(task, row['start']!, paris);
      phone.until(row['until']!, {
        if (row['actions'] != '-')
          for (final [verb, time] in row['actions']!.split(';').map((action) => action.trim().split('@')))
            time: () => verb == 'snooze'
                ? phone.snooze(10)
                : phone.end(RunEnd.values.byName(verb), becomes: phone.task.copyWith(open: false)),
      });
      expect(phone.alerts.isEmpty ? '-' : phone.alerts.join(', '), row['alerts']);
      expect(phone.outcomes.isEmpty ? '-' : phone.outcomes, row['runs']);
    });
  }

  group('REM-003:', () {
    Phone due9(String start, {String reminders = '0', String due = '2026-12-04 09:00'}) =>
        Phone(taskOf(due, reminders), start, paris);
    void expectOneLive(Phone phone, String at) {
      final live = phone.runs.where((run) => run.isLive).toList();
      expect(live.map((run) => run.scheduledAt), [phone.at(at)]);
      expect({for (final run in phone.runs) (run.reminder, run.key)}, hasLength(phone.runs.length));
    }

    test('a second pass changes nothing', () {
      final phone = due9('2026-12-03 10:00');
      final before = phone.runs;
      phone.pass();
      expect(phone.runs, hasLength(1));
      expect(phone.runs.single, same(before.single));
      expect(phone.runs.single.key, '2026-12-04T09:00');
    });

    test('a reminder 15 days ahead waits for the pass that brings it inside 14 days', () {
      final phone = due9('2026-11-19 09:00');
      expect(phone.runs, isEmpty);
      phone.until('2026-11-20 03:59');
      expect(phone.runs, isEmpty);
      phone.until('2026-11-21 04:00');
      expectOneLive(phone, '2026-12-04 09:00');
    });

    test('an early reminder that no pass has seen is made up for until the due comes, and not after it', () {
      for (final early in ['-60', '2026-12-04 08:00']) {
        final task = taskOf('2026-12-04 09:00', '$early,0');
        List<String> keys(String now) => [
          for (final run in RunRules(task, zone: paris, now: toInstant(wall(now), paris)).pass([])) run.key,
        ];
        expect(keys('2026-12-04 08:59'), ['2026-12-04T08:00', '2026-12-04T09:00'], reason: early);
        expect(keys('2026-12-04 09:00'), ['2026-12-04T09:00'], reason: early);
      }
    });

    test('an early run ended before its time comes back until the due, and not after it', () {
      final task = taskOf('2026-12-04 09:00', '-60');
      RunRules at(String now) => RunRules(task, zone: paris, now: toInstant(wall(now), paris));
      final before = at('2026-12-03 10:00'), ended = before.end(before.pass([]), RunEnd.done);
      expect(at('2026-12-04 08:59').pass(ended).single.outcome, isNull);
      expect(at('2026-12-04 09:00').pass(ended).single.outcome, RunOutcome.kept);
    });

    test('NAG-013: a reminder that makes no promise is late after an hour too, unless it is early', () {
      for (final (reminders, key) in [('0!whisper', '2026-12-04T09:00'), ('0,2026-12-04 18:00', '2026-12-04T18:00')]) {
        RunRules at(String now) =>
            RunRules(taskOf('2026-12-04 09:00', reminders), zone: paris, now: toInstant(wall(now), paris));
        final ended = at('2026-12-04 19:01').end(at('2026-12-04 08:00').pass([]), RunEnd.done);
        final run = ended.singleWhere((run) => run.key == key);
        expect((run.promise, run.outcome, run.snoozeCount), (false, RunOutcome.late, 0), reason: reminders);
      }
    });

    test('REM-003: a pass withdraws the run of a disabled reminder and leaves that of another one alone', () {
      final task = taskOf('2026-12-04 09:00', '0,-60');
      RunRules rules(RemindedTask task) => RunRules(task, zone: paris, now: toInstant(wall('2026-12-04 07:00'), paris));
      final off = task.copyWith(
        reminders: [
          TimedReminder.relative(task.reminders.first.id, 0, enabled: false, updatedAt: _saved),
          task.reminders.last,
        ],
      );
      final after = rules(off).pass(rules(task).pass([]));
      expect(
        [for (final run in after) (run.key, run.outcome)],
        [('2026-12-04T09:00', RunOutcome.cancelled), ('2026-12-04T08:00', null)],
      );
    });

    test('UIX-006, TSK-010: the time has passed when no enabled reminder lies ahead, and only when there is one', () {
      for (final (due, reminders, passed) in [
        ('2026-12-04 09:00', '0', true), // exactly now
        ('2026-12-04 09:01', '0', false),
        ('2026-12-04 09:01', '-60', true),
        ('2026-12-04 08:00', '0,2026-12-04 10:00', false),
        ('2026-12-04', '0', true), // all day, reminded at 09:00
        ('2026-12-04 08:00', '-', false),
        ('-', '0', false),
      ]) {
        final rules = RunRules(taskOf(due, reminders), zone: paris, now: toInstant(wall('2026-12-04 09:00'), paris));
        expect(rules.timeHasPassed(const []), passed, reason: '$due $reminders');
      }
      final disabled = taskOf(
        '2026-12-04 08:00',
        '0',
      ).copyWith(reminders: [TimedReminder.relative('r0', 0, enabled: false, updatedAt: _saved)]);
      expect(
        RunRules(disabled, zone: paris, now: toInstant(wall('2026-12-04 09:00'), paris)).timeHasPassed([]),
        isFalse,
      );
    });

    test('UIX-006: the time has not passed while a snoozed reminder will still ring, or one waits for an answer', () {
      final task = taskOf('2026-12-04 08:00', '0');
      RunRules at(String now) => RunRules(task, zone: paris, now: toInstant(wall(now), paris));
      final waiting = at('2026-12-03 10:00').pass([]), rules = at('2026-12-04 09:00');
      final snoozed = [waiting.single.copyWith(chainStart: toInstant(wall('2026-12-04 09:10'), paris), snoozeCount: 1)];
      expect((rules.timeHasPassed(waiting), rules.timeHasPassed(snoozed)), (false, false));
      expect(rules.timeHasPassed(rules.end(snoozed, RunEnd.changed)), isTrue);
      final early = at('2026-12-03 10:00');
      expect(early.timeHasPassed(early.end(waiting, RunEnd.changed)), isFalse); // the next pass brings it back
      expect(RunRules(task.copyWith(open: false), zone: paris, now: rules.now).timeHasPassed([]), isFalse);
    });

    test('"1 day before" added two hours before the due creates no run', () {
      final phone = due9('2026-12-04 07:00');
      phone.task = taskOf('2026-12-04 09:00', '0,-1440').copyWith(updatedAt: phone.now);
      phone.pass();
      expectOneLive(phone, '2026-12-04 09:00');
    });

    test('the due moved away and back leaves one live run', () {
      final phone = due9('2026-12-03 10:00')..end(RunEnd.changed, becomes: taskOf('2026-12-06 09:00', '0'));
      expectOneLive(phone, '2026-12-06 09:00');
      phone.end(RunEnd.changed, becomes: taskOf('2026-12-04 09:00', '0'));
      expectOneLive(phone, '2026-12-04 09:00');
    });

    test('a due moved without its transaction is corrected by the pass', () {
      final phone = due9('2026-12-03 10:00')..task = taskOf('2026-12-06 09:00', '0');
      phone.pass();
      expect(phone.runs.first.outcome, RunOutcome.cancelled);
      expectOneLive(phone, '2026-12-06 09:00');
    });

    test('deleted and restored, or disabled and enabled, leaves one live run', () {
      for (final off in [
        taskOf('2026-12-04 09:00', '0').copyWith(open: false),
        taskOf(
          '2026-12-04 09:00',
          '0',
        ).copyWith(reminders: [TimedReminder.relative('r0', 0, enabled: false, updatedAt: _saved)]),
      ]) {
        final phone = due9('2026-12-03 10:00');
        final on = phone.task;
        phone.end(RunEnd.changed, becomes: off);
        expect(phone.runs.single.outcome, RunOutcome.cancelled);
        phone.end(RunEnd.changed, becomes: on);
        expectOneLive(phone, '2026-12-04 09:00');
      }
    });

    test('completed and reopened before step 0 rings; after step 0 it does not', () {
      final phone = due9('2026-12-03 10:00');
      final open = phone.task;
      phone.end(RunEnd.done, becomes: open.copyWith(open: false));
      expect(phone.runs.single.outcome, RunOutcome.kept);
      phone
        ..task = open.copyWith(updatedAt: phone.now)
        ..pass();
      expectOneLive(phone, '2026-12-04 09:00');
      expect(phone.runs.single.endedAt, isNull);

      phone.until('2026-12-04 09:05');
      phone.end(RunEnd.done, becomes: open.copyWith(open: false));
      phone
        ..task = open.copyWith(updatedAt: phone.now)
        ..pass();
      expect(phone.runs.single.outcome, RunOutcome.kept);
    });

    test('completed early, reopened after the time: no reminder in the past', () {
      final phone = due9('2026-12-03 10:00');
      final open = phone.task;
      phone.end(RunEnd.done, becomes: open.copyWith(open: false));
      phone.until('2026-12-04 10:00');
      phone
        ..task = open.copyWith(updatedAt: phone.now)
        ..pass();
      expect(phone.runs.single.outcome, RunOutcome.kept);
    });

    test('the setting for all-day reminders moves a waiting run, and leaves one that rang alone', () {
      final phone = due9('2026-12-03 10:00', due: '2026-12-04');
      void set(int hour) => phone
        ..settings = RunSettings(dayStart: 4 * 60, allDayReminder: hour * 60, allDayReminderChanged: phone.now)
        ..pass();
      set(8);
      expectOneLive(phone, '2026-12-04 08:00');
      set(9);
      expectOneLive(phone, '2026-12-04 09:00');
      phone.until('2026-12-04 09:30');
      set(20);
      expectOneLive(phone, '2026-12-04 09:00');
      set(7);
      expectOneLive(phone, '2026-12-04 09:00');
    });

    test('no pass ran for two weeks: the missed run is made, an early one whose due has come is not', () {
      final phone = due9('2026-11-01 10:00', reminders: '0,-1440');
      expect(phone.runs, isEmpty);
      phone
        ..now = phone.at('2026-12-04 12:00')
        ..pass();
      expectOneLive(phone, '2026-12-04 09:00');
      expect(phone.runs, hasLength(1));
      phone
        ..runs = []
        ..task = phone.task.copyWith(updatedAt: phone.now)
        ..pass();
      expect(phone.runs, isEmpty);
    });

    test('a run that native code does not know counts as posted once its time is past', () {
      final phone = due9('2026-12-03 10:00')..now = DateTime.utc(2026, 12, 4, 9);
      phone.task = taskOf('2026-12-06 09:00', '0');
      phone.pass();
      expectOneLive(phone, '2026-12-04 09:00');
    });

    test('the zone of the phone changes: the same key, another instant', () {
      final phone = due9('2026-12-03 10:00');
      final there = getLocation('America/New_York');
      phone.runs = RunRules(phone.task, zone: there, now: phone.now).pass(phone.runs);
      expect(phone.runs.single.key, '2026-12-04T09:00');
      expect(phone.runs.single.scheduledAt, DateTime.utc(2026, 12, 4, 14));
    });

    test('a zone written with the reminder or the due stays', () {
      final there = getLocation('America/New_York');
      final task = RemindedTask(
        updatedAt: _saved,
        dueDate: DateTime.utc(2026, 12, 4),
        dueMinute: 9 * 60,
        dueZone: there,
        reminders: [
          TimedReminder.relative('r0', 0, updatedAt: _saved),
          TimedReminder.absolute('r1', wall('2026-12-04 10:00'), zone: there, updatedAt: _saved),
        ],
      );
      final phone = Phone(task, '2026-12-03 10:00', paris);
      expect(phone.runs.map((run) => run.scheduledAt), [DateTime.utc(2026, 12, 4, 14), DateTime.utc(2026, 12, 4, 15)]);
    });

    test('rang and done here, reopened further west where its time lies ahead again: it has been played out', () {
      final phone = due9('2026-12-04 08:00')..until('2026-12-04 09:05');
      final open = phone.task;
      phone.end(RunEnd.done, becomes: open.copyWith(open: false));
      final there = RunRules(open, zone: getLocation('America/New_York'), now: phone.now);
      expect(there.pass(phone.runs).single.outcome, RunOutcome.kept);
    });

    group('after a flight west, where a time that has passed lies ahead again,', () {
      final newYork = getLocation('America/New_York');
      RunRules there(RemindedTask task, String now) =>
          RunRules(task, zone: newYork, now: toInstant(wall(now), newYork));

      test('an early reminder that rang does not ring again', () {
        final phone = due9('2026-12-04 07:00', reminders: '0,-60')..until('2026-12-04 09:01');
        expect(phone.runs.last.outcome, RunOutcome.cancelled);
        expect(there(phone.task, '2026-12-04 04:00').pass(phone.runs).last.outcome, RunOutcome.cancelled);
      });

      test('it does after an edit of the task, for nothing says which field was written', () {
        final phone = due9('2026-12-04 07:00', reminders: '0,-60')..until('2026-12-04 09:01');
        final rules = there(phone.task.copyWith(updatedAt: phone.now), '2026-12-04 04:00');
        expect(rules.pass(phone.runs).last.outcome, isNull);
      });

      test('a due that is moved away and back to the same clock time rings', () {
        final phone = due9('2026-12-04 08:00')..until('2026-12-04 09:20');
        final moved = phone.rules.end(phone.runs, RunEnd.changed);
        expect(moved.single.outcome, RunOutcome.moved);
        final back = there(phone.task.copyWith(updatedAt: phone.now.add(_minute)), '2026-12-04 04:00');
        final run = back.pass(moved).single;
        expect((run.outcome, run.scheduledAt, run.endedAt), (null, DateTime.utc(2026, 12, 4, 14), null));
        expect(run.id, moved.single.id);
        // No pass ran between the edit and that time: the reminder is made up for.
        final late = there(back.task, '2026-12-04 09:30').pass(moved).single;
        expect((late.outcome, late.scheduledAt), (null, DateTime.utc(2026, 12, 4, 14)));
      });

      test('a task completed there and reopened here has no reminder, and the app says so', () {
        final phone = due9('2026-12-04 08:00')..until('2026-12-04 10:30');
        for (final (now, outcome) in [('2026-12-04 09:05', RunOutcome.kept), ('2026-12-04 10:30', RunOutcome.late)]) {
          final done = (phone..now = phone.at(now)).rules.end(phone.runs, RunEnd.done);
          final rules = there(phone.task.copyWith(updatedAt: phone.now), '2026-12-04 05:00');
          expect(rules.pass(done).single.outcome, outcome);
          expect(rules.timeHasPassed(done), isTrue);
        }
      });
    });

    test('a reminder that rang and is set to the same clock time in another zone rings there', () {
      final task = taskOf('-', '2026-12-04 09:00');
      final phone = Phone(task, '2026-12-04 08:00', paris)..until('2026-12-04 09:20');
      final zone = getLocation('America/New_York');
      phone.end(
        RunEnd.changed,
        becomes: task.copyWith(
          updatedAt: phone.now,
          reminders: [TimedReminder.absolute('r0', wall('2026-12-04 09:00'), zone: zone, updatedAt: phone.now)],
        ),
      );
      expectOneLive(phone, '2026-12-04 15:00');
    });

    test(
      'UIX-006: whatever the user does and wherever they fly, a reminder waits or the app says that none will come',
      () {
        final zones = [paris, getLocation('America/New_York'), getLocation('Asia/Tokyo')];
        final random = Random(7);
        var silent = 0;
        for (var round = 0; round < 4000; round++) {
          final phone = Phone(taskOf('2026-12-04 09:00', '0,-60'), '2026-12-03 20:00', paris);
          var zone = paris;
          final log = <String>[];
          for (var step = 0; step < 8; step++) {
            phone.now = phone.now.add(Duration(minutes: random.nextInt(400)));
            final rules = RunRules(phone.task, zone: zone, now: phone.now);
            switch (random.nextInt(5)) {
              case 0:
                zone = zones[random.nextInt(3)];
                log.add('fly to ${zone.name}');
              case 1:
                final due = ['2026-12-04 09:00', '2026-12-04 20:00', '2026-12-05 09:00'][random.nextInt(3)];
                phone.runs = rules.end(phone.runs, RunEnd.changed);
                phone.task = taskOf(due, '0,-60').copyWith(updatedAt: phone.now);
                log.add('due $due');
              case 2:
                phone.runs = rules.end(phone.runs, RunEnd.done);
                phone.task = phone.task.copyWith(updatedAt: phone.now);
                log.add('done and reopened');
              case _:
                log.add('wait');
            }
            final now = RunRules(phone.task, zone: zone, now: phone.now);
            phone.runs = [
              for (final (index, run) in now.pass(phone.runs).indexed)
                run.id == null
                    ? Run(
                        id: '$index',
                        reminder: run.reminder,
                        key: run.key,
                        scheduledAt: run.scheduledAt,
                        level: run.level,
                        promise: run.promise,
                      )
                    : run,
            ];
            final live = phone.runs.any((run) => run.isLive);
            expect(now.timeHasPassed(phone.runs), !live, reason: '$log');
            silent += live ? 0 : 1;
          }
        }
        expect(silent, greaterThan(1000));
      },
    );

    test('a new all-day time that is already past today: a waiting run stays, and none is made', () {
      final phone = due9('2026-12-03 10:00', due: '2026-12-04')..now = DateTime.utc(2026, 12, 4, 7, 30);
      phone
        ..settings = RunSettings(dayStart: 4 * 60, allDayReminder: 8 * 60, allDayReminderChanged: phone.now)
        ..pass();
      expectOneLive(phone, '2026-12-04 09:00');
      expect(phone.rules.pass([]), isEmpty);
    });

    test('rang, done and reopened on the same day: a new all-day time that lies ahead brings a reminder', () {
      final phone = due9('2026-12-04 08:00', due: '2026-12-04')..until('2026-12-04 09:05');
      final open = phone.task;
      phone.end(RunEnd.done, becomes: open.copyWith(open: false));
      phone
        ..task = open.copyWith(updatedAt: phone.now)
        ..settings = RunSettings(dayStart: 4 * 60, allDayReminder: 20 * 60, allDayReminderChanged: phone.now)
        ..pass();
      expectOneLive(phone, '2026-12-04 20:00');
      expect(phone.runs, hasLength(2));
    });

    test('a task closed without its transaction: the pass withdraws the waiting run', () {
      final phone = due9('2026-12-03 10:00');
      phone
        ..task = phone.task.copyWith(open: false)
        ..pass();
      expect(phone.runs.single.outcome, RunOutcome.cancelled);
    });

    test('REM-002: on the days when the clocks change', () {
      List<(String, DateTime)> runs(String due, String reminders) => [
        for (final run in Phone(taskOf(due, reminders), '2027-03-26 08:00', paris).runs) (run.key, run.scheduledAt),
      ];
      expect(runs('2027-03-28 09:00', '-1440'), [('2027-03-27T09:00', DateTime.utc(2027, 3, 27, 8))]);
      // An hour before 03:30 there is no 02:30: the key names it all the same, and the instant is an hour before.
      expect(runs('2027-03-28 03:30', '-60'), [('2027-03-28T02:30', DateTime.utc(2027, 3, 28, 0, 30))]);
      expect(runs('-', '2027-03-28 02:30'), [('2027-03-28T02:30', DateTime.utc(2027, 3, 28, 1, 30))]);
    });

    test('a snoozed run is left alone, whatever changes around it', () {
      final phone = due9('2026-12-04 08:00')..until('2026-12-04 09:01');
      phone
        ..runs = [phone.runs.single.copyWith(chainStart: phone.at('2026-12-04 09:11'), posted: false)]
        ..task = taskOf('2026-12-06 09:00', '0', level: NagLevel.alarm);
      final snoozed = phone.runs.single;
      phone.pass();
      expect(phone.runs.single, same(snoozed));
    });

    test('the level is taken again until step 0', () {
      final phone = due9('2026-12-03 10:00')..task = taskOf('2026-12-04 09:00', '0', level: NagLevel.alarm);
      phone.pass();
      expect(phone.runs.single.level, NagLevel.alarm);
      phone.until('2026-12-04 09:00');
      phone
        ..task = taskOf('2026-12-04 09:00', '0')
        ..pass();
      expect(phone.runs.single.level, NagLevel.alarm);
    });
  });

  group('NAG-018:', () {
    List<bool> promises(String due, String reminders, {NagLevel level = NagLevel.nudge}) {
      final phone = Phone(taskOf(due, reminders, level: level), '2026-12-01 10:00', paris);
      return [for (final run in phone.runs) run.promise];
    }

    test('the first reminder that is neither early nor a whisper makes the promise', () {
      expect(promises('2026-12-04 09:00', '-60,0,2026-12-04 18:00'), [false, true, false]);
      expect(promises('2026-12-04 09:00', '0!whisper,2026-12-04 18:00'), [false, true]);
      expect(promises('2026-12-04 09:00', '-60'), [false]);
      expect(promises('2026-12-04 09:00', '0', level: NagLevel.whisper), [false]);
      expect(promises('-', '2026-12-03 10:00,2026-12-04 10:00'), [true, true]);
      expect(promises('-', '2026-12-03 10:00', level: NagLevel.whisper), [false]);
    });

    test('a disabled reminder makes no promise', () {
      final task = taskOf('2026-12-04 09:00', '0,2026-12-04 18:00');
      final off = TimedReminder.relative('r0', 0, enabled: false, updatedAt: _saved);
      final phone = Phone(task.copyWith(reminders: [off, task.reminders[1]]), '2026-12-01 10:00', paris);
      expect(phone.runs.single.promise, isTrue);
    });

    test('of two at the same time one makes the promise', () {
      expect(promises('2026-12-04 09:00', '0,2026-12-04 09:00'), [true, false]);
    });

    test('once posted, the promise is final', () {
      final phone = Phone(taskOf('2026-12-04 09:00', '0'), '2026-12-04 08:00', paris)..until('2026-12-04 09:01');
      phone.task = taskOf('2026-12-04 09:00', '0', level: NagLevel.whisper);
      phone.pass();
      expect(phone.runs.single.promise, isTrue);
    });

    test('an early reminder snoozed past the due is not closed at the due, and is kept by a Done', () {
      final phone = Phone(taskOf('2026-12-04 09:00', '0,-5'), '2026-12-04 08:00', paris)..until('2026-12-04 08:58');
      phone.runs[1] = phone.runs[1].copyWith(chainStart: phone.at('2026-12-04 09:08'), posted: false);
      phone.until('2026-12-04 09:12');
      expect(phone.alerts, ['12-04 08:55 gentle', '12-04 09:00 gentle', '12-04 09:08 gentle']);
      phone.end(RunEnd.done, becomes: phone.task.copyWith(open: false));
      expect(phone.outcomes, '12-04 08:55 kept/info, 12-04 09:00 kept');
    });
  });

  group('NAG-013:', () {
    Phone rang() => Phone(taskOf('2026-12-04 09:00', '0'), '2026-12-04 08:00', paris)..until('2026-12-04 09:01');

    test(
      'TSK-003: changed or deleted after step 0 is moved, dropped is released, one minute before step 0 is cancelled',
      () {
        expect((rang()..end(RunEnd.changed)).runs.first.outcome, RunOutcome.moved);
        expect((rang()..end(RunEnd.drop)).runs.first.outcome, RunOutcome.released);
        for (final end in [RunEnd.changed, RunEnd.drop]) {
          final phone = Phone(taskOf('2026-12-04 09:00', '0'), '2026-12-04 08:59', paris);
          expect(phone.rules.end(phone.runs, end).single.outcome, RunOutcome.cancelled);
        }
        final phone = Phone(taskOf('2026-12-04 09:00', '0'), '2026-12-04 08:59', paris);
        expect(phone.rules.end(phone.runs, RunEnd.done).single.outcome, RunOutcome.kept);
      },
    );

    test('kept up to 60 minutes, late one second later', () {
      Run doneAt(DateTime now) {
        final phone = rang()..now = now;
        return phone.rules.end(phone.runs, RunEnd.done).single;
      }

      expect(doneAt(DateTime.utc(2026, 12, 4, 9)).outcome, RunOutcome.kept);
      expect(doneAt(DateTime.utc(2026, 12, 4, 9, 0, 1)).outcome, RunOutcome.late);
      expect(doneAt(DateTime.utc(2026, 12, 4, 9, 0, 1)).endedAt, DateTime.utc(2026, 12, 4, 9, 0, 1));
    });

    test('snoozed up to 60 minutes after it came, it has 60 minutes from the end of the snooze', () {
      RunOutcome? doneAfter(Duration press, Duration done) {
        final phone = rang(), nine = phone.at('2026-12-04 09:00');
        phone.now = nine.add(press);
        phone.snooze(60);
        phone.now = nine.add(press + const Duration(hours: 1) + done);
        return phone.rules.end(phone.runs, RunEnd.done).single.outcome;
      }

      const hour = Duration(hours: 1), second = Duration(seconds: 1);
      expect(doneAfter(const Duration(minutes: 3), second), RunOutcome.kept);
      expect(doneAfter(hour, hour), RunOutcome.kept);
      expect(doneAfter(hour, hour + second), RunOutcome.late);
      expect(doneAfter(hour + second, second), RunOutcome.late);
    });

    test('the first hour counts from the time at which it really rang, when native code knows better', () {
      final phone = rang(), rangAt = phone.at('2026-12-04 15:00'); // moved to a new zone by native code
      final run = phone.runs.single.snoozed(
        until: phone.at('2026-12-04 16:03'),
        at: phone.at('2026-12-04 15:03'),
        rang: rangAt,
      );
      phone.now = phone.at('2026-12-04 17:03');
      final done = phone.rules.end([run], RunEnd.done).single;
      expect((done.scheduledAt, done.outcome), (rangAt, RunOutcome.kept));
    });

    test('set again for a zone where its time comes later, it starts with an hour of its own', () {
      final phone = Phone(taskOf('-', '2026-12-04 09:00'), '2026-12-04 08:00', paris)..until('2026-12-04 09:02');
      phone.snooze(60); // at 09:03, where the clock of the phone now stands
      expect((phone.runs.single.chainStart, phone.runs.single.snoozeCount), (phone.at('2026-12-04 10:03'), 1));
      final there = getLocation('America/New_York');
      final reminder = TimedReminder.absolute('r0', wall('2026-12-04 09:00'), zone: there, updatedAt: phone.now);
      phone.end(
        RunEnd.changed,
        becomes: RemindedTask(reminders: [reminder], updatedAt: phone.now),
      );
      expect((phone.runs.single.isLive, phone.runs.single.chainStart), (true, null));
      final nine = toInstant(wall('2026-12-04 09:00'), there);
      for (final (minutes, outcome) in [(60, RunOutcome.kept), (61, RunOutcome.late)]) {
        phone.now = nine.add(_minute * minutes);
        expect(phone.rules.end(phone.runs, RunEnd.done).single.outcome, outcome);
      }
    });

    test('a whole day ends at 4 in the morning also in the night that has 23 hours', () {
      final phone = Phone(taskOf('2027-03-27', '0'), '2027-03-27 08:00', paris)..until('2027-03-27 09:01');
      for (final (hour, minute, outcome) in [(1, 59, RunOutcome.kept), (2, 0, RunOutcome.late)]) {
        phone.now = DateTime.utc(2027, 3, 28, hour, minute); // 03:59 and 04:00 in summer time
        expect(phone.rules.end(phone.runs, RunEnd.done).single.outcome, outcome);
      }
    });

    test('a whole day with a zone of its own ends there, wherever the phone is', () {
      final task = RemindedTask(
        updatedAt: _saved,
        dueDate: DateTime.utc(2026, 12, 4),
        dueZone: getLocation('America/New_York'),
        reminders: [TimedReminder.relative('r0', 0, updatedAt: _saved)],
      );
      final phone = Phone(task, '2026-12-04 08:00', paris)..until('2026-12-04 15:01');
      expect(phone.alerts, ['12-04 15:00 gentle']); // 09:00 in New York
      for (final (minute, outcome) in [(59, RunOutcome.kept), (60, RunOutcome.late)]) {
        phone.now = DateTime.utc(2026, 12, 5, 8, minute); // 03:59 and 04:00 in New York
        expect(phone.rules.end(phone.runs, RunEnd.done).single.outcome, outcome);
      }
    });

    test('a whole day lasts to its last millisecond', () {
      final phone = Phone(taskOf('2026-12-04', '0'), '2026-12-04 08:00', paris)..until('2026-12-04 09:01');
      final end = DateTime.utc(2026, 12, 5, 3); // 04:00
      for (final (at, outcome) in [
        (end.subtract(const Duration(milliseconds: 1)), RunOutcome.kept),
        (end, RunOutcome.late),
      ]) {
        phone.now = at;
        expect(phone.rules.end(phone.runs, RunEnd.done).single.outcome, outcome);
      }
    });

    test('a whole day reminded late in its day still has 60 minutes', () {
      final phone = Phone(taskOf('2026-12-04', '2026-12-05 03:30'), '2026-12-04 08:00', paris)
        ..until('2026-12-05 04:20');
      expect(phone.rules.end(phone.runs, RunEnd.done).single.outcome, RunOutcome.kept);
    });

    test('only the runs of the reminders named are ended, and an ended run stays as it is', () {
      final phone = Phone(taskOf('2026-12-04 09:00', '0,2026-12-04 18:00'), '2026-12-04 08:00', paris);
      phone.runs = phone.rules.end(phone.runs, RunEnd.changed, reminders: {'r1'});
      expect([for (final run in phone.runs) run.outcome], [null, RunOutcome.cancelled]);
      phone.runs = phone.rules.end(phone.runs, RunEnd.done);
      expect([for (final run in phone.runs) run.outcome], [RunOutcome.kept, RunOutcome.cancelled]);
    });
  });
}
