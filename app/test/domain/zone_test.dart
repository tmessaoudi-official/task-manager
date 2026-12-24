import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/zone.dart';
import 'package:timezone/data/latest.dart';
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
}
