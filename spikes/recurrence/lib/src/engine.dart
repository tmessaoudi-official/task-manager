import 'package:timezone/timezone.dart' as tz;

import 'rule.dart';
import 'zone.dart';

/// The interface of REC-008. The two implementations differ only in [firstAfter].
abstract class RecurrenceEngine {
  const RecurrenceEngine();

  /// The next occurrence as a wall-clock value in the form of [anchor], or null when the series is over.
  ///
  /// [anchor] is `YYYY-MM-DD` or `YYYY-MM-DDTHH:MM` and is always the first occurrence.
  /// [after] has the same form and is compared on the wall clock, or ends in `Z` and is an instant: then the first
  /// occurrence whose instant in [zone] is strictly later is returned. An instant needs a timed anchor and a zone.
  String? nextOccurrence(String rule, String anchor, String after, tz.Location? zone) {
    final parsed = Rule.parse(rule);
    final start = parseLocal(anchor);
    final timed = anchor.contains('T');
    final isInstant = after.endsWith('Z');
    final limit = parseLocal(isInstant ? after.substring(0, after.length - 1) : after);
    if (after.contains('T') != timed) {
      throw ArgumentError.value(after, 'after', 'must have the form of the anchor');
    }
    if (!isInstant) {
      final next = _next(parsed, start, limit);
      return next == null ? null : formatLocal(next, timed: timed);
    }
    if (zone == null) throw ArgumentError.notNull('zone');
    // No clock change moves an occurrence by two days, so nothing is missed by starting that much earlier.
    DateTime? next = toWall(limit, zone).subtract(const Duration(days: 2));
    do {
      next = _next(parsed, start, next!);
    } while (next != null && !toInstant(next, zone).isAfter(limit));
    return next == null ? null : formatLocal(next, timed: timed);
  }

  /// REC-003: the first occurrence later than both the current one, [key], and the instant [completedAt].
  ///
  /// Both answers lie in the same series, so the later one is the first that satisfies both conditions.
  String? nextAfterCompletion(String rule, String anchor, String key, String completedAt, tz.Location zone) {
    final afterKey = nextOccurrence(rule, anchor, key, zone);
    final afterInstant = nextOccurrence(rule, anchor, completedAt, zone);
    if (afterKey == null || afterInstant == null) return null;
    return afterKey.compareTo(afterInstant) > 0 ? afterKey : afterInstant;
  }

  /// The anchor is the first occurrence, whether or not it matches the rule, unless the series ends before it.
  DateTime? _next(Rule rule, DateTime anchor, DateTime after) {
    if (!after.isBefore(anchor)) return firstAfter(rule, anchor, after);
    final until = rule.until;
    return until != null && dayOf(anchor).isAfter(until) ? null : anchor;
  }

  /// The first occurrence strictly later than [after], where `after >= anchor` and the anchor is occurrence number one.
  DateTime? firstAfter(Rule rule, DateTime anchor, DateTime after);
}

/// Midnight of the day of [wall].
DateTime dayOf(DateTime wall) => DateTime.utc(wall.year, wall.month, wall.day);
