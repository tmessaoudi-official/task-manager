import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart';

import 'corpus.dart';

/// The plan in the notation of the corpus, counted from [day].
String render(List<Fire> plan, DateTime day) => plan
    .map((fire) {
      final minutes = fire.at.difference(day).inMinutes;
      String two(int value) => '$value'.padLeft(2, '0');
      return 'd${minutes ~/ 1440} ${two(minutes % 1440 ~/ 60)}:${two(minutes % 60)}/${fire.channel.name}';
    })
    .join(', ');

void main() {
  initializeTimeZones();
  final day = DateTime.utc(2026, 12, 2);

  final rows = readCorpus('nag-plan');
  test('QLT-003: the corpus has rows', () => expect(rows, isNotEmpty));
  for (final row in rows) {
    test('NAG-003, NAG-004, NAG-005: ${row['id']}', () {
      final plan = planChain(
        NagLevel.values.byName(row['level']!),
        day.add(Duration(minutes: minuteOf(row['t0']!))),
        quietStart: minuteOf(row['quiet_start']!),
        quietEnd: minuteOf(row['quiet_end']!),
        zone: UTC,
      );
      expect(render(plan, day), row['plan']);
      expect([for (final fire in plan) fire.step], List.generate(plan.length, (step) => step));
    });
  }

  test('QLT-004: 10,000 random inputs give the plan of tools/nag_plan.py', () async {
    final random = Random(4);
    final inputs = [
      for (var i = 0; i < 10000; i++)
        (NagLevel.values[random.nextInt(4)], random.nextInt(1440), random.nextInt(1440), random.nextInt(1440)),
    ];
    final python = await Process.start('python3', [
      '-c',
      'import sys; sys.path.insert(0, "../tools"); import nag_plan\n'
          'for line in sys.stdin:\n'
          '    level, *numbers = line.split()\n'
          '    print(nag_plan.render(level, *map(int, numbers)))',
    ]);
    final expected = python.stdout.transform(utf8.decoder).transform(const LineSplitter()).toList();
    final errors = python.stderr.transform(utf8.decoder).join();
    python.stdin.writeAll([for (final (level, t0, start, end) in inputs) '${level.name} $t0 $start $end'], '\n');
    await python.stdin.close();
    expect(await python.exitCode, 0, reason: await errors);
    expect([
      for (final (level, t0, start, end) in inputs)
        render(
          planChain(
            level,
            day.add(Duration(minutes: t0)),
            quietStart: start,
            quietEnd: end,
            zone: UTC,
          ),
          day,
        ),
    ], await expected);
  });

  group('NAG-003: clock changes in Europe/Paris', () {
    final paris = getLocation('Europe/Paris');
    List<DateTime> fires(NagLevel level, DateTime t0, int start, int end) => [
      for (final fire in planChain(level, t0, quietStart: start, quietEnd: end, zone: paris)) fire.at,
    ];

    test('step 0 keeps its seconds and the gaps are elapsed time', () {
      final t0 = DateTime.utc(2027, 3, 28, 0, 50, 7); // 01:50:07, ten minutes before the clock moves forward
      expect(fires(NagLevel.nudge, t0, 0, 0), [
        t0,
        t0.add(const Duration(minutes: 10)),
        t0.add(const Duration(minutes: 30)),
      ]);
    });

    test('a held step fires at quiet_end on the new offset', () {
      final t0 = DateTime.utc(2027, 3, 27, 20, 55); // 21:55, winter time
      expect(fires(NagLevel.nudge, t0, 22 * 60, 7 * 60)[1], DateTime.utc(2027, 3, 28, 5)); // 07:00, summer time
    });

    test('a quiet_end inside the missing hour moves forward by the gap', () {
      final t0 = DateTime.utc(2027, 3, 27, 20, 55);
      expect(fires(NagLevel.nudge, t0, 22 * 60, 2 * 60 + 30)[1], DateTime.utc(2027, 3, 28, 1, 30)); // 03:30
    });

    test('a step held in the repeated hour never fires before the one it follows', () {
      final t0 = DateTime.utc(2027, 10, 31, 1); // the second 02:00
      final plan = fires(NagLevel.nudge, t0, 22 * 60, 2 * 60 + 30);
      expect(plan[1], DateTime.utc(2027, 10, 31, 1, 30)); // the second 02:30
    });
  });
}
