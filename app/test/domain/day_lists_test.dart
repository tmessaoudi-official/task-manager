import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/day_lists.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/domain/zone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart';

late Location paris;

DateTime wall(String text) => DateTime.parse(text.length > 10 ? '${text.replaceFirst(' ', 'T')}Z' : '${text}T00:00Z');

/// `2026-12-02` is all day, `2026-12-02 15:00` has a time, null is no due.
ListedTask task(
  String id, {
  String? due,
  int priority = 4,
  String key = 'a0',
  String? live,
  String? done,
  bool archived = false,
  Location? zone,
}) {
  final at = due == null ? null : wall(due);
  return ListedTask(
    id: id,
    priority: priority,
    sortKey: key,
    dueDate: at == null ? null : dateOf(at),
    dueMinute: due != null && due.length > 10 ? minuteOfDay(at!) : null,
    dueZone: zone,
    liveRunAt: live == null ? null : toInstant(wall(live), paris),
    completedAt: done == null ? null : toInstant(wall(done), paris),
    inArchivedProject: archived,
  );
}

DayLists at(String now, {int dayStart = 4 * 60, int weekStart = DateTime.monday, Location? zone}) =>
    DayLists(now: toInstant(wall(now), zone ?? paris), zone: zone ?? paris, dayStart: dayStart, weekStart: weekStart);

/// The ids in each group, in order; groups without a task are left out.
Map<TodayGroup, String> today(String now, List<ListedTask> tasks) => {
  for (final entry in at(now).today(tasks).entries) entry.key: ids(entry.value),
};

String ids(List<ListedTask> tasks) => [for (final task in tasks) task.id].join(' ');

List<String> upcoming(DayLists lists, List<ListedTask> tasks) => [
  for (final group in lists.upcoming(tasks))
    '${'${group.first}'.substring(0, 10)}..${'${group.last}'.substring(0, 10)}: ${ids(group.tasks)}',
];

void main() {
  setUpAll(() {
    initializeTimeZones();
    paris = getLocation('Europe/Paris');
  });

  test('TSK-008: a task whose priority is not said is listed as one without', () {
    expect(const ListedTask(id: 'a', sortKey: 'a0').priority, 4);
  });

  test('UIX-016: yesterday, today and tomorrow count from the logical day', () {
    List<DayWord?> words(String now) => [
      for (final date in ['2026-11-30', '2026-12-01', '2026-12-02', '2026-12-03', '2026-12-04'])
        at(now).wordOf(wall(date)),
    ];
    const seen = [null, DayWord.yesterday, DayWord.today, DayWord.tomorrow, null];
    expect(words('2026-12-02 10:00'), seen);
    expect(words('2026-12-03 03:59'), seen);
    expect(words('2026-12-03 04:00'), [null, null, DayWord.yesterday, DayWord.today, DayWord.tomorrow]);
    expect(at('2027-03-28 12:00').wordOf(wall('2027-03-29')), DayWord.tomorrow);
  });

  test('DAT-008: the day starts at midnight unless the caller says otherwise, as the setting does', () {
    expect(DayLists(now: DateTime.utc(2026), zone: UTC).dayStart, Setting.dayStart.read(null));
  });

  test('DAT-008: with a day that starts at midnight, half past midnight is the new day', () {
    final lists = DayLists(now: toInstant(wall('2026-12-03 00:30'), paris), zone: paris);
    final tasks = [
      task('a', due: '2026-12-02'),
      task('b', due: '2026-12-03'),
      task('c', due: '2026-12-02 23:00'),
      task('d', done: '2026-12-02 23:50'),
      task('e', done: '2026-12-03 00:10'),
      task('f', due: '2026-12-04 00:10'),
    ];
    expect(
      {for (final MapEntry(:key, :value) in lists.today(tasks).entries) key: ids(value)},
      {TodayGroup.overdue: 'c a', TodayGroup.allDay: 'b', TodayGroup.done: 'e'},
    );
    expect(upcoming(lists, tasks).first, '2026-12-04..2026-12-04: f');
  });

  group('TSK-008', () {
    test('five groups in their order, each task once', () {
      final groups = at('2026-12-02 10:00').today([
        task('done', done: '2026-12-02 09:00', due: '2026-12-02'),
        task('waits', live: '2026-12-02 09:30'),
        task('allday', due: '2026-12-02', live: '2026-12-02 09:00'),
        task('timed', due: '2026-12-02 15:00'),
        task('late', due: '2026-12-01', live: '2026-12-01 09:00'),
      ]);
      expect(groups.keys, TodayGroup.values);
      expect(groups.values.map(ids), ['late', 'timed', 'allday', 'waits', 'done']);
    });

    test('a group without a task is left out', () {
      expect(today('2026-12-02 10:00', [task('a'), task('b', due: '2026-12-03')]), isEmpty);
    });

    test('the day ends at the start of the next one, not at midnight', () {
      final tasks = [
        task('y', due: '2026-12-02'),
        task('t', due: '2026-12-02 15:00'),
        task('n', due: '2026-12-03 00:30'),
      ];
      const same = {TodayGroup.timed: 't n', TodayGroup.allDay: 'y'};
      expect(today('2026-12-02 20:00', tasks), same);
      expect(today('2026-12-03 02:00', tasks), same);
      expect(today('2026-12-03 04:00', tasks), {TodayGroup.overdue: 't n y'});
    });

    test('a time of today that has passed is still today', () {
      expect(today('2026-12-02 18:00', [task('a', due: '2026-12-02 08:00')]), {TodayGroup.timed: 'a'});
    });

    test('overdue: day by day, and inside a day as today', () {
      expect(
        today('2026-12-04 10:00', [
          task('e', due: '2026-12-02', priority: 2),
          task('f', due: '2026-12-03 01:00', priority: 1),
          task('d', due: '2026-12-02', priority: 1),
          task('g', due: '2026-12-03 08:00'),
          task('c', due: '2026-12-02 23:00'),
          task('a', due: '2026-12-01'),
        ]),
        {TodayGroup.overdue: 'a c f d e g'},
      );
    });

    test('all day: by priority, then manual order, then id', () {
      expect(
        today('2026-12-02 10:00', [
          task('d', due: '2026-12-02', key: 'a1'),
          task('c', due: '2026-12-02', key: 'a0'),
          task('b', due: '2026-12-02', key: 'a0'),
          task('z', due: '2026-12-02', key: 'Zz'),
          task('e', due: '2026-12-02', key: 'a9', priority: 1),
        ]),
        {TodayGroup.allDay: 'e z b c d'},
      );
    });

    test('two at the same time: by priority, then manual order; the zone of the task counts', () {
      final newYork = getLocation('America/New_York');
      expect(
        today('2026-12-02 10:00', [
          task('c', due: '2026-12-02 15:00', key: 'a2'),
          task('b', due: '2026-12-02 15:00', key: 'a1'),
          task('a', due: '2026-12-02 15:00', key: 'a3', priority: 2),
          task('ny', due: '2026-12-02 08:00', zone: newYork), // 14:00 in Paris
          task('late', due: '2026-12-02 23:00', zone: newYork), // 05:00 of the 3rd in Paris
        ]),
        {TodayGroup.timed: 'ny a b c'},
      );
    });

    test('an unanswered reminder: only once it has rung, the oldest first, also with a due that is later', () {
      expect(
        today('2026-12-02 10:00', [
          task('young', live: '2026-12-02 10:00'),
          task('ahead', live: '2026-12-02 10:01'),
          task('old', live: '2026-11-30 09:00', due: '2026-12-20'),
        ]),
        {TodayGroup.unanswered: 'old young'},
      );
    });

    test('completed today: the logical day, the newest first', () {
      expect(
        today('2026-12-02 10:00', [
          task('y', done: '2026-12-02 03:59'),
          task('a', done: '2026-12-02 04:00'),
          task('b', done: '2026-12-02 09:00', due: '2026-11-01'),
        ]),
        {TodayGroup.done: 'b a'},
      );
    });

    test('a bell stands where a reminder has rung and waits', () {
      final lists = at('2026-12-02 10:00');
      expect(lists.hasBell(task('a', live: '2026-12-02 10:00')), isTrue);
      expect(lists.hasBell(task('b', live: '2026-12-02 10:01')), isFalse);
      expect(lists.hasBell(task('c')), isFalse);
    });

    test('TSK-005: open tasks of an archived project are in no list, except while a reminder waits for an answer', () {
      final tasks = [
        task('a', due: '2026-12-01', archived: true),
        task('b', due: '2026-12-05', archived: true),
        task('c', live: '2026-12-02 11:00', archived: true),
        task('d', done: '2026-12-02 09:00', archived: true),
        task('e', live: '2026-12-02 09:00', archived: true),
        task('f', due: '2026-12-01', live: '2026-12-01 09:00', archived: true),
        task('g', due: '2026-12-05', live: '2026-12-02 09:30', archived: true),
      ];
      expect(today('2026-12-02 10:00', tasks), {
        TodayGroup.overdue: 'f',
        TodayGroup.unanswered: 'e g',
        TodayGroup.done: 'd',
      });
      expect(upcoming(at('2026-12-02 10:00'), tasks), isEmpty);
    });
  });

  group('TSK-009', () {
    // 2 December 2026 is a Wednesday.
    test('seven single days, then weeks; the first one holds what the days leave', () {
      expect(
        upcoming(at('2026-12-02 10:00'), [
          for (final due in ['12-02', '12-03', '12-09', '12-10', '12-13', '12-14', '12-20', '12-28'])
            task(due.substring(3), due: '2026-$due'),
          task('none'),
          task('done', due: '2026-12-04', done: '2026-12-02 09:00'),
        ]),
        [
          '2026-12-03..2026-12-03: 03',
          '2026-12-09..2026-12-09: 09',
          '2026-12-10..2026-12-13: 10 13',
          '2026-12-14..2026-12-20: 14 20',
          '2026-12-28..2027-01-03: 28',
        ],
      );
    });

    test('weeks begin on the day of the setting', () {
      final tasks = [task('a', due: '2026-12-12'), task('b', due: '2026-12-13')];
      expect(upcoming(at('2026-12-02 10:00', weekStart: DateTime.sunday), tasks), [
        '2026-12-10..2026-12-12: a',
        '2026-12-13..2026-12-19: b',
      ]);
    });

    test('a due before the start of the day belongs to the evening before', () {
      expect(
        upcoming(at('2026-12-02 10:00'), [task('a', due: '2026-12-04 03:59'), task('b', due: '2026-12-04 04:00')]),
        ['2026-12-03..2026-12-03: a', '2026-12-04..2026-12-04: b'],
      );
    });

    test('inside a day the times come first, inside a week the days', () {
      expect(
        upcoming(at('2026-12-02 10:00'), [
          task('d', due: '2026-12-15 08:00', priority: 1),
          task('c', due: '2026-12-14'),
          task('b', due: '2026-12-03'),
          task('a', due: '2026-12-03 23:00'),
        ]),
        ['2026-12-03..2026-12-03: a b', '2026-12-14..2026-12-20: c d'],
      );
    });
  });

  group('TSK-010', () {
    String on(DateTime date) => '$date'.substring(5, 10);
    List<String> choices(DayLists lists) => [
      for (final MapEntry(:key, :value) in lists.choices.entries) '${key.name} ${on(value)}',
    ];

    test('today, tomorrow, the coming Saturday and the first day of next week', () {
      // Wednesday, Friday, Saturday, Sunday; the week begins on Monday
      expect(choices(at('2026-12-02 10:00')), ['today 12-02', 'tomorrow 12-03', 'weekend 12-05', 'nextWeek 12-07']);
      expect(choices(at('2026-12-04 10:00')), ['today 12-04', 'tomorrow 12-05', 'weekend 12-05', 'nextWeek 12-07']);
      expect(choices(at('2026-12-05 10:00')), ['today 12-05', 'tomorrow 12-06', 'nextWeek 12-07']);
      expect(choices(at('2026-12-06 10:00')), ['today 12-06', 'tomorrow 12-07', 'nextWeek 12-07']);
      expect(choices(at('2026-12-06 10:00', weekStart: DateTime.sunday)).last, 'nextWeek 12-13');
      expect(choices(at('2026-12-05 03:59')).first, 'today 12-04'); // the night after Friday
    });

    test('the time of day stays; before the start of the day it is the night that ends the day', () {
      for (final (now, time, today, tomorrow) in [
        ('2026-12-02 22:00', '00:30', '12-03', '12-04'),
        ('2026-12-02 22:00', '15:00', '12-02', '12-03'),
        ('2026-12-03 01:00', '00:30', '12-03', '12-04'),
        ('2026-12-03 01:00', '15:00', '12-02', '12-03'),
        ('2026-12-03 01:00', '04:00', '12-02', '12-03'),
      ]) {
        final lists = at(now), moved = task('a', due: '2026-11-01 $time');
        expect(on(lists.dueDateOn(lists.choices[DayChoice.today]!, moved)), today, reason: '$now $time');
        expect(on(lists.dueDateOn(lists.choices[DayChoice.tomorrow]!, moved)), tomorrow, reason: '$now $time');
      }
    });

    test('all day: the day itself', () {
      expect(on(at('2026-12-03 01:00').dueDateOn(wall('2026-12-02'), task('a', due: '2026-11-01'))), '12-02');
    });

    test('a task with its own zone keeps its time there and stands under the day of the phone', () {
      for (final (zone, time, date) in [
        ('Asia/Tokyo', '09:00', '12-03'), // 01:00 in Paris
        ('Asia/Tokyo', '13:00', '12-02'), // 05:00
        ('Pacific/Auckland', '01:00', '12-03'), // 13:00 of the day before
        ('America/Los_Angeles', '20:00', '12-01'), // 05:00 of the next day
      ]) {
        final moved = task('a', due: '2026-11-01 $time', zone: getLocation(zone));
        expect(on(at('2026-12-02 10:00').dueDateOn(wall('2026-12-02'), moved)), date, reason: '$zone $time');
      }
    });

    test('the task stands under the day that was chosen, in every zone and when the clocks change', () {
      final random = Random(2);
      final zones = [
        for (final name in ['Europe/Paris', 'America/New_York', 'Australia/Lord_Howe', 'Europe/Amsterdam'])
          getLocation(name),
      ];
      // The days before the clock changes of 2027 in these zones, for half of the rounds.
      final near = [
        for (final day in ['03-13', '03-27', '04-03', '10-02', '10-30', '11-06']) wall('2027-$day'),
      ];
      var nextDay = 0;
      for (var round = 0; round < 20000; round++) {
        final zone = zones[random.nextInt(4)], own = random.nextBool() ? null : zones[random.nextInt(4)];
        final day = random.nextBool() ? near[random.nextInt(6)] : DateTime.utc(2027, 1, 1 + random.nextInt(365));
        final now = day.add(Duration(minutes: random.nextInt(2 * 1440)));
        final lists = DayLists(now: now, zone: zone, dayStart: random.nextInt(7) * 60);
        final minute = random.nextInt(1440);
        final moved = ListedTask(id: 'a', sortKey: 'a0', dueDate: DateTime.utc(2026), dueMinute: minute, dueZone: own);
        for (final chosen in lists.choices.values) {
          DateTime on(DateTime date) => toInstant(date.add(Duration(minutes: minute)), own ?? zone);
          DateTime landsOn(DateTime date) => logicalDay(on(date), zone, dayStart: lists.dayStart);
          final date = lists.dueDateOn(chosen, moved);
          if (landsOn(date) == chosen) continue;
          // A clock change here or there can leave a day without the time of another zone: the next day then.
          nextDay++;
          expect(own, isNot(anyOf(isNull, zone)));
          expect(landsOn(date), chosen.add(const Duration(days: 1)));
          expect(landsOn(date.subtract(const Duration(days: 1))).isBefore(chosen), isTrue);
        }
      }
      expect(nextDay, greaterThan(0));
    });
  });

  test(
    'TSK-008, TSK-009: no open task with a due or a waiting reminder is lost, in any zone, also when clocks change',
    () {
      final random = Random(1);
      for (final name in ['Europe/Paris', 'America/New_York', 'Australia/Lord_Howe', 'Europe/Amsterdam']) {
        final zone = getLocation(name);
        for (var round = 0; round < 500; round++) {
          final now = DateTime.utc(2027, 3, 1).add(Duration(minutes: random.nextInt(400 * 1440)));
          final lists = DayLists(
            now: now,
            zone: zone,
            dayStart: random.nextInt(7) * 60,
            weekStart: 1 + random.nextInt(7),
          );
          final tasks = [
            for (var i = 0; i < 12; i++)
              ListedTask(
                id: '$i',
                sortKey: 'a0',
                dueDate: random.nextInt(4) == 0 ? null : dateOf(now).add(Duration(days: random.nextInt(40) - 10)),
                dueMinute: random.nextBool() ? random.nextInt(1440) : null,
                liveRunAt: random.nextInt(4) == 0 ? now.add(Duration(minutes: random.nextInt(100) - 50)) : null,
              ),
          ];
          final groups = lists.today(tasks), later = lists.upcoming(tasks);
          final waiting = groups[TodayGroup.unanswered] ?? [];
          for (final task in tasks) {
            final here = groups.values.where((list) => list.contains(task)).length;
            final ahead = later.where((group) => group.tasks.contains(task)).length;
            expect(here, lessThan(2));
            expect(
              here + ahead,
              task.dueDate == null ? (lists.hasBell(task) ? 1 : 0) : (waiting.contains(task) ? 2 : 1),
            );
          }
          for (final (index, group) in later.indexed) {
            expect(group.tasks, isNotEmpty);
            expect(group.last.isBefore(group.first), isFalse);
            if (index > 0) expect(group.first.isAfter(later[index - 1].last), isTrue);
          }
        }
      }
    },
  );
}
