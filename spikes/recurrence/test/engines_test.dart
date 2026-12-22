import 'package:recurrence_spike/recurrence_spike.dart';
import 'package:test/test.dart';
import 'package:timezone/data/latest_all.dart' as data;
import 'package:timezone/timezone.dart' as tz;

const seed = 5;
const cases = 25000;

void main() {
  data.initializeTimeZones();
  const direct = DirectEngine();
  const package = PackageEngine();

  test('both engines agree on $cases random rules (seed $seed)', () {
    var none = 0;
    for (final (i, c) in randomCases(seed).take(cases).indexed) {
      final zone = c.zone == '-' ? null : tz.getLocation(c.zone);
      final a = direct.nextOccurrence(c.rule, c.anchor, c.after, zone);
      final b = package.nextOccurrence(c.rule, c.anchor, c.after, zone);
      expect(a, b, reason: 'case $i: $c');
      if (a == null) none++;
    }
    print('$cases cases compared, $none of them with no further occurrence');
    // Guards the generator: it must produce both kinds of result in numbers.
    expect(none, inInclusiveRange(1000, cases ~/ 2));
  }, timeout: const Timeout(Duration(minutes: 8)));

  for (final engine in const [direct, package]) {
    test('${engine.runtimeType}: a daily task inside a clock change fires once a day (REC-008)', () {
      for (final (name, time) in const [
        ('Europe/Paris', '02:30'),
        ('America/New_York', '02:30'),
        ('America/New_York', '01:30'),
        ('Australia/Lord_Howe', '02:15'),
        ('Australia/Lord_Howe', '01:45'),
      ]) {
        final zone = tz.getLocation(name);
        var occurrence = '2026-01-01T$time';
        var instant = toInstant(parseLocal(occurrence), zone);
        for (var day = 2; day <= 1096; day++) {
          final next = engine.nextOccurrence('FREQ=DAILY', '2026-01-01T$time', formatInstant(instant), zone)!;
          expect(parseLocal(next), DateTime.utc(2026, 1, day, parseLocal(next).hour, parseLocal(next).minute));
          expect(next.substring(11), time);
          occurrence = next;
          final nextInstant = toInstant(parseLocal(next), zone);
          expect(nextInstant.isAfter(instant), isTrue, reason: '$name $next');
          instant = nextInstant;
        }
        expect(occurrence, '2028-12-31T$time');
      }
    });
  }

  test('nextAfterCompletion is the first occurrence later than the key and the completion (REC-003)', () {
    const daily = 'FREQ=DAILY';
    final paris = tz.getLocation('Europe/Paris');
    String? next(String key, String completedAt) =>
        direct.nextAfterCompletion(daily, '2026-12-02T09:00', key, completedAt, paris);
    expect(next('2026-12-02T09:00', '2026-12-05T09:00Z'), '2026-12-06T09:00', reason: 'accept check of REC-003');
    expect(next('2026-12-02T09:00', '2026-12-02T07:00Z'), '2026-12-03T09:00', reason: 'completed an hour early');

    // Against a walk through the series, one occurrence at a time.
    var compared = 0;
    for (final c in randomCases(seed + 1).where((c) => c.after.endsWith('Z')).take(2000)) {
      final zone = tz.getLocation(c.zone);
      final key = c.anchor;
      var expected = direct.nextOccurrence(c.rule, c.anchor, key, zone);
      while (expected != null && !toInstant(parseLocal(expected), zone).isAfter(parseLocal(c.after.substring(0, 16)))) {
        expected = direct.nextOccurrence(c.rule, c.anchor, expected, zone);
      }
      expect(direct.nextAfterCompletion(c.rule, c.anchor, key, c.after, zone), expected, reason: '$c');
      compared++;
    }
    expect(compared, 2000);
  });

  test('the COUNT proposed for REC-007 keeps the length of the series when an occurrence is moved', () {
    List<String> series(String rule, String anchor) {
      final all = [anchor];
      for (var next = direct.nextOccurrence(rule, anchor, anchor, null); next != null;) {
        all.add(next);
        next = direct.nextOccurrence(rule, anchor, next, null);
      }
      return all;
    }

    const count = 10;
    final old = series('FREQ=WEEKLY;BYDAY=MO;COUNT=$count', '2026-12-07');
    const key = '2027-01-04';
    final before = old.where((date) => date.compareTo(key) < 0).length;
    expect(before, 4, reason: 'the fifth occurrence is the current one');
    // Moved one day later, one day earlier, and to a day before the fourth occurrence.
    for (final (day, anchor) in const [('TU', '2027-01-05'), ('SU', '2027-01-03'), ('SU', '2026-12-27')]) {
      final rest = series('FREQ=WEEKLY;BYDAY=$day;COUNT=${count - before}', anchor);
      expect(rest.first, anchor);
      expect(before + rest.length, count, reason: '$day $anchor');
    }
  });

  test('mixed forms are refused', () {
    final paris = tz.getLocation('Europe/Paris');
    for (final (anchor, after, zone) in [
      ('2026-12-02', '2026-12-02T09:00', null),
      ('2026-12-02T09:00', '2026-12-02', null),
      ('2026-12-02', '2026-12-02T09:00Z', paris),
      ('2026-12-02T09:00', '2026-12-02T09:00Z', null),
      ('2026-02-30', '2026-12-02', null),
    ]) {
      expect(() => direct.nextOccurrence('FREQ=DAILY', anchor, after, zone), throwsArgumentError);
    }
  });
}
