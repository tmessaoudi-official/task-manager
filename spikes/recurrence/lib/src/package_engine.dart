import 'package:rrule/rrule.dart' as rr;

import 'engine.dart';
import 'rule.dart';

/// REC-002 over the `rrule` package.
class PackageEngine extends RecurrenceEngine {
  const PackageEngine();

  @override
  DateTime? firstAfter(Rule rule, DateTime anchor, DateTime after) {
    // The package reads UNTIL=20261205 as midnight, which would exclude an occurrence at 09:00 of that day.
    final until = rule.until?.add(const Duration(hours: 23, minutes: 59));
    var series = _convert(rule, until: until, count: rule.count);
    // The package counts only occurrences that match the rule; here the anchor always counts as one.
    if (rule.count case final count? when !_matches(series, anchor)) {
      if (count == 1) return null;
      series = _convert(rule, until: until, count: count - 1);
    }
    return series.getInstances(start: anchor, after: after).firstOrNull;
  }

  static bool _matches(rr.RecurrenceRule series, DateTime anchor) =>
      series.getInstances(start: anchor, before: anchor, includeBefore: true).isNotEmpty;

  static rr.RecurrenceRule _convert(Rule rule, {DateTime? until, int? count}) => rr.RecurrenceRule(
    frequency: switch (rule.frequency) {
      Frequency.daily => rr.Frequency.daily,
      Frequency.weekly => rr.Frequency.weekly,
      Frequency.monthly => rr.Frequency.monthly,
      Frequency.yearly => rr.Frequency.yearly,
    },
    interval: rule.interval,
    byWeekDays: [for (final entry in rule.byDay) rr.ByWeekDayEntry(entry.weekday, entry.ordinal)],
    byMonthDays: rule.byMonthDay,
    until: until,
    count: count,
  );
}
