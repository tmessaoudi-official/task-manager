// Prints: what the package gives with no adapter, what TZDateTime gives against REM-002, and timings.
// Run without --enable-asserts, as in a release build:  dart run tool/measure.dart
import 'package:recurrence_spike/recurrence_spike.dart' hide Frequency;
import 'package:rrule/rrule.dart' show RecurrenceRule;
import 'package:timezone/data/latest_all.dart' as data;
import 'package:timezone/timezone.dart' as tz;

import '../test/corpus.dart';
import '../test/invalid_rules.dart';

void main() {
  data.initializeTimeZones();
  final rows = readCorpus();
  var asserts = false;
  assert(asserts = true);
  print('asserts ${asserts ? 'on' : 'off'}');

  print('\n== the package alone: parse the stored rule, ask for the first instance after `after` (wall clock)');
  var wrong = 0;
  for (final row in rows) {
    final start = parseLocal(row['anchor']!);
    var after = row['after']!;
    if (after.endsWith('Z')) {
      after = formatLocal(toWall(parseLocal(after.substring(0, 16)), tz.getLocation(row['zone']!)), timed: true);
    }
    String got;
    try {
      final next = RecurrenceRule.fromString('RRULE:${row['rule']}')
          .getInstances(start: start, after: parseLocal(after))
          .firstOrNull;
      got = next == null ? 'none' : formatLocal(next, timed: row['anchor']!.contains('T'));
    } on Object catch (error) {
      got = error.runtimeType.toString();
    }
    if (got != row['expected']) {
      wrong++;
      print(
        '${row['id']} ${row['rule']} | ${row['anchor']} | ${row['after']} | wants ${row['expected']} | package $got',
      );
    }
  }
  print('$wrong of ${rows.length} rows wrong');

  print('\n== rules that REC-002 forbids and the parser of the package accepts');
  final accepted = [
    for (final rule in invalidRules.keys)
      if (_packageAccepts(rule)) rule,
  ];
  print('${accepted.length} of ${invalidRules.length}: ${accepted.join('  ')}');

  print('\n== tz.TZDateTime(zone, ...) against REM-002, on every row with an instant');
  for (final row in rows.where((row) => row['instant'] != '-')) {
    final wall = parseLocal(row['expected']!);
    final zone = tz.getLocation(row['zone']!);
    final got = formatInstant(tz.TZDateTime(zone, wall.year, wall.month, wall.day, wall.hour, wall.minute).toUtc());
    if (got != row['instant']) {
      print('${row['id']} ${row['expected']} ${row['zone']} | REM-002 ${row['instant']} | TZDateTime $got');
    }
  }

  print('\n== one call, median of 5 after one warm-up, in milliseconds: direct / package');
  for (final (name, rule, anchor, after) in const [
    ('daily, anchor 1 day ago', 'FREQ=DAILY', '2026-12-01T09:00', '2026-12-02T10:00'),
    ('every 2 days, anchor 10 years ago', 'FREQ=DAILY;INTERVAL=2', '2016-12-02T09:00', '2026-12-02T10:00'),
    (
      'weekdays, COUNT=2000, 5 years in',
      'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR;COUNT=2000',
      '2021-12-02T09:00',
      '2026-12-02T10:00',
    ),
    ('last Friday, anchor 10 years ago', 'FREQ=MONTHLY;BYDAY=-1FR', '2016-12-30T09:00', '2026-12-02T10:00'),
    ('last Friday every 2 months, same', 'FREQ=MONTHLY;INTERVAL=2;BYDAY=-1FR', '2016-12-30T09:00', '2026-12-02T10:00'),
    (
      'every 7 days on Monday, Wednesday anchor (never)',
      'FREQ=DAILY;INTERVAL=7;BYDAY=MO',
      '2026-12-02T09:00',
      '2026-12-02T09:00',
    ),
    (
      'every 14 days on Monday, Wednesday anchor (never)',
      'FREQ=DAILY;INTERVAL=14;BYDAY=MO',
      '2026-12-02T09:00',
      '2026-12-02T09:00',
    ),
    (
      'every 12 months on the 31st, April anchor (never)',
      'FREQ=MONTHLY;INTERVAL=12;BYMONTHDAY=31',
      '2027-04-15T09:00',
      '2027-04-15T09:00',
    ),
  ]) {
    double median(RecurrenceEngine engine) {
      final times = [
        for (var i = 0; i < 6; i++)
          (Stopwatch()
                ..start()
                ..also(() => engine.nextOccurrence(rule, anchor, after, null))
                ..stop())
              .elapsedMicroseconds,
      ].sublist(1)..sort();
      return times[2] / 1000;
    }

    print(
      '$name | ${median(const DirectEngine()).toStringAsFixed(3)} / ${median(const PackageEngine()).toStringAsFixed(3)}',
    );
  }
}

bool _packageAccepts(String rule) {
  try {
    RecurrenceRule.fromString('RRULE:$rule');
    return true;
  } on Object {
    return false;
  }
}

extension on Stopwatch {
  void also(void Function() run) => run();
}
