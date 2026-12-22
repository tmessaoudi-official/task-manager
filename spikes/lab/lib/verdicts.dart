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
const recorded = {'restart_locked', 'restricted', 'force_stop', 'withdrawn'};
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

  // The phone was not running before this moment, so what fell due earlier could not ring.
  final ready = _restarts.contains(test)
      ? _events(report, 'rearm').where((e) => _int(e, 'at') >= since && _data(e)['why'] == 'BOOT_COMPLETED').firstOrNull
      : null;
  final readyAt = ready == null ? 0 : _int(ready, 'at');
  final fired = {for (final f in exact) f['planned_at']};
  bool wasAnnounced(int at) =>
      announced.any((d) => at >= _int(d, 'planned_at') && (at == d['planned_at'] || at <= plan[_int(d, 'step')]));
  final others = plan.where((at) => !fired.contains(at) && wasAnnounced(at));
  final off = test == 'three_days' ? _off(report, since) : (int _) => false;
  final starting = others.where((at) => at <= readyAt || off(at)).length;
  final missed = others.length - starting;

  if (exact.isEmpty && others.isEmpty) {
    final stopped = _start(report, 'chain_stopped', test);
    if (stopped != null && _int(stopped, 'at') > since) return const Verdict(null, 'stopped');
    return Verdict(null, 'waiting, 0 of ${plan.length}');
  }
  final late = exact.map(lateness).toList();
  final worst = late.isEmpty ? 0 : late.reduce(max);
  final asleep = probes.where((p) => _data(p)['doze'] == true && _data(p)['charging'] == false).length;
  final buckets = {for (final f in exact) _data(f)['bucket']}..remove(null);
  final accounted = exact.length + others.length;
  final text = [
    '${exact.length} of ${plan.length} fired',
    if (late.isNotEmpty) 'latest ${seconds(worst)} late',
    if (starting > 0) '$starting due while the phone was ${test == 'three_days' ? 'off, it seems' : 'starting'}',
    if (missed > 0) '$missed announced as missed',
    if (probes.isNotEmpty) '$asleep of ${probes.length} checks in between found deep Doze',
    if (test == 'restricted')
      'battery ${exact.every((f) => _data(f)['background_restricted'] == true) ? 'restricted' : 'NOT restricted'}, '
          'standby bucket ${buckets.join(' and ')}',
  ].join(', ');

  Verdict repeat(String why) => Verdict(null, '$text. $why: please repeat');
  final rearms = _events(report, 'rearm').where((e) => _int(e, 'at') >= since).toList();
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
      _ => exact.every((f) => _data(f)['background_restricted'] == true),
    };
    return done
        ? Verdict(null, 'recorded: $text')
        : repeat(switch (test) {
            'force_stop' => 'The report shows no force stop',
            'withdrawn' => '"Alarms & reminders" was never off',
            'restart_locked' => 'The phone was not locked long enough after a restart',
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
    if (rearms.any((e) => _data(e)['why'] == 'app_open' && e['boot'] != start['boot'] && _int(e, 'at') <= last)) {
      return ready == null
          ? Verdict(false, '$text. The phone never told the app that it had restarted')
          : repeat('The app was opened');
    }
  }
  if (missed > 0 || worst > 5000) return Verdict(false, text);
  // Nothing the lab saw tells a phone that was off from one that kept the lab silent and then restarted.
  if (test == 'three_days' && starting > 0) return Verdict(null, '$text. The report tells more');
  if (exact.length + starting < plan.length) return Verdict(null, text);
  if (exact.length < plan.length / 2) return repeat('The restart took too long');
  if (_asleep.contains(test) && asleep == 0) {
    return repeat('No check found the phone in deep sleep; it must lie still and unplugged');
  }
  return Verdict(true, text);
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
  bool closed(Json e) => _data(e)['ui_open'] == false && !_engineIn(events, e);
  final onClosed = on.where(closed).length, offClosed = off.where(closed).length;
  final fresh = [...on, ...off].where((e) => _int(_data(e), 'process_age_ms') < 5000).length;
  final counted = events.where((e) => e['kind'] == 'bluetooth_counted').lastOrNull;
  final times = counted == null ? null : _data(counted)['times'] as int?;
  final text =
      '${on.length} connects and ${off.length} disconnects seen, $onClosed and $offClosed with the app closed, '
      '$fresh of them started it${times == null ? '' : '; you counted $times'}';
  if (times == null) return Verdict(null, text);
  if (times < 10) return Verdict(null, '$text. Ten are needed: please repeat');
  final lost = times - min(on.length, off.length);
  if (lost > 2) return Verdict(false, text);
  if (lost > 0) return Verdict(null, '$text. A slip in counting, or $lost lost: please repeat');
  if (onClosed < 10 || offClosed < 10) return Verdict(null, '$text. The app was open: please repeat');
  if (_data(counted!)['prompt'] != true) {
    final late = _data(counted)['prompt'] == false ? 'Some seemed late' : 'You were not sure about the delay';
    return Verdict(null, '$text. $late: the report tells');
  }
  return Verdict(true, text);
}

/// SPK-007: a file on three days in a row, written after a restart with the app never opened.
Verdict backup(Json report) {
  final start = _start(report, 'backup_started');
  if (start == null) return _notStarted;
  final runs = _events(report, 'backup').where((e) => _int(e, 'at') >= _int(start, 'at')).toList();
  if (runs.isEmpty) return const Verdict(null, 'started, nothing written yet');
  final failures = runs.where((e) => _data(e)['ok'] != true).toList();
  final days = {
    for (final e in runs)
      if (_data(e)['ok'] == true && _data(e)['opened_since_boot'] == false)
        DateTime.fromMillisecondsSinceEpoch(_int(e, 'at')).toIso8601String().substring(0, 10),
  };
  final text = [
    '${runs.length - failures.length} files',
    if (failures.isNotEmpty) '${failures.length} failures (${_data(failures.last)['error']})',
    '${days.length} days without opening the app',
  ].join(', ');
  if (_consecutive(days) >= 3) return Verdict(true, text);
  // One failed run is repaired by the next, six hours later; a whole day of failures is an answer.
  final byDay = <String, List<bool>>{};
  for (final e in runs) {
    final day = DateTime.fromMillisecondsSinceEpoch(_int(e, 'at')).toIso8601String().substring(0, 10);
    byDay.putIfAbsent(day, () => []).add(_data(e)['ok'] == true);
  }
  return Verdict(byDay.values.any((d) => d.length > 1 && !d.contains(true)) ? false : null, text);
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
    best = max(best, length);
  }
  return best;
}

/// The rows ticked on the widget since its latest start, and whether the app has completed all their tasks since.
(Set<String>, bool) widgetTicks(Json report) {
  final start = _start(report, 'widget_started');
  if (start == null) return (const {}, false);
  final since = _int(start, 'at');
  final rows = {
    for (final e in _events(report, 'widget_tick'))
      if (_int(e, 'at') >= since) _data(e)['row']! as String,
  };
  final applied = _events(report, 'widget_applied').where((e) => _int(e, 'at') >= since).lastOrNull;
  return (rows, applied != null && _data(applied)['done'] == rows.length);
}

/// SPK-008: a tick redrawn within a second, the page turned within a minute of the start of the day, no Flutter engine
/// for either, the ticked tasks done in the app afterwards, and the user saw both. Times end when the new rows were
/// composed, the last step inside the app; they include the start of the process.
Verdict widget(Json report) {
  final start = _start(report, 'widget_started');
  if (start == null) return _notStarted;
  if (_data(start)['widgets'] == 0) return const Verdict(null, 'the widget was not on the home screen: add it, repeat');
  final events = _rows(report, 'events').where((e) => _int(e, 'at') >= _int(start, 'at')).toList();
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
    'saved': saved(report),
    'native_store': Verdict(report['integrity'] == 'ok', 'integrity ${report['integrity']}'),
  };
}
