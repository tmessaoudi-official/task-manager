import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/zone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart';

void main() {
  initializeTimeZones();
  // The day of the change, a wall-clock time in the gap or the overlap, and the instant of REM-002.
  for (final (zone, wall, instant) in [
    ('Europe/Paris', '2027-03-28T02:30', '2027-03-28T01:30'),
    ('Europe/Paris', '2027-10-31T02:30', '2027-10-31T00:30'),
    ('America/New_York', '2027-03-14T02:30', '2027-03-14T07:30'),
    ('America/New_York', '2027-11-07T01:30', '2027-11-07T05:30'),
    ('Australia/Lord_Howe', '2027-10-03T02:15', '2027-10-02T15:45'),
    ('Australia/Lord_Howe', '2027-04-04T01:45', '2027-04-03T14:45'),
  ]) {
    test('REM-002: $wall in $zone', () {
      expect(toInstant(DateTime.parse('$wall:00Z'), getLocation(zone)), DateTime.parse('$instant:00Z'));
    });
  }

  for (final (wall, day) in [('2026-12-03T01:30', '2026-12-02'), ('2026-12-03T04:00', '2026-12-03')]) {
    test('DAT-008: $wall belongs to $day', () {
      final paris = getLocation('Europe/Paris');
      final instant = toInstant(DateTime.parse('$wall:00Z'), paris);
      expect(logicalDay(instant, paris, dayStart: 4 * 60), DateTime.parse('${day}T00:00:00Z'));
    });
  }

  test('DAT-008: a day start inside the repeated hour counts once', () {
    final paris = getLocation('Europe/Paris');
    DateTime dayAt(String instant) => logicalDay(DateTime.parse(instant), paris, dayStart: 2 * 60 + 30);
    // The clocks show 02:15 twice on 31 October 2027; the day starts at the first 02:30, between the two.
    expect(dayAt('2027-10-31T00:15:00Z'), DateTime.utc(2027, 10, 30));
    expect(dayAt('2027-10-31T00:30:00Z'), DateTime.utc(2027, 10, 31));
    expect(dayAt('2027-10-31T01:15:00Z'), DateTime.utc(2027, 10, 31));
    // On 28 March 2027 there is no 02:30; the day starts at 03:30 summer time.
    expect(dayAt('2027-03-28T01:15:00Z'), DateTime.utc(2027, 3, 27));
    expect(dayAt('2027-03-28T01:30:00Z'), DateTime.utc(2027, 3, 28));
  });

  for (final (due, offset, expected) in [
    ('2027-03-28T09:00', -1440, '2027-03-27T09:00'), // one day before keeps the time of day over both clock changes
    ('2027-10-31T09:00', -1440, '2027-10-30T09:00'),
    ('2027-03-28T09:00', -1440 * 2 - 60, '2027-03-26T08:00'),
    ('2027-03-28T09:00', 0, '2027-03-28T09:00'),
    ('2027-03-28T04:00', -120, '2027-03-28T01:00'), // two real hours, over the hour that does not exist
    ('2027-10-31T04:00', -120, '2027-10-31T02:00'),
  ]) {
    test('REM-002: $offset min before $due', () {
      final paris = getLocation('Europe/Paris');
      final instant = relativeInstant(DateTime.parse('$due:00Z'), offset, paris);
      expect(toWall(instant, paris), DateTime.parse('$expected:00Z'));
    });
  }

  /// The rule of REM-002 without its arithmetic: look at the clock of [zone] every five minutes and take the first instant at
  /// which it shows a time. A time that it never shows lies in a gap and moves on by the length of the gap.
  Map<DateTime, DateTime> firstShown(Location zone, DateTime around) {
    final shown = <DateTime, DateTime>{};
    for (var minutes = -4 * 1440; minutes <= 4 * 1440; minutes += 5) {
      final instant = around.add(Duration(minutes: minutes));
      shown.putIfAbsent(instant.add(zone.timeZone(instant.millisecondsSinceEpoch).offset), () => instant);
    }
    return shown;
  }

  test('REM-002: in every zone of the package, on both sides of every clock change until 2030', () {
    final from = DateTime.utc(2026, 12), until = DateTime.utc(2030);
    final seen = <String>{};
    var gaps = 0, changes = 0;
    for (final zone in timeZoneDatabase.locations.values) {
      for (final at in zone.transitionAt) {
        final change = DateTime.fromMillisecondsSinceEpoch(at, isUtc: true);
        if (change.isBefore(from) || !change.isBefore(until)) continue;
        final before = zone.timeZone(at - 1).offset, after = zone.timeZone(at).offset;
        if (before == after || !seen.add('$change $before $after')) continue; // only the name or another zone's change
        changes++;
        final shown = firstShown(zone, change);
        for (var minutes = -36 * 60; minutes <= 36 * 60; minutes += 5) {
          final wall = change.add(before).add(Duration(minutes: minutes));
          final reason = '$wall in ${zone.name}';
          final first = shown[wall];
          if (first == null) gaps++;
          final expected = first ?? shown[wall.add(after - before)];
          expect(toInstant(wall, zone), expected, reason: reason);
          // A day before keeps the time of day, unless that time is in the gap.
          final eve = wall.subtract(const Duration(days: 1));
          expect(
            relativeInstant(wall, -1440, zone),
            shown[eve] ?? shown[eve.add(after - before)],
            reason: 'the day before $reason',
          );
        }
      }
    }
    expect(seen.any((change) => change.startsWith('2027-09-25')), isTrue, reason: 'New Zealand');
    expect(changes, greaterThan(150));
    expect(gaps, greaterThan(1000));
  });

  test('REM-002: the zone data knows the names that phones report', () {
    for (final name in ['Europe/Amsterdam', 'Europe/Stockholm', 'UTC', 'GMT']) {
      expect(getLocation(name).name, name);
    }
  });
}
