import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../domain/day_lists.dart';
import '../domain/nag_plan.dart';
import '../l10n/strings.g.dart';

/// How dates and times are written (UIX-016). Dates and wall-clock times are carried in UTC [DateTime]s.
class Format {
  Format(BuildContext context, this.days)
    : strings = Strings.of(context),
      _locale = Localizations.localeOf(context).toLanguageTag(),
      // Day before month in both languages, as quick-add reads them (CAP-004).
      _dates =
          Localizations.localeOf(context).languageCode ==
              'en' // not shown: a language
          ? 'en_GB' // not shown: a language
          : Localizations.localeOf(context).toLanguageTag(),
      _is24 = MediaQuery.alwaysUse24HourFormatOf(context);

  final Strings strings;
  final DayLists days;
  final String _locale, _dates;
  final bool _is24;

  String day(DateTime date) => switch (days.wordOf(date)) {
    DayWord.yesterday => strings.yesterday,
    DayWord.today => strings.tabToday,
    DayWord.tomorrow => strings.tomorrow,
    null => _date(date, DateFormat.MMMEd(_dates), DateFormat.yMMMEd(_dates)),
  };

  /// "15 December", for the sentence that names its weekday.
  String dayOfMonth(DateTime date) => _date(date, DateFormat.MMMMd(_dates), DateFormat.yMMMMd(_dates));
  String weekday(int weekday) => DateFormat.EEEE(_locale).format(_monday.add(Duration(days: weekday - 1)));

  static final _monday = DateTime.utc(2026, 1, 5);

  String _date(DateTime date, DateFormat short, DateFormat long) {
    final today = days.choices[DayChoice.today]!;
    return (date.year == today.year ? short : long).format(date);
  }

  String time(DateTime wall) => (_is24 ? DateFormat.Hm(_locale) : DateFormat.jm(_locale)).format(wall);
  String minute(int minute) => time(_monday.add(Duration(minutes: minute)));

  String due(DateTime date, int? time) => time == null ? day(date) : strings.dayAndTime(day(date), minute(time));

  String moment(DateTime wall) => strings.dayAndTime(day(DateTime.utc(wall.year, wall.month, wall.day)), time(wall));

  /// With the date even when a word would do.
  String fullMoment(DateTime wall) => strings.dayAndTime(DateFormat.yMMMEd(_dates).format(wall), time(wall));

  /// "2 hours", in the largest unit that fits.
  String length(int minutes) => minutes % 1440 == 0 && minutes > 0
      ? strings.days(minutes ~/ 1440)
      : minutes % 60 == 0 && minutes > 0
      ? strings.hours(minutes ~/ 60)
      : strings.minutes(minutes);

  String level(NagLevel level) => switch (level) {
    NagLevel.whisper => strings.levelWhisper,
    NagLevel.nudge => strings.levelNudge,
    NagLevel.nag => strings.levelNag,
    NagLevel.alarm => strings.levelAlarm,
  };

  String choice(DayChoice choice) => switch (choice) {
    DayChoice.today => strings.tabToday,
    DayChoice.tomorrow => strings.tomorrow,
    DayChoice.weekend => strings.weekend,
    DayChoice.nextWeek => strings.nextWeek,
  };
}
