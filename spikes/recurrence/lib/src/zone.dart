import 'package:timezone/timezone.dart' as tz;

/// The instant of the wall-clock time [wall] (carried in a UTC [DateTime]) by the gap and overlap rule of REM-002.
///
/// The candidates are the offsets in force a day before and a day after. Before comes first, so that of two equal
/// times the first is taken. A time that neither offset can produce lies in a gap: the offset before the gap then
/// moves it forward by the length of the gap.
DateTime toInstant(DateTime wall, tz.Location zone) {
  final before = _offsetAt(wall.subtract(const Duration(days: 1)), zone);
  final after = _offsetAt(wall.add(const Duration(days: 1)), zone);
  for (final offset in {before, after}) {
    final instant = wall.subtract(offset);
    if (_offsetAt(instant, zone) == offset) return instant;
  }
  return wall.subtract(before);
}

/// The wall-clock time that [zone] shows at [instant].
DateTime toWall(DateTime instant, tz.Location zone) => instant.add(_offsetAt(instant, zone));

Duration _offsetAt(DateTime instant, tz.Location zone) => zone.timeZone(instant.millisecondsSinceEpoch).offset;

/// Reads `YYYY-MM-DD` or `YYYY-MM-DDTHH:MM` as a wall-clock value in a UTC [DateTime].
DateTime parseLocal(String text) {
  final match = RegExp(r'^(\d{4})-(\d\d)-(\d\d)(?:T(\d\d):(\d\d))?$').firstMatch(text);
  if (match != null) {
    int part(int group) => int.parse(match[group] ?? '0');
    final value = DateTime.utc(part(1), part(2), part(3), part(4), part(5));
    // DateTime carries an impossible field over into the next one; such a value is not valid.
    if (formatLocal(value, timed: match[4] != null) == text) return value;
  }
  throw ArgumentError.value(text, 'text', 'is not a date or a local date and time');
}

/// Writes a wall-clock value in the form of the storage rules of DAT-004.
String formatLocal(DateTime wall, {required bool timed}) => wall.toIso8601String().substring(0, timed ? 16 : 10);

/// Writes an instant as `YYYY-MM-DDTHH:MMZ`.
String formatInstant(DateTime instant) => '${formatLocal(instant, timed: true)}Z';
