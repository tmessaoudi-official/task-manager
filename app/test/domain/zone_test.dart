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

  test('REM-002: the zone data knows the names that phones report', () {
    for (final name in ['Europe/Amsterdam', 'Europe/Stockholm', 'UTC', 'GMT']) {
      expect(getLocation(name).name, name);
    }
  });
}
