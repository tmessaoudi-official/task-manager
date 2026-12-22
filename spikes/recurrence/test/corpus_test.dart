import 'package:recurrence_spike/recurrence_spike.dart';
import 'package:test/test.dart';
import 'package:timezone/data/latest_all.dart' as data;
import 'package:timezone/timezone.dart' as tz;

import 'corpus.dart';

void main() {
  data.initializeTimeZones();
  final rows = readCorpus();

  test('the corpus has at least 80 rows with unique ids', () {
    expect(rows.length, greaterThanOrEqualTo(80));
    expect(rows.map((row) => row['id']).toSet(), hasLength(rows.length));
  });

  for (final engine in const [DirectEngine(), PackageEngine()]) {
    group('${engine.runtimeType}', () {
      for (final row in rows) {
        test('${row['id']} ${row['rule']} after ${row['after']}', () {
          final zone = row['zone'] == '-' ? null : tz.getLocation(row['zone']!);
          final next = engine.nextOccurrence(row['rule']!, row['anchor']!, row['after']!, zone);
          expect(next ?? 'none', row['expected'], reason: row['note']);
          final instant = next == null || zone == null ? '-' : formatInstant(toInstant(parseLocal(next), zone));
          expect(instant, row['instant'], reason: row['note']);
        });
      }
    });
  }
}
