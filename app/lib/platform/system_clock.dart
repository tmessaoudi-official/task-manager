import 'package:timezone/timezone.dart';

import '../domain/clock.dart';

/// The only place that reads the time of the device.
///
/// Whole milliseconds, as the database keeps them (DAT-004), so that a time is the same before and after a restart.
class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch, isUtc: true);

  /// The zone of the phone, for the example app: its offsets from now to two years ahead, as the phone itself gives them.
  /// The name of the zone needs native code and comes with M1.
  static Location zone() {
    Duration offsetAt(int instant) => DateTime.fromMillisecondsSinceEpoch(instant).timeZoneOffset;
    const day = Duration.millisecondsPerDay;
    final start = DateTime.now().millisecondsSinceEpoch - 2 * day;
    final changes = [minTime], zones = [_zoneOf(offsetAt(start))];
    for (var at = start; at < start + 730 * day; at += day) {
      if (offsetAt(at) == offsetAt(at + day)) continue;
      var before = at, after = at + day;
      while (after - before > 1) {
        final middle = (before + after) ~/ 2;
        offsetAt(middle) == offsetAt(at) ? before = middle : after = middle;
      }
      changes.add(after);
      zones.add(_zoneOf(offsetAt(after)));
    }
    return Location('phone', changes, [for (final (index, _) in zones.indexed) index], zones);
  }

  static TimeZone _zoneOf(Duration offset) => TimeZone(offset, isDst: false, abbreviation: 'phone');
}
