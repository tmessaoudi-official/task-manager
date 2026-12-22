// Writes the random cases of the comparison test with the result of the direct engine, for tool/crosscheck.py random.
//   dart run tool/dump_random.dart ../../var/recurrence/random.tsv 25000 5
import 'dart:io';

import 'package:recurrence_spike/recurrence_spike.dart';
import 'package:timezone/data/latest_all.dart' as data;
import 'package:timezone/timezone.dart' as tz;

void main(List<String> args) {
  data.initializeTimeZones();
  final lines = ['id\trule\tanchor\tafter\tzone\texpected\tinstant\tnote'];
  for (final (i, c) in randomCases(int.parse(args[2])).take(int.parse(args[1])).indexed) {
    final zone = c.zone == '-' ? null : tz.getLocation(c.zone);
    final next = const DirectEngine().nextOccurrence(c.rule, c.anchor, c.after, zone);
    final instant = next == null || zone == null ? '-' : formatInstant(toInstant(parseLocal(next), zone));
    lines.add(['R$i', c.rule, c.anchor, c.after, c.zone, next ?? 'none', instant, '-'].join('\t'));
  }
  File(args[0]).writeAsStringSync('${lines.join('\n')}\n');
}
