import 'engine.dart';
import 'rule.dart';

/// REC-002 written directly, with no package.
///
/// Time is cut into periods of one FREQ. Every INTERVAL-th period, counted from the one of the anchor, is active, and
/// the days of an active period that match the rule are occurrences.
class DirectEngine extends RecurrenceEngine {
  const DirectEngine();

  /// Dates are stored with four digits of year (DAT-004); a rule that never matches ends here.
  static const _lastYear = 9999;

  @override
  DateTime? firstAfter(Rule rule, DateTime anchor, DateTime after) {
    final firstDay = dayOf(anchor);
    final time = anchor.difference(firstDay);
    final count = rule.count;
    final until = rule.until;
    var seen = 1; // The anchor.
    // Without COUNT, nothing before the period of `after` matters.
    var step = count != null ? 0 : _periodsBetween(rule.frequency, anchor, after) ~/ rule.interval;
    for (; true; step++) {
      final start = _periodStart(rule.frequency, firstDay, step * rule.interval);
      if (start.year > _lastYear) return null;
      final end = _periodStart(rule.frequency, firstDay, step * rule.interval + 1);
      for (var day = start; day.isBefore(end); day = day.add(const Duration(days: 1))) {
        if (!day.isAfter(firstDay) || !_matches(rule, firstDay, day)) continue;
        if (day.year > _lastYear || (until != null && day.isAfter(until))) return null;
        if (count != null && ++seen > count) return null;
        final occurrence = day.add(time);
        if (occurrence.isAfter(after)) return occurrence;
      }
      if (until != null && end.isAfter(until)) return null;
    }
  }

  static DateTime _periodStart(Frequency frequency, DateTime day, int periods) => switch (frequency) {
    Frequency.daily => DateTime.utc(day.year, day.month, day.day + periods),
    Frequency.weekly => DateTime.utc(day.year, day.month, day.day - (day.weekday - 1) + 7 * periods),
    Frequency.monthly => DateTime.utc(day.year, day.month + periods),
    Frequency.yearly => DateTime.utc(day.year + periods),
  };

  static int _periodsBetween(Frequency frequency, DateTime from, DateTime to) => switch (frequency) {
    Frequency.daily => dayOf(to).difference(dayOf(from)).inDays,
    Frequency.weekly => _periodStart(frequency, to, 0).difference(_periodStart(frequency, from, 0)).inDays ~/ 7,
    Frequency.monthly => (to.year - from.year) * 12 + to.month - from.month,
    Frequency.yearly => to.year - from.year,
  };

  /// Whether [day], inside an active period, matches. What the rule leaves open is taken from the anchor.
  static bool _matches(Rule rule, DateTime anchor, DateTime day) {
    if (rule.byDay.isEmpty && rule.byMonthDay.isEmpty) {
      return switch (rule.frequency) {
        Frequency.daily => true,
        Frequency.weekly => day.weekday == anchor.weekday,
        Frequency.monthly => day.day == anchor.day,
        Frequency.yearly => day.day == anchor.day && day.month == anchor.month,
      };
    }
    final daysInMonth = DateTime.utc(day.year, day.month + 1, 0).day;
    bool weekday(WeekdayEntry entry) =>
        entry.weekday == day.weekday &&
        switch (entry.ordinal) {
          null => true,
          -1 => day.day + 7 > daysInMonth,
          final ordinal => (day.day - 1) ~/ 7 + 1 == ordinal,
        };
    return (rule.byDay.isEmpty || rule.byDay.any(weekday)) &&
        (rule.byMonthDay.isEmpty || rule.byMonthDay.any((d) => day.day == (d == -1 ? daysInMonth : d)));
  }
}
