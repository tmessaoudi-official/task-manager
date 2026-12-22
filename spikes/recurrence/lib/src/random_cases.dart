import 'dart:math';

typedef RandomCase = ({String rule, String anchor, String after, String zone});

/// Zones with one-hour and half-hour changes, both hemispheres, and one without changes.
const randomZones = ['Europe/Paris', 'America/New_York', 'Australia/Lord_Howe', 'Asia/Kolkata'];

/// An endless, repeatable stream of valid rules of REC-002 with an anchor and an `after`.
Iterable<RandomCase> randomCases(int seed) sync* {
  final random = Random(seed);
  T pick<T>(List<T> values) => values[random.nextInt(values.length)];
  bool chance(int percent) => random.nextInt(100) < percent;
  String two(int n) => n.toString().padLeft(2, '0');
  String date(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
  String time(DateTime d) => '${date(d)}T${two(d.hour)}:${two(d.minute)}';

  while (true) {
    final frequency = pick(['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY']);
    var interval = 1;
    if (chance(55)) interval = 2 + random.nextInt(12);
    if (chance(5)) interval = 1 + random.nextInt(999);

    var byDay = <String>{};
    if (chance(40)) {
      byDay = {
        for (var i = 1 + random.nextInt(4); i > 0; i--)
          (frequency == 'MONTHLY' && chance(60) ? '${pick([1, 2, 3, 4, -1])}' : '') +
              pick(['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU']),
      };
    }
    var byMonthDay = <int>{};
    if (frequency != 'WEEKLY' && chance(byDay.isEmpty ? 40 : 10)) {
      byMonthDay = {
        for (var i = 1 + random.nextInt(3); i > 0; i--)
          chance(50) ? pick([28, 29, 30, 31, -1]) : 1 + random.nextInt(31),
      };
    }

    final timed = chance(70);
    var start = DateTime.utc(2015 + random.nextInt(25), 1, 1 + random.nextInt(365));
    if (chance(15)) {
      start = DateTime.utc(start.year, pick([1, 2, 3, 12]), pick([28, 29, 30, 31]));
    }
    // Half of the timed anchors lie where clocks change.
    if (timed) {
      start = start.add(
        Duration(hours: chance(50) ? 1 + random.nextInt(3) : random.nextInt(24), minutes: random.nextInt(60)),
      );
    }

    var end = '';
    if (chance(25)) end = ';COUNT=${1 + random.nextInt(40)}';
    if (end.isEmpty && chance(25)) {
      end = ';UNTIL=${date(start.add(Duration(days: random.nextInt(4000) - 100))).replaceAll('-', '')}';
    }
    final rule =
        'FREQ=$frequency'
        '${interval == 1 ? '' : ';INTERVAL=$interval'}'
        '${byDay.isEmpty ? '' : ';BYDAY=${byDay.join(',')}'}'
        '${byMonthDay.isEmpty ? '' : ';BYMONTHDAY=${byMonthDay.join(',')}'}'
        '$end';

    var after = start.add(Duration(days: random.nextInt(chance(50) ? 60 : 4000) - 10));
    if (timed) after = after.add(Duration(minutes: pick([0, 0, 1, -1, random.nextInt(1440)])));
    final zone = timed && chance(60) ? pick(randomZones) : '-';
    final instant = zone != '-' && chance(50);
    yield (
      rule: rule,
      anchor: timed ? time(start) : date(start),
      after: timed ? '${time(after)}${instant ? 'Z' : ''}' : date(after),
      zone: zone,
    );
  }
}
