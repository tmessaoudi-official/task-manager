/// Reads the lab's own report and compares it with the acceptance figures of docs/spec/13-milestones.md.
/// Used on the phone, by the emulator tests and by tool/read_report.dart, so that all three judge alike.
///
/// A test passes only when the report also shows that its condition held: a fire on time proves nothing about Doze when
/// the phone never slept. Where it did not hold the answer stays open and says what to repeat.
library;

import 'dart:math';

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

const _notStarted = Verdict(null, 'not started');

List<Json> _rows(Json report, String key) => (report[key]! as List).cast<Json>();
Json _data(Json row) => row['data']! as Json;
int _int(Json row, String key) => row[key]! as int;

Iterable<Json> _events(Json report, String kind) => _rows(report, 'events').where((e) => e['kind'] == kind);

/// The latest start of a test. A test can be repeated; only what follows its latest start counts.
Json? _start(Json report, String kind, [String? test]) =>
    _events(report, kind).where((e) => test == null || _data(e)['test'] == test).lastOrNull;

/// When the report was made.
int _now(Json report) => (report['condition'] as Json?)?['now'] as int? ?? 0;

bool hasStarted(Json report, String kind) => _start(report, kind) != null;

/// The value below which [share] of the list lies (nearest rank).
int percentile(List<int> values, double share) {
  final sorted = [...values]..sort();
  return sorted[((sorted.length * share).ceil() - 1).clamp(0, sorted.length - 1)];
}

String seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';

/// Chains for which the spec asks what happens, not that it goes well.
const recorded = {'restart_locked', 'restart_restricted', 'restricted', 'bucket', 'force_stop', 'withdrawn'};

/// Tests during which the phone may not have been up yet when a fire was due.
const _restarts = {'restart', 'restart_locked'};
const _asleep = {'night', 'doze'};

/// SPK-001: every fire arrived, at most 5,000 ms late, under the condition the test is named after.
Verdict chain(Json report, String test) {
  final start = _start(report, 'chain_started', test);
  if (start == null) return _notStarted;
  final since = _int(start, 'at');
  final plan = (_data(start)['plan']! as List).cast<int>();
  final fires = _rows(report, 'fires').where((f) => f['test'] == test && _int(f, 'planned_at') >= since).toList();
  final exact = fires.where((f) => f['kind'] == 'exact').toList();
  final probes = fires.where((f) => f['kind'] == 'probe').toList();
  final announced = _rows(report, 'deliveries')
      .where((d) => d['run_id'] == test && d['exact'] == 0 && _int(d, 'planned_at') >= since)
      .where((d) => !exact.any((f) => f['planned_at'] == d['planned_at']))
      .toList();

  final rearms = _events(report, 'rearm').where((e) => _int(e, 'at') >= since).toList();
  // Android 15 and later send the message about a restart also after a force stop: only a new boot is a restart.
  final afterRestart = rearms.where((e) => e['boot'] != start['boot']).toList();
  final ready = afterRestart.where((e) => _data(e)['why'] == 'BOOT_COMPLETED').firstOrNull;
  // The phone was not running before this moment, so what fell due earlier could not ring.
  final readyAt = ready == null || !_restarts.contains(test) ? 0 : _int(ready, 'at');
  final fired = {for (final f in exact) f['planned_at']};
  Json? announcement(int at) => announced
      .where((d) => at >= _int(d, 'planned_at') && (at == d['planned_at'] || at <= plan[_int(d, 'step')]))
      .firstOrNull;
  final others = plan.where((at) => !fired.contains(at) && announcement(at) != null).toList();
  final off = test == 'three_days' ? _off(report, since) : (int _) => false;
  final starting = others.where((at) => at <= readyAt || off(at)).length;
  final missed = others.length - starting;

  /// Who announced the missed steps: the lab logs why it looked at its reminders right after it posted.
  String by() {
    final late = <String, List<int>>{};
    for (final at in others) {
      final d = announcement(at)!;
      final cause = rearms.where((e) => _int(e, 'at') >= _int(d, 'fired_at')).firstOrNull;
      if (cause == null) continue;
      // Opening the app also releases a message about a restart that the phone had held back.
      final opened = rearms.any(
        (e) => _data(e)['why'] == 'app_open' && (_int(e, 'at') - _int(cause, 'at')).abs() < 3000,
      );
      late.putIfAbsent(opened ? 'app_open' : '${_data(cause)['why']}', () => []).add(_int(d, 'fired_at') - at);
    }
    return [
      for (final MapEntry(key: why, value: list) in late.entries)
        switch (why) {
          'backstop' => '${list.length} by the extra alarm, up to ${seconds(list.reduce(max))} late',
          'app_open' => '${list.length} only when the app was opened',
          _ => '${list.length} after $why',
        },
    ].join(', ');
  }

  // Alarms that a phone in this state should hold back. They show that the state was more than a word, and decide nothing.
  final controls = [
    for (final (i, at) in plan.indexed)
      for (final before in (_data(start)['controls'] as List? ?? const []).cast<int>())
        if (at - before * 1000 > (i == 0 ? since : plan[i - 1]) && at - before * 1000 < _now(report) - 10000)
          at - before * 1000,
  ];
  final onTime = {
    for (final f in fires)
      if (f['kind'] == 'control' && lateness(f) <= 10000) f['planned_at'],
  };

  if (exact.isEmpty && others.isEmpty) {
    final stopped = _start(report, 'chain_stopped', test);
    if (stopped != null && _int(stopped, 'at') > since) return const Verdict(null, 'stopped');
    return Verdict(null, 'waiting, 0 of ${plan.length}');
  }
  final late = exact.map(lateness).toList();
  final worst = late.isEmpty ? 0 : late.reduce(max);
  final asleep = probes.where((p) => _data(p)['doze'] == true && _data(p)['charging'] == false).length;
  final inexact = exact.where((f) => _data(f)['armed_exact'] == false).length;
  final buckets = {for (final f in exact) _data(f)['bucket']}..remove(null);
  final accounted = exact.length + others.length;
  final text = [
    '${exact.length} of ${plan.length} fired',
    if (late.isNotEmpty) 'latest ${seconds(worst)} late',
    if (test == 'withdrawn' && inexact > 0) '$inexact by an inexact alarm',
    if (starting > 0) '$starting due while the phone was ${test == 'three_days' ? 'off, it seems' : 'starting'}',
    if (missed > 0) '$missed announced as missed${recorded.contains(test) && by() != '' ? ' (${by()})' : ''}',
    if (probes.isNotEmpty) '$asleep of ${probes.length} checks in between found deep Doze',
    if (controls.isNotEmpty)
      '${controls.where((at) => !onTime.contains(at)).length} of ${controls.length} control alarms held back',
    if (test == 'restricted' || test == 'bucket')
      'battery ${exact.every((f) => _data(f)['background_restricted'] == true) ? 'restricted' : 'NOT restricted'}, '
          'standby bucket ${buckets.join(' and ')}',
    if (test == 'restart_restricted' && afterRestart.isNotEmpty)
      _toldBy(ready, afterRestart)
          ? 'the phone told the app of the restart after ${seconds(_int(ready!, 'elapsed'))}'
          : 'the app heard of the restart only when you opened the app',
  ].join(', ');

  Verdict repeat(String why) => Verdict(null, '$text. $why: please repeat');
  if (recorded.contains(test)) {
    if (accounted < plan.length && _now(report) < plan.last + 60000) return Verdict(null, 'running: $text');
    final done = switch (test) {
      // Android gives swiping the app away the same reason, with this text.
      'force_stop' => _events(report, 'exit').any(
        (e) =>
            _int(_data(e), 'ended_at') >= since &&
            _data(e)['reason'] == 10 &&
            !'${_data(e)['text']}'.contains('remove task'),
      ),
      'withdrawn' => [...exact, ...rearms].any((e) => _data(e)['exact_allowed'] == false),
      'restart_locked' => ready != null && readyAt > plan.first,
      'restart_restricted' => afterRestart.isNotEmpty && _data(afterRestart.first)['background_restricted'] == true,
      // The phone may move the app to another bucket meanwhile, and lifts the limits while it charges.
      'bucket' => exact.where((f) => _data(f)['bucket'] == 45 && _data(f)['charging'] == false).length >= 3,
      _ => exact.every((f) => _data(f)['background_restricted'] == true),
    };
    return done
        ? Verdict(null, 'recorded: $text')
        : repeat(switch (test) {
            'force_stop' => 'The report shows no force stop',
            'withdrawn' => '"Alarms & reminders" was never off',
            'restart_locked' => 'The phone was not locked long enough after a restart',
            'restart_restricted' => 'The report shows no restart with battery use restricted',
            'bucket' => 'Fewer than three fires found the lab in the restricted bucket with the phone unplugged',
            _ => 'Battery use was not restricted',
          });
  }
  if (exact.any((f) => _data(f)['armed_exact'] == false)) return repeat('"Alarms & reminders" was off');
  final wrong = switch (test) {
    'screen_off' => (exact.where((f) => _data(f)['screen_on'] != false).length, 'The screen was on'),
    'swiped' || 'three_days' => (exact.where((f) => _data(f)['ui_open'] != false).length, 'The app was open'),
    'restart' => (exact.where((f) => f['boot'] == start['boot']).length, 'The phone was not restarted'),
    _ => (0, ''),
  };
  // One is allowed: the user needs a moment after the start.
  if (wrong.$1 > 1) return repeat(wrong.$2);
  if (test == 'restart') {
    final last = exact.map((f) => _int(f, 'fired_at')).fold(0, max);
    if (afterRestart.any((e) => _data(e)['why'] == 'app_open' && _int(e, 'at') <= last)) {
      return ready == null
          ? Verdict(false, '$text. The phone never told the app that it had restarted')
          : repeat('The app was opened');
    }
  }
  if (missed > 0 || worst > 5000) return Verdict(false, text);
  // Nothing the lab saw tells a phone that was off from one that kept the lab silent and then restarted.
  if (test == 'three_days' && starting > 0) return Verdict(null, '$text. The report tells more');
  if (exact.length + starting < plan.length) return Verdict(null, text);
  if (test == 'restart' && ready == null) return repeat('The report does not show when the app heard of the restart');
  if (test == 'restart' && (starting > 0 || _int(ready!, 'elapsed') > 180000)) {
    return repeat(
      'The app heard of the restart only ${seconds(_int(ready!, 'elapsed'))} after it. If you unlocked the phone at '
      'once, the phone itself was late and the report tells; otherwise',
    );
  }
  if (test == 'swiped' && !_swipedAway(report, since, plan.last)) {
    return Verdict(null, '$text. The report shows no swipe from the recent apps. If you did swipe, go on');
  }
  if (_asleep.contains(test) && asleep == 0) {
    return repeat('No check found the phone in deep sleep; it must lie still and unplugged');
  }
  return Verdict(true, text);
}

/// Whether the phone itself told the app of the restart. A message held back until the user opens the app arrives with it.
bool _toldBy(Json? ready, List<Json> afterRestart) {
  final opened = afterRestart.where((e) => _data(e)['why'] == 'app_open').firstOrNull;
  return ready != null && (opened == null || _int(ready, 'at') < _int(opened, 'at') - 3000);
}

/// Swiping the app away closes its screen for good or ends its process; pressing Home does neither.
bool _swipedAway(Json report, int since, int until) {
  bool meanwhile(int at) => at >= since && at <= until;
  return _events(report, 'ui_closed').any((e) => meanwhile(_int(e, 'at')) && _data(e)['finishing'] == true) ||
      _events(
        report,
        'exit',
      ).map(_data).any((d) => meanwhile(_int(d, 'ended_at')) && d['reason'] == 10 && d['text'] == 'remove task');
}

/// Whether a time lies between the last sign of life before a restart and the moment the app heard of that restart.
bool Function(int) _off(Json report, int since) {
  final events = _rows(report, 'events');
  final signs = [...events.map((e) => _int(e, 'at')), ..._rows(report, 'fires').map((f) => _int(f, 'fired_at'))];
  final gaps = [
    for (final e in events)
      if (e['kind'] == 'rearm' && _data(e)['why'] == 'BOOT_COMPLETED' && _int(e, 'at') >= since)
        (signs.where((at) => at < _int(e, 'at') - _int(e, 'elapsed')).fold(since, max), _int(e, 'at')),
  ];
  return (at) => gaps.any((gap) => at > gap.$1 && at <= gap.$2);
}

/// Late by the wall clock, or by the clock since boot when that one says more: a corrected wall clock hides nothing.
int lateness(Json fire) {
  final wall = _int(fire, 'fired_at') - _int(fire, 'planned_at');
  if (fire['boot'] != fire['planned_boot']) return wall;
  return max(wall, _int(fire, 'fired_elapsed') - _int(fire, 'planned_elapsed'));
}

/// The presses of the latest start of a series, and how many were wanted.
(List<Json>, int)? _presses(Json report, String test) {
  final start = _start(report, 'presses_started', test);
  if (start == null) return null;
  final boot = _int(start, 'boot');
  bool after(Json p) =>
      _int(p, 'boot') > boot || (p['boot'] == boot && _int(p, 'received_elapsed') >= _int(start, 'elapsed'));
  return (_rows(report, 'presses').where((p) => p['test'] == test && after(p)).toList(), _data(start)['count']! as int);
}

/// SPK-002, first half: receiver under 500 ms for 95 % of the presses.
Verdict receiver(Json report, String test) {
  final series = _presses(report, test);
  if (series == null) return _notStarted;
  final (presses, wanted) = series;
  if (presses.isEmpty) return Verdict(null, 'waiting, 0 of $wanted');
  final p95 = percentile([for (final p in presses) _int(p, 'receiver_us') ~/ 1000], 0.95);
  final text = '${presses.length} of $wanted presses, 95 % handled within $p95 ms';
  return Verdict(presses.length < wanted ? null : p95 < 500, text);
}

/// SPK-002, second half: drained within 10 s of the press in 95 % of cases with the app not running.
/// A press counts only when its process was younger than 5 seconds: otherwise the app was running after all.
Verdict coldDrain(Json report, String test) {
  final series = _presses(report, test);
  if (series == null) return _notStarted;
  final (presses, wanted) = series;
  if (presses.isEmpty) return Verdict(null, 'waiting, 0 of $wanted');
  final cold = presses.where((p) => _int(p, 'process_age_ms') < 5000).toList();
  final drained = [
    for (final p in cold)
      if (p['acked_elapsed'] != null) _int(p, 'acked_elapsed') - _int(p, 'received_elapsed'),
  ];
  final inTime = drained.where((ms) => ms <= 10000).length;
  final text = [
    '${presses.length} of $wanted presses, ${cold.length} with the app closed',
    '$inTime applied within 10 s',
    if (drained.isNotEmpty) '95 % within ${seconds(percentile(drained, 0.95))}',
    if (drained.length < cold.length) '${cold.length - drained.length} still waiting',
  ].join(', ');
  if (presses.length < wanted) return Verdict(null, text);
  if (cold.length < wanted * 0.9) return Verdict(null, '$text. The app was not closed: please repeat');
  return Verdict(inTime / cold.length >= 0.95, text);
}

/// SPK-002: a real tap on Done by a person, with the app closed.
Verdict realDone(Json report) {
  final presses = _rows(report, 'presses').where((p) => p['test'] == 'by_hand').toList();
  if (presses.isEmpty) return const Verdict(null, 'nothing pressed yet');
  final last = presses.last;
  final applied = last['acked_elapsed'] != null;
  final open = _int(last, 'process_age_ms') >= 5000;
  return Verdict(
    applied && !open ? true : null,
    'handled in ${_int(last, 'receiver_us') ~/ 1000} ms, ${applied ? 'applied after '
              '${seconds(_int(last, 'acked_elapsed') - _int(last, 'received_elapsed'))}' : 'not applied yet'}'
    '${open ? '. The app was open: please repeat' : ''}',
  );
}

/// SPK-002: every engine and every press, with or without the app on screen, lived in the process of one name.
Verdict oneProcess(Json report) {
  final engines = _events(report, 'engine_attached').toList();
  final headless = engines.where((e) => _data(e)['headless'] == true).toList();
  final presses = _rows(report, 'presses');
  if (headless.isEmpty || presses.isEmpty) return const Verdict(null, 'no headless engine yet');
  final names = {...engines.map((e) => _data(e)['process']), ...presses.map((p) => p['process'])};
  final shared = headless.where((e) => presses.any((p) => p['pid'] == e['pid'] && p['boot'] == e['boot'])).length;
  return Verdict(
    names.length == 1,
    'process ${names.join(' and ')}; $shared of ${headless.length} headless engines in the very process that took a press',
  );
}

/// SPK-002: the stress test of REM-013. Errors are those of either engine.
Verdict stress(Json report) {
  final run = _start(report, 'stress');
  if (run == null) return _notStarted;
  final d = _data(run);
  final ok =
      d['done'] == 200 &&
      _int(d, 'edits') >= 200 &&
      d['errors'] == 0 &&
      d['headless_errors'] == 0 &&
      d['app_db'] == 'ok' &&
      d['native_db'] == 'ok' &&
      _int(d, 'headless_presses') > 0;
  return Verdict(
    ok,
    '${d['done']} of 200 presses applied, ${d['headless_presses']} of them by a second engine, '
    '${d['edits']} edits meanwhile, ${d['errors']} and ${d['headless_errors']} errors, '
    'files ${d['app_db']} and ${d['native_db']}',
  );
}

/// SPK-003: ten connects and ten disconnects with the app not running, none lost by the user's own count.
Verdict bluetooth(Json report) {
  final start = _start(report, 'bluetooth_started');
  if (start == null) return _notStarted;
  if (_data(start)['bluetooth_allowed'] == false) return const Verdict(null, '"Nearby devices" was not allowed');
  final events = _rows(report, 'events').where((e) => _int(e, 'at') >= _int(start, 'at')).toList();
  // The device the user switched is the one seen most; a watch may come and go meanwhile.
  final seen = <Object?, Map<String, List<Json>>>{};
  for (final e in events.where((e) => e['kind'] == 'bt_connect' || e['kind'] == 'bt_disconnect')) {
    final list = seen.putIfAbsent(_data(e)['device'], () => {}).putIfAbsent(e['kind']! as String, () => []);
    // Classic and low-energy links of one device report the same switch twice.
    if (list.isEmpty || _int(e, 'at') - _int(list.last, 'at') > 5000) list.add(e);
  }
  if (seen.isEmpty) return const Verdict(null, 'nothing seen yet');
  int number(Map<String, List<Json>> d) => d.values.fold(0, (a, b) => a + b.length);
  final device = seen.values.reduce((a, b) => number(b) > number(a) ? b : a);
  final on = device['bt_connect'] ?? const <Json>[], off = device['bt_disconnect'] ?? const <Json>[];
  // Only an event that started the process answers the question; a process that was still there would get it anyway.
  bool started(Json e) => _data(e)['ui_open'] == false && _int(_data(e), 'process_age_ms') < 5000;
  final onStarted = on.where(started).length, offStarted = off.where(started).length;
  final counted = events.where((e) => e['kind'] == 'bluetooth_counted').lastOrNull;
  final times = counted == null ? null : _data(counted)['times'] as int?;
  final text =
      '${on.length} connects and ${off.length} disconnects seen, $onStarted and $offStarted of them started the app'
      '${times == null ? '' : '; you counted $times'}';
  if (times == null) return Verdict(null, text);
  if (times < 10) return Verdict(null, '$text. Ten are needed: please repeat');
  final lost = times - min(on.length, off.length);
  if (lost > 2) return Verdict(false, text);
  if (lost > 0) return Verdict(null, '$text. A slip in counting, or $lost lost: please repeat');
  if (onStarted < 10 || offStarted < 10) return Verdict(null, '$text. The app was still running: please repeat');
  if (_data(counted!)['prompt'] != true) {
    final late = _data(counted)['prompt'] == false ? 'Some seemed late' : 'You were not sure about the delay';
    return Verdict(null, '$text. $late: the report tells');
  }
  return Verdict(true, text);
}

/// SPK-007: the daily job wrote a file three times in a row, after a restart, with the app never opened. The six-hour job
/// only shows what a more frequent one would add. A file written soon after an alarm of the lab stays open: the alarm may
/// have woken the phone for it.
Verdict backup(Json report) {
  final start = _start(report, 'backup_started');
  if (start == null) return _notStarted;
  // The emulator freezes the app of the folder on purpose, with a control run that has to fail: no answer about the phone.
  bool counts(Json e) => _int(e, 'at') >= _int(start, 'at') && _data(e)['period'] != 'frozen';
  final runs = _events(report, 'backup').where(counts).toList();
  final refused = _events(report, 'backup_refused').where(counts).length;
  if (runs.isEmpty) return const Verdict(null, 'started, nothing written yet');
  final failures = runs.where((e) => _data(e)['ok'] != true).toList();
  List<int> files(String period) => [
    for (final e in runs)
      if (_data(e)['ok'] == true && _data(e)['opened_since_boot'] == false && _data(e)['period'] == period)
        _int(e, 'at'),
  ];
  final daily = files('24h');
  final alarms = _rows(report, 'fires').map((f) => _int(f, 'fired_at')).toList();
  bool helped(int at) => alarms.any((fired) => fired <= at && at - fired <= 3600000);
  final helpedCount = daily.where(helped).length;
  final text = [
    '${daily.length} files of the daily job without opening the app',
    if (helpedCount > 0) '$helpedCount of them within an hour of an alarm',
    '${files('6h').length} of the six-hour job',
    if (refused > 0) '$refused calls that the app of the folder did not answer',
    if (failures.isNotEmpty) '${failures.length} failures (${_data(failures.last)['error']})',
  ].join(', ');
  // The job comes at least 24 hours after its last run, and later when the phone sleeps.
  var row = <int>[];
  for (final at in daily) {
    row = row.isNotEmpty && at - row.last <= 36 * 3600000 ? [...row, at] : [at];
    if (row.length >= 3 && !row.any(helped)) return Verdict(true, text);
  }
  // One failed run is repaired by the next, six hours later; a whole day of failures is an answer.
  final byDay = <String, List<bool>>{};
  for (final e in runs) {
    final day = DateTime.fromMillisecondsSinceEpoch(_int(e, 'at')).toIso8601String().substring(0, 10);
    byDay.putIfAbsent(day, () => []).add(_data(e)['ok'] == true);
  }
  return Verdict(byDay.values.any((d) => d.length > 1 && !d.contains(true)) ? false : null, text);
}

/// The latest start of the widget's short test, or of its days alone, and all that happened until the next start.
(Json, List<Json>)? _widgetTest(Json report, {bool days = false}) {
  bool alone(Json e) => '${_data(e)['first']}'.startsWith('w-day');
  final starts = _events(report, 'widget_started').toList();
  final start = starts.where((e) => alone(e) == days).lastOrNull;
  if (start == null) return null;
  final next = starts.skip(starts.indexOf(start) + 1).firstOrNull;
  return (
    start,
    _rows(
      report,
      'events',
    ).where((e) => _int(e, 'at') >= _int(start, 'at') && (next == null || _int(e, 'at') < _int(next, 'at'))).toList(),
  );
}

/// SPK-008 at the hour that matters: the page turns at the real start of the day, on a phone that sleeps and was restarted
/// the evening before (AND-009).
Verdict widgetDays(Json report) {
  final test = _widgetTest(report, days: true);
  if (test == null) return _notStarted;
  final (start, events) = test;
  if (_data(start)['widgets'] == 0) return const Verdict(null, 'the widget was not on the home screen');
  final first = _int(_data(start), 'turn_at');
  final due = _now(report) < first + 300000 ? 0 : (_now(report) - 300000 - first) ~/ 86400000 + 1;
  final turns = events.where((e) => e['kind'] == 'widget_turn').toList();
  if (turns.isEmpty) {
    return due == 0 ? const Verdict(null, 'waiting') : const Verdict(false, 'the alarm for the next day never came');
  }
  final delays = [
    for (final turn in turns)
      if (events
              .where((e) => e['kind'] == 'widget_drawn' && _int(e, 'at') >= _int(turn, 'at'))
              .where((e) => _data(e)['first'] == _data(turn)['first'])
              .firstOrNull
          case final Json drawn)
        _int(drawn, 'at') - _int(turn, 'at') + (_data(turn)['late_ms'] as int? ?? 0),
  ];
  final asleep = turns.where((e) => _data(e)['doze'] == true).length;
  final text = [
    '${turns.length} of ${max(due, turns.length)} turns',
    '$asleep of ${turns.length} in deep sleep',
    if (delays.isNotEmpty) 'slowest shown ${seconds(delays.reduce(max))} after the start of the day',
    if (delays.length < turns.length) '${turns.length - delays.length} never shown',
  ].join(', ');
  if (delays.length < turns.length) {
    final gone = (report['condition'] as Json?)?['widget_count'] == 0;
    return gone
        ? Verdict(null, '$text. The widget is no longer on the home screen: please repeat')
        : Verdict(false, text);
  }
  final proven =
      turns.length >= due &&
      asleep > 0 &&
      turns.every((e) => e['boot'] != start['boot'] && !_engineIn(_rows(report, 'events'), e)) &&
      delays.reduce(max) <= 60000;
  return Verdict(proven ? true : null, text);
}

/// The rows ticked on the widget since its latest start, and whether the app has completed all their tasks since.
(Set<String>, bool) widgetTicks(Json report) {
  final test = _widgetTest(report);
  if (test == null) return (const {}, false);
  final rows = {
    for (final e in test.$2)
      if (e['kind'] == 'widget_tick') _data(e)['row']! as String,
  };
  final applied = test.$2.where((e) => e['kind'] == 'widget_applied').lastOrNull;
  return (rows, applied != null && _data(applied)['done'] == rows.length);
}

/// SPK-008: a tick redrawn within a second, the page turned within a minute of the start of the day, no Flutter engine
/// for either, the ticked tasks done in the app afterwards, and the user saw both. Times end when the new rows were
/// composed, the last step inside the app; they include the start of the process.
Verdict widget(Json report) {
  final test = _widgetTest(report);
  if (test == null) return _notStarted;
  final (start, events) = test;
  if (_data(start)['widgets'] == 0) return const Verdict(null, 'the widget was not on the home screen: add it, repeat');
  // A row ticked in the last seconds of its day is replaced by the new day before it can be drawn as ticked.
  final ticks = events
      .where((e) => e['kind'] == 'widget_tick' && !_engineIn(_rows(report, 'events'), e))
      .where((e) => _int(_data(start), 'turn_at') - _int(e, 'at') > 5000)
      .toList();
  final turn = events.where((e) => e['kind'] == 'widget_turn').firstOrNull;
  Json? drawn(Json after, bool Function(Json) shows) => events
      .where((e) => e['kind'] == 'widget_drawn' && _int(e, 'at') >= _int(after, 'at') && shows(_data(e)))
      .firstOrNull;
  final delays = [
    for (final t in ticks)
      if (drawn(t, (d) => (d['done']! as List).contains(_data(t)['row'])) case final Json d)
        _int(d, 'elapsed') - _int(t, 'elapsed') + _started(_data(t)),
  ];
  final newDay = turn == null ? null : drawn(turn, (d) => '${d['first']}'.startsWith('w-next'));
  final turnLate = newDay == null ? null : _int(newDay, 'at') - _int(_data(start), 'turn_at');
  final (rows, applied) = widgetTicks(report);
  final answers = events.where((e) => e['kind'] == 'widget_seen').lastOrNull;
  final text = [
    '${rows.length} ticks, ${ticks.length} with no Flutter engine',
    if (delays.isNotEmpty) 'slowest redraw ${delays.reduce(max)} ms',
    if (delays.length < ticks.length) '${ticks.length - delays.length} never redrawn',
    if (turnLate != null) 'next day shown ${seconds(turnLate)} after its start',
    if (rows.isNotEmpty) applied ? 'their tasks are done in the app' : 'their tasks are not done in the app yet',
  ].join(', ');
  if (ticks.isEmpty) return Verdict(null, '$text. Swipe the app away from the recent apps, then tick a row');
  if (turn == null) {
    return _now(report) > _int(_data(start), 'turn_at') + 300000
        ? Verdict(false, '$text, the alarm for the next day never came')
        : Verdict(null, text);
  }
  if (delays.length < ticks.length || newDay == null) return Verdict(false, text);
  if (_engineIn(_rows(report, 'events'), turn)) return Verdict(null, '$text. The app was open: please repeat');
  if (delays.reduce(max) > 1000 || turnLate! > 60000) return Verdict(false, text);
  if (!applied) return Verdict(null, text);
  if (answers == null) return Verdict(null, '$text. Please answer the two questions');
  final saw = _data(answers);
  String said(Object? answer, String yes, String no) => switch (answer) {
    true => yes,
    false => no,
    _ => 'not sure',
  };
  return Verdict(
    saw['tick'] == false || saw['turn'] == false ? false : (saw['tick'] == true && saw['turn'] == true ? true : null),
    '$text; the line you saw: ${said(saw['tick'], 'at once', 'late or never')}; '
    'the next day: ${said(saw['turn'], 'by itself', 'not by itself')}',
  );
}

/// The part of a delay that lies before the first line of our code: the start of the process, when the tap caused it.
int _started(Json tick) {
  final age = _int(tick, 'process_age_ms');
  return age < 5000 ? age : 0;
}

/// SPK-004: the file behind the save dialog holds exactly the bytes it was given.
Verdict saved(Json report) {
  final last = _start(report, 'report_saved');
  if (last == null) return const Verdict(null, 'not saved yet');
  final size = '${_data(last)['bytes']} bytes';
  if (_data(last)['error'] != null) {
    return Verdict(null, '$size saved, but the lab cannot read that place. Save once more, in Downloads');
  }
  return Verdict(_data(last)['same'] == true, '$size, read back and compared');
}

/// SPK-004: every package answers in this build.
Verdict packages(Json report) {
  final last = _start(report, 'package_checks');
  if (last == null) return const Verdict(null, 'not run');
  final results = _data(last);
  final failed = results.entries.where((e) => '${e.value}'.startsWith('FAILED')).map((e) => '${e.key}: ${e.value}');
  return Verdict(failed.isEmpty, failed.isEmpty ? '${results.length} packages answer' : failed.join('; '));
}

/// Whether an engine had been started in the process that wrote [event], before it did.
bool _engineIn(List<Json> events, Json event) => events.any(
  (e) =>
      e['kind'] == 'engine_attached' &&
      e['pid'] == event['pid'] &&
      e['boot'] == event['boot'] &&
      _int(e, 'at') <= _int(event, 'at'),
);

/// Everything there is to say about a report, by name.
Map<String, Verdict> allVerdicts(Json report) {
  Set<String> tests(String kind) => {for (final e in _events(report, kind)) _data(e)['test']! as String};
  final series = tests('presses_started');
  return {
    'packages': packages(report),
    for (final c in tests('chain_started')) 'chain:$c': chain(report, c),
    for (final s in series) 'receiver:$s': receiver(report, s),
    for (final s in series.where((s) => s.startsWith('cold'))) 'cold:$s': coldDrain(report, s),
    'real_done': realDone(report),
    'one_process': oneProcess(report),
    'stress': stress(report),
    'bluetooth': bluetooth(report),
    'backup': backup(report),
    'widget': widget(report),
    'widget_days': widgetDays(report),
    'saved': saved(report),
    'native_store': Verdict(report['integrity'] == 'ok', 'integrity ${report['integrity']}'),
  };
}
