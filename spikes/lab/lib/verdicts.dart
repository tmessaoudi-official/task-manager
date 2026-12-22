/// Reads the lab's own report and compares it with the acceptance figures of docs/spec/13-milestones.md.
/// Used on the phone, by the emulator tests and by tool/read_report.dart, so that all three judge alike.
library;

typedef Json = Map<String, Object?>;

class Verdict {
  const Verdict(this.ok, this.text);

  /// Null while there is not enough to judge.
  final bool? ok;
  final String text;

  @override
  String toString() =>
      '${ok == null
          ? 'open'
          : ok!
          ? 'pass'
          : 'FAIL'}: $text';
}

List<Json> _rows(Json report, String key) => (report[key]! as List).cast<Json>();
Json _data(Json row) => row['data']! as Json;

/// The value below which [share] of the list lies (nearest rank).
int percentile(List<int> values, double share) {
  final sorted = [...values]..sort();
  return sorted[((sorted.length * share).ceil() - 1).clamp(0, sorted.length - 1)];
}

String seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';

/// SPK-001: every fire of the chain arrived, at most 5,000 ms late, while the comparison alarms show the condition.
/// With [recordOnly] the figures are stated and not judged.
Verdict chain(Json report, String test, {bool recordOnly = false}) {
  // Only the latest start counts; a test can be repeated.
  final starts = _rows(report, 'events').where((e) => e['kind'] == 'chain_started' && _data(e)['test'] == test);
  if (starts.isEmpty) return const Verdict(null, 'not started');
  final since = starts.last['at']! as int;
  final steps = _data(starts.last)['steps']! as int;
  bool mine(Json f) => f['test'] == test && (f['planned_at']! as int) >= since;
  final exact = _rows(report, 'fires').where((f) => mine(f) && f['kind'] == 'exact').toList();
  final control = _rows(report, 'fires').where((f) => mine(f) && f['kind'] == 'control').toList();
  final caughtUp = _rows(
    report,
    'deliveries',
  ).where((d) => d['run_id'] == test && d['catch_up'] == 1 && (d['planned_at']! as int) >= since).length;

  if (exact.isEmpty && caughtUp == 0) return Verdict(null, 'waiting, 0 of $steps');
  final late = exact.map(lateness).toList();
  final worst = late.isEmpty ? 0 : late.reduce((a, b) => a > b ? a : b);
  final doze = exact.where((f) => _data(f)['doze'] == true).length;
  final controlWorst = control.isEmpty ? null : control.map(lateness).reduce((a, b) => a > b ? a : b);
  final text = [
    '${exact.length} of $steps fired',
    if (late.isNotEmpty) 'latest ${seconds(worst)} late',
    if (caughtUp > 0) '$caughtUp announced as missed',
    if (doze > 0) '$doze in deep Doze',
    if (controlWorst != null) 'ordinary alarms up to ${seconds(controlWorst)} late',
  ].join(', ');
  if (recordOnly) return Verdict(null, text);
  if (caughtUp > 0 || worst > 5000) return Verdict(false, text);
  return Verdict(exact.length == steps ? true : null, text);
}

/// Late by the wall clock, or by the clock since boot when that one says more: a corrected wall clock hides nothing.
int lateness(Json fire) {
  final wall = (fire['fired_at']! as int) - (fire['planned_at']! as int);
  if (fire['boot'] != fire['planned_boot']) return wall;
  final elapsed = (fire['fired_elapsed']! as int) - (fire['planned_elapsed']! as int);
  return elapsed > wall ? elapsed : wall;
}

/// SPK-002, first half: receiver under 500 ms for 95 % of [wanted] presses.
Verdict receiver(Json report, String test, int wanted) {
  final presses = _rows(report, 'presses').where((p) => p['test'] == test).toList();
  if (presses.isEmpty) return const Verdict(null, 'not started');
  final p95 = percentile([for (final p in presses) (p['receiver_us']! as int) ~/ 1000], 0.95);
  final text = '${presses.length} of $wanted presses, 95 % handled within $p95 ms';
  return Verdict(presses.length < wanted ? null : p95 < 500, text);
}

/// SPK-002, second half: drained within 10 s of the press in 95 % of cases with the app not running.
/// A press counts only when its process was younger than 5 seconds: otherwise the app was running after all.
Verdict coldDrain(Json report, String test, int wanted) {
  final presses = _rows(report, 'presses').where((p) => p['test'] == test).toList();
  if (presses.isEmpty) return const Verdict(null, 'not started');
  final cold = presses.where((p) => (p['process_age_ms']! as int) < 5000).toList();
  if (cold.isEmpty) return Verdict(null, '${presses.length} presses, none with the app closed');
  final drained = [
    for (final p in cold)
      if (p['acked_elapsed'] != null) (p['acked_elapsed']! as int) - (p['received_elapsed']! as int),
  ];
  final inTime = drained.where((ms) => ms <= 10000).length;
  final share = inTime / cold.length;
  final text = [
    '${cold.length} of $wanted presses with the app closed',
    '$inTime applied within 10 s',
    if (drained.isNotEmpty) '95 % within ${seconds(percentile(drained, 0.95))}',
    if (drained.length < cold.length) '${cold.length - drained.length} still waiting',
  ].join(', ');
  return Verdict(presses.length < wanted ? null : share >= 0.95, text);
}

/// SPK-002: every engine, with or without the app on screen, lived in the process of that name.
Verdict oneProcess(Json report) {
  final attached = _rows(report, 'events').where((e) => e['kind'] == 'engine_attached').toList();
  final headless = attached.where((e) => _data(e)['headless'] == true);
  if (headless.isEmpty) return const Verdict(null, 'no headless engine yet');
  final pressPids = {for (final p in _rows(report, 'presses')) p['pid']};
  final shared = headless.where((e) => pressPids.contains(e['pid'])).length;
  return Verdict(
    shared == headless.length,
    '$shared of ${headless.length} headless engines in the receiver\'s process',
  );
}

/// SPK-002: the stress test of REM-013.
Verdict stress(Json report) {
  final runs = _rows(report, 'events').where((e) => e['kind'] == 'stress');
  if (runs.isEmpty) return const Verdict(null, 'not started');
  final d = _data(runs.last);
  final ok =
      d['done'] == 200 &&
      d['errors'] == 0 &&
      d['app_db'] == 'ok' &&
      d['native_db'] == 'ok' &&
      (d['headless']! as int) > 0;
  return Verdict(
    ok,
    '${d['done']} of 200 presses applied, ${d['edits']} edits with ${d['errors']} errors, '
    '${d['headless']} headless drains, files ${d['app_db']} and ${d['native_db']}',
  );
}

/// SPK-003: ten connects and ten disconnects with the app not running.
Verdict bluetooth(Json report) {
  int closed(String kind) =>
      _rows(report, 'events').where((e) => e['kind'] == kind && (_data(e)['process_age_ms']! as int) < 5000).length;
  int all(String kind) => _rows(report, 'events').where((e) => e['kind'] == kind).length;
  final on = closed('bt_connect'), off = closed('bt_disconnect');
  if (all('bt_connect') + all('bt_disconnect') == 0) return const Verdict(null, 'nothing seen yet');
  return Verdict(
    on >= 10 && off >= 10 ? true : null,
    '$on connects and $off disconnects woke the closed app '
    '(${all('bt_connect')} and ${all('bt_disconnect')} seen in all)',
  );
}

/// SPK-007: a file on three days in a row, written after a restart with the app never opened.
Verdict backup(Json report) {
  final runs = _rows(report, 'events').where((e) => e['kind'] == 'backup').toList();
  if (runs.isEmpty) return const Verdict(null, 'nothing written yet');
  final failed = runs.where((e) => _data(e)['ok'] != true).length;
  final days = {
    for (final e in runs)
      if (_data(e)['ok'] == true && _data(e)['opened_since_boot'] == false)
        DateTime.fromMillisecondsSinceEpoch(e['at']! as int).toIso8601String().substring(0, 10),
  };
  final text = '${runs.length - failed} files, $failed failures, ${days.length} days without opening the app';
  if (failed > 0) return Verdict(false, text);
  return Verdict(_consecutive(days) >= 3 ? true : null, text);
}

int _consecutive(Set<String> days) {
  var best = 0;
  for (final day in days) {
    var length = 1;
    var next = DateTime.parse('${day}T12:00:00Z').add(const Duration(days: 1));
    while (days.contains(next.toIso8601String().substring(0, 10))) {
      length++;
      next = next.add(const Duration(days: 1));
    }
    if (length > best) best = length;
  }
  return best;
}

/// SPK-008: a tick redrawn within a second, a page turned at the start of the day, no Flutter engine for either.
Verdict widget(Json report) {
  final events = _rows(report, 'events');
  final ticks = events.where((e) => e['kind'] == 'widget_tick').toList();
  final turns = events.where((e) => e['kind'] == 'widget_turn').toList();
  if (ticks.isEmpty && turns.isEmpty) return const Verdict(null, 'nothing yet');
  final closedTicks = ticks.where((e) => !_engineIn(events, e)).toList();
  final closedTurns = turns.where((e) => !_engineIn(events, e)).toList();
  final slowest = ticks.isEmpty ? 0 : ticks.map((e) => _data(e)['redraw_ms']! as int).reduce((a, b) => a > b ? a : b);
  final text = [
    '${ticks.length} ticks, ${closedTicks.length} with no Flutter engine',
    if (ticks.isNotEmpty) 'slowest redraw $slowest ms',
    '${turns.length} page turns, ${closedTurns.length} with no Flutter engine',
    if (turns.isNotEmpty)
      'latest ${seconds(turns.map((e) => _data(e)['late_ms']! as int).reduce((a, b) => a > b ? a : b))} late',
  ].join(', ');
  if (closedTicks.isEmpty || closedTurns.isEmpty) return Verdict(null, text);
  return Verdict(slowest <= 1000, text);
}

/// Whether an engine had been started in the process that wrote [event], before it did.
bool _engineIn(List<Json> events, Json event) => events.any(
  (e) =>
      e['kind'] == 'engine_attached' &&
      e['pid'] == event['pid'] &&
      e['boot'] == event['boot'] &&
      (e['at']! as int) <= (event['at']! as int),
);
