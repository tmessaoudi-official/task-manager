import 'package:timezone/timezone.dart';

/// The instant of the wall-clock time [wall] (carried in a UTC [DateTime]) by the gap and overlap rule of REM-002.
///
/// The candidates are the offsets in force a day before and a day after. Before comes first, so that of two equal
/// times the first is taken. A time that neither offset can produce lies in a gap: the offset before the gap then
/// moves it forward by the length of the gap.
DateTime toInstant(DateTime wall, Location zone) {
  final before = _offsetAt(wall.subtract(const Duration(days: 1)), zone);
  final after = _offsetAt(wall.add(const Duration(days: 1)), zone);
  for (final offset in {before, after}) {
    final instant = wall.subtract(offset);
    if (_offsetAt(instant, zone) == offset) return instant;
  }
  return wall.subtract(before);
}

/// The wall-clock time that [zone] shows at [instant], carried in a UTC [DateTime].
DateTime toWall(DateTime instant, Location zone) => instant.toUtc().add(_offsetAt(instant, zone));

Duration _offsetAt(DateTime instant, Location zone) => zone.timeZone(instant.millisecondsSinceEpoch).offset;

/// Midnight of the calendar day of [wall].
DateTime dateOf(DateTime wall) => DateTime.utc(wall.year, wall.month, wall.day);

/// The first day of the week that contains [day], for weeks that begin on the weekday [weekStart].
DateTime weekOf(DateTime day, int weekStart) => day.subtract(Duration(days: (day.weekday - weekStart) % 7));

int minuteOfDay(DateTime wall) => wall.hour * 60 + wall.minute;

/// The logical day that contains [instant] (DAT-008); [dayStart] is in minutes after midnight.
DateTime logicalDay(DateTime instant, Location zone, {required int dayStart}) {
  final date = dateOf(toWall(instant, zone));
  final start = toInstant(date.add(Duration(minutes: dayStart)), zone);
  return instant.isBefore(start) ? date.subtract(const Duration(days: 1)) : date;
}

/// The instant [offsetMin] minutes from the wall-clock time [due] (REM-002): whole days move the date and keep the time
/// of day, the remaining minutes are elapsed time.
DateTime relativeInstant(DateTime due, int offsetMin, Location zone) =>
    toInstant(due.add(Duration(days: offsetMin ~/ _day)), zone).add(Duration(minutes: offsetMin.remainder(_day)));

const _day = 24 * 60;
