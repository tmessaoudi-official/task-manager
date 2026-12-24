import 'package:timezone/timezone.dart';

import 'zone.dart';

/// How hard a reminder insists (NAG-001): minutes after step 0 and the channel of each fire (NAG-003, NAG-006).
enum NagLevel {
  whisper([(0, Channel.quiet)]),
  nudge([(0, Channel.gentle), (10, Channel.firm), (30, Channel.firm)]),
  nag([
    (0, Channel.gentle),
    (5, Channel.firm),
    (15, Channel.firm),
    (30, Channel.insistent),
    (60, Channel.insistent),
    (120, Channel.urgent),
    (240, Channel.urgent),
  ]),
  alarm([
    (0, Channel.alarm),
    (2, Channel.alarm),
    (5, Channel.alarm),
    (10, Channel.alarm),
    (15, Channel.alarm),
    (20, Channel.alarm),
    (30, Channel.alarm),
  ]);

  const NagLevel(this.steps);

  final List<(int, Channel)> steps;
}

enum Channel { quiet, gentle, firm, insistent, urgent, alarm }

typedef Fire = ({int step, DateTime at, Channel channel});

/// The fires of one reminder run that starts at the instant [t0] (NAG-003 to NAG-005).
///
/// Step 0 fires at [t0]. Each later step comes one gap after the fire before it; one that lands in quiet hours is
/// held until they end. [quietStart] and [quietEnd] are minutes after midnight in [zone]; equal values mean none.
List<Fire> planChain(
  NagLevel level,
  DateTime t0, {
  required int quietStart,
  required int quietEnd,
  required Location zone,
}) {
  final fires = <Fire>[];
  for (final (step, (offset, channel)) in level.steps.indexed) {
    var at = t0;
    if (step > 0) {
      at = fires.last.at.add(Duration(minutes: offset - level.steps[step - 1].$1));
      if (level != NagLevel.alarm) at = _afterQuiet(at, quietStart, quietEnd, zone);
    }
    fires.add((step: step, at: at, channel: channel));
  }
  return fires;
}

DateTime _afterQuiet(DateTime at, int start, int end, Location zone) {
  final wall = toWall(at, zone);
  final minute = minuteOfDay(wall);
  final quiet = start <= end ? start <= minute && minute < end : minute >= start || minute < end;
  if (!quiet) return at;
  final endWall = dateOf(wall).add(Duration(days: end <= minute ? 1 : 0, minutes: end));
  final held = toInstant(endWall, zone);
  // In the hour that a clock change repeats, the first quietEnd can be over already: take the second.
  return held.isBefore(at) ? at.add(endWall.difference(wall)) : held;
}
