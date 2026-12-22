import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone_lab/verdicts.dart';

const _t0 = 1000000;
const _minute = 60000;

Json _report({
  List<Json> fires = const [],
  List<Json> deliveries = const [],
  List<Json> presses = const [],
  List<Json> events = const [],
  int now = _t0 + 60 * _minute,
}) => {
  'fires': fires,
  'deliveries': deliveries,
  'presses': presses,
  'events': events,
  'condition': <String, Object?>{'now': now},
};

Json _event(String kind, Json data, {int at = _t0, int pid = 1, int boot = 1}) => {
  'kind': kind,
  'data': data,
  'at': at,
  'elapsed': at - _t0,
  'pid': pid,
  'boot': boot,
};

/// Fires every minute from one minute after [at].
Json _started(String test, {int steps = 3, int at = _t0}) => _event('chain_started', {
  'test': test,
  'plan': [for (var i = 1; i <= steps; i++) at + i * _minute],
}, at: at);

Json _fire(
  String test,
  int step,
  int late, {
  String kind = 'exact',
  int? elapsedLate,
  int boot = 1,
  bool screen = false,
  bool ui = false,
  bool doze = false,
  bool charging = false,
  bool exact = true,
}) => {
  'test': test,
  'step': step,
  'kind': kind,
  'planned_at': _t0 + (step + 1) * _minute - (kind == 'probe' ? 30000 : 0),
  'fired_at': _t0 + (step + 1) * _minute + late,
  'planned_elapsed': (step + 1) * _minute,
  'fired_elapsed': (step + 1) * _minute + (elapsedLate ?? late),
  'planned_boot': boot,
  'boot': boot,
  'data': <String, Object?>{
    'screen_on': screen,
    'ui_open': ui,
    'doze': doze,
    'charging': charging,
    'armed_exact': exact,
    'bucket': 10,
    'background_restricted': false,
  },
};

/// One announcement for the missed steps [first] to [last].
Json _missed(String test, int first, int last) => {
  'run_id': test,
  'step': last,
  'exact': 0,
  'catch_up': 1,
  'planned_at': _t0 + (first + 1) * _minute,
};

void main() {
  group('a chain', () {
    Verdict judge(String test, List<Json> fires, {List<Json> deliveries = const [], List<Json> events = const []}) =>
        chain(_report(events: [_started(test), ...events], fires: fires, deliveries: deliveries), test);
    List<Json> three(String test, {bool screen = false, bool ui = false, int boot = 1, bool exact = true}) => [
      for (var i = 0; i < 3; i++) _fire(test, i, 20, screen: screen, ui: ui, boot: boot, exact: exact),
    ];

    test('passes only when every fire came in time', () {
      expect(judge('swiped', []).ok, isNull);
      expect(judge('swiped', three('swiped').take(2).toList()).ok, isNull, reason: 'one may still come');
      expect(judge('swiped', three('swiped')).ok, isTrue);
      expect(judge('swiped', [...three('swiped').take(2), _fire('swiped', 2, 5000)]).ok, isTrue);
      expect(judge('swiped', [...three('swiped').take(2), _fire('swiped', 2, 5001)]).ok, isFalse);
      expect(
        judge('swiped', [...three('swiped').take(2), _fire('swiped', 2, 20, elapsedLate: 9000)]).ok,
        isFalse,
        reason: 'the wall clock was set back',
      );
    });

    test('one announcement covers several missed fires', () {
      final v = judge('swiped', [_fire('swiped', 0, 20)], deliveries: [_missed('swiped', 1, 2)]);
      expect(v.ok, isFalse);
      expect(v.text, contains('2 announced as missed'));
    });

    test('fires of an earlier start do not count', () {
      final again = _started('swiped', at: _t0 + 10 * _minute);
      expect(judge('swiped', three('swiped'), events: [again]).ok, isNull);
    });

    test('a test whose condition was absent stays open', () {
      expect(judge('swiped', three('swiped', ui: true)).ok, isNull);
      expect(judge('screen_off', three('screen_off')).ok, isTrue);
      expect(judge('screen_off', three('screen_off', screen: true)).ok, isNull);
      expect(judge('restart', three('restart')).ok, isNull, reason: 'same boot');
      expect(judge('restart', three('restart', boot: 2)).ok, isTrue);
      expect(judge('swiped', three('swiped', exact: false)).ok, isNull, reason: 'the permission was off');
    });

    test('a night counts only with deep sleep on battery', () {
      Json probe({bool doze = true, bool charging = false}) =>
          _fire('night', 1, 0, kind: 'probe', doze: doze, charging: charging);
      expect(judge('night', [...three('night'), probe()]).ok, isTrue);
      expect(judge('night', [...three('night'), probe(doze: false)]).ok, isNull);
      expect(judge('night', [...three('night'), probe(charging: true)]).ok, isNull);
      expect(judge('night', three('night')).ok, isNull);
    });

    test('fires due before the phone was up are no failure, later ones are', () {
      Json up(int minute) => _event('rearm', {'why': 'BOOT_COMPLETED'}, at: _t0 + minute * _minute + 1000);
      final fires = [_fire('restart', 1, 20, boot: 2), _fire('restart', 2, 20, boot: 2)];
      expect(judge('restart', fires, deliveries: [_missed('restart', 0, 0)], events: [up(1)]).ok, isTrue);
      expect(
        judge(
          'restart',
          fires,
          deliveries: [_missed('restart', 0, 0)],
          events: [
            _event('rearm', {'why': 'BOOT_COMPLETED'}),
          ],
        ).ok,
        isFalse,
      );
      expect(
        judge('restart', [fires.last], deliveries: [_missed('restart', 0, 1)], events: [up(2)]).ok,
        isNull,
        reason: 'too few fires left to judge',
      );
    });

    test('three days: a phone that may have been off is no failure and no pass, one that was on is a failure', () {
      // Restarted 90 seconds after the start; the app hears of it half a minute later.
      final up = {
        ..._event('rearm', {'why': 'BOOT_COMPLETED'}, at: _t0 + 2 * _minute + 1000, boot: 2),
        'elapsed': 31000,
      };
      final sign = _event('process_start', {}, at: _t0 + 50000), late = _event('exit', {}, at: _t0 + 70000);
      Verdict v(List<Json> events, int missed) => judge(
        'three_days',
        [
          for (var i = 0; i < 3; i++)
            if (i != missed) _fire('three_days', i, 20),
        ],
        deliveries: [_missed('three_days', missed, missed)],
        events: events,
      );
      expect(v([sign, up], 0).ok, isNull, reason: 'a phone that keeps the lab silent looks the same');
      expect(v([sign, up], 0).text, contains('1 due while the phone was off'));
      expect(v([late, up], 0).ok, isFalse, reason: 'the app was seen after the missed time, so the phone was on');
      expect(v([sign, up], 2).ok, isFalse, reason: 'due after the restart');
      expect(v([sign], 0).ok, isFalse, reason: 'no restart');
    });

    test('a restart that the phone hid from the app is a failure, one the user spoiled is repeated', () {
      Json rearm(String why) => _event('rearm', {'why': why}, at: _t0 + 30000, boot: 2);
      final fires = three('restart', boot: 2);
      expect(judge('restart', fires, events: [rearm('BOOT_COMPLETED')]).ok, isTrue);
      expect(judge('restart', fires, events: [rearm('BOOT_COMPLETED'), rearm('app_open')]).ok, isNull);
      expect(judge('restart', fires, events: [rearm('app_open')]).ok, isFalse);
    });

    test('a record-only test is never judged, and says when its action was not done', () {
      final v = judge('restricted', three('restricted'));
      expect(v.ok, isNull);
      expect(v.text, contains('please repeat'));
      Json exit(String text) => _event('exit', {'ended_at': _t0 + 5000, 'reason': 10, 'text': text}, at: _t0 + 9000000);
      String stop(List<Json> events) =>
          judge('force_stop', [], deliveries: [_missed('force_stop', 0, 2)], events: events).text;
      expect(stop([exit('stop app.nagdone.lab due to from pid 1')]), startsWith('recorded'));
      expect(stop([exit('remove task')]), contains('please repeat'));
      expect(stop([]), contains('please repeat'));
    });
  });

  Json press(int i, {int age = 100, int? drained = 2000, int us = 40000, int at = 0, String process = 'lab'}) => {
    'test': 'p',
    'pid': i,
    'boot': 1,
    'process': process,
    'process_age_ms': age,
    'receiver_us': us,
    'received_elapsed': at,
    'acked_elapsed': drained == null ? null : at + drained,
  };
  Json presses(int count, {int at = _t0}) => _event('presses_started', {'test': 'p', 'count': count}, at: at);

  test('presses: 95 % must be fast, and a press in a running app is no cold press', () {
    Verdict Function(List<Json>, [int]) judge(Verdict Function(Json, String) verdict) =>
        (list, [count = 20]) => verdict(_report(events: [presses(count)], presses: list), 'p');
    final fast = judge(receiver), cold = judge(coldDrain);
    final twenty = [for (var i = 0; i < 20; i++) press(i)];
    expect(fast(twenty).ok, isTrue);
    expect(fast(twenty, 200).ok, isNull);
    expect(fast([...twenty.take(18), press(18, us: 600000), press(19, us: 600000)]).ok, isFalse);
    expect(cold(twenty).ok, isTrue);
    expect(
      cold([for (var i = 0; i < 19; i++) press(i, age: 60000), press(19)]).ok,
      isNull,
      reason: 'one cold press must not stand for forty',
    );
    expect(cold([...twenty.take(18), press(18, drained: null), press(19, drained: 10001)]).ok, isFalse);
    final repeated = _report(
      events: [
        presses(20),
        presses(20, at: _t0 + 5000),
      ],
      presses: twenty,
    );
    expect(coldDrain(repeated, 'p').ok, isNull, reason: 'they belong to the earlier start');
  });

  test('backup needs three days in a row with the app never opened, since the latest start', () {
    int noon(int d) => DateTime(2026, 12, d, 12).millisecondsSinceEpoch;
    Json day(int d, {bool opened = false, bool ok = true}) =>
        _event('backup', {'ok': ok, 'opened_since_boot': opened, 'error': ok ? null : 'not created'}, at: noon(d));
    Verdict judge(List<Json> days, {int from = 1}) => backup(
      _report(
        events: [
          _event('backup_started', {}, at: noon(from)),
          ...days,
        ],
      ),
    );
    expect(judge([day(22), day(23), day(24)]).ok, isTrue);
    expect(judge([day(22), day(23), day(25)]).ok, isNull);
    expect(judge([day(22), day(23), day(24, opened: true)]).ok, isNull);
    expect(judge([day(22), day(23), day(24, ok: false)]).ok, isNull, reason: 'the next run may repair it');
    expect(judge([day(22), day(23), day(24, ok: false), day(24, ok: false)]).ok, isFalse);
    expect(judge([day(22), day(22, ok: false), day(23), day(24)]).ok, isTrue);
    expect(judge([day(30), day(31), day(32)]).ok, isTrue, reason: 'across the new year');
    expect(judge([day(21, ok: false), day(22), day(23), day(24)], from: 22).ok, isTrue, reason: 'an earlier failure');
  });

  group('the widget', () {
    final start = _event('widget_started', {'turn_at': _t0 + _minute, 'widgets': 1});
    Json tick(int pid, {int age = 200}) =>
        _event('widget_tick', {'row': 'a', 'process_age_ms': age}, at: _t0 + 10000, pid: pid);
    Json drawn(int at, {String first = 'w-today-1', List<String> done = const ['a']}) =>
        _event('widget_drawn', {'first': first, 'done': done}, at: at, pid: 2);
    Json turn(int pid) => _event('widget_turn', {}, at: _t0 + _minute, pid: pid);
    final next = drawn(_t0 + _minute + 300, first: 'w-next-1', done: []);
    final applied = _event('widget_applied', {'done': 1}, at: _t0 + 200000);
    final seen = _event('widget_seen', {'tick': true, 'turn': true}, at: _t0 + 200000);
    Verdict judge(List<Json> events) => widget(_report(events: [start, ...events]));

    test('passes with a fast redraw, a new day, finished tasks and the user\'s word', () {
      expect(judge([tick(2), drawn(_t0 + 10700), turn(2), next, applied, seen]).ok, isTrue);
      expect(judge([tick(2), drawn(_t0 + 10700), turn(2), next, applied]).ok, isNull);
      expect(judge([tick(2), drawn(_t0 + 10700), turn(2), next, seen]).ok, isNull);
      Json said(bool? tick, bool? turn) => _event('widget_seen', {'tick': tick, 'turn': turn}, at: _t0 + 200000);
      expect(judge([tick(2), drawn(_t0 + 10700), turn(2), next, applied, said(null, true)]).ok, isNull);
      expect(judge([tick(2), drawn(_t0 + 10700), turn(2), next, applied, said(null, false)]).ok, isFalse);
    });
    test('fails when the row was drawn late or not at all, or the new day never came', () {
      expect(judge([tick(2), drawn(_t0 + 10900), turn(2), next, applied, seen]).ok, isFalse, reason: '900 + 200 ms');
      expect(judge([tick(2), drawn(_t0 + 10100, done: []), turn(2), next, applied, seen]).ok, isFalse);
      expect(judge([tick(2), drawn(_t0 + 10700), turn(2), applied, seen]).ok, isFalse);
      expect(judge([tick(2), drawn(_t0 + 10700), applied, seen]).ok, isFalse, reason: 'an hour later, still no turn');
    });
    test('proves nothing in a process with a Flutter engine', () {
      final engine = _event('engine_attached', {'headless': false}, pid: 1);
      expect(judge([engine, tick(1), drawn(_t0 + 10700), turn(1), next, applied, seen]).ok, isNull);
    });
  });

  group('Bluetooth', () {
    Json seen(String kind, int minute, {bool ui = false, int device = 1, int plus = 0}) =>
        _event(kind, {'device': device, 'ui_open': ui, 'process_age_ms': 300}, at: _t0 + minute * _minute + plus);
    List<Json> times(int n, {bool ui = false}) => [
      for (var i = 1; i <= n; i++) ...[
        seen('bt_connect', 2 * i, ui: ui),
        seen('bt_connect', 2 * i, ui: ui, plus: 1500),
        seen('bt_disconnect', 2 * i + 1, ui: ui),
      ],
    ];
    Verdict judge(List<Json> events, int? counted, {bool? prompt = true, bool allowed = true}) => bluetooth(
      _report(
        events: [
          _event('bluetooth_started', {'bluetooth_allowed': allowed}),
          ...events,
          if (counted != null) _event('bluetooth_counted', {'times': counted, 'prompt': prompt}, at: _t0 + 9000000),
        ],
      ),
    );

    test('compares what was seen with the user\'s own count', () {
      expect(judge(times(10), 10).ok, isTrue);
      expect(judge(times(10), null).ok, isNull);
      expect(judge(times(10), 11).ok, isNull, reason: 'a slip in counting, or one lost');
      expect(judge(times(10), 13).ok, isFalse, reason: 'three were lost');
      expect(judge(times(5), 5).ok, isNull, reason: 'a second link of the same device does not count twice');
      expect(judge(times(10), 10, prompt: false).ok, isNull);
      expect(judge(times(10), 10, prompt: null).text, contains('not sure'));
    });
    test('stays open when the permission was missing or the app was open', () {
      expect(judge([], null, allowed: false).text, contains('not allowed'));
      expect(judge(times(10, ui: true), 10).ok, isNull);
    });
  });

  test('Done by hand counts with the app closed', () {
    Verdict judge(int age, int? drained) => realDone(
      _report(
        presses: [
          {...press(1, age: age, drained: drained), 'test': 'by_hand'},
        ],
      ),
    );
    expect(judge(300, 2000).ok, isTrue);
    expect(judge(90000, 2000).ok, isNull);
    expect(judge(300, null).ok, isNull);
  });

  test('one process: judged by its name, not by its number', () {
    Verdict judge(String name) => oneProcess(
      _report(
        presses: [press(7)],
        events: [
          _event('engine_attached', {'headless': true, 'process': name}, pid: 8),
        ],
      ),
    );
    expect(judge('lab').ok, isTrue);
    expect(judge('lab:other').ok, isFalse);
  });

  test('stress: an error of the second engine is an error', () {
    Verdict judge(Json change) => stress(
      _report(
        events: [
          _event('stress', {
            'done': 200,
            'edits': 400,
            'errors': 0,
            'headless_errors': 0,
            'headless_presses': 90,
            'app_db': 'ok',
            'native_db': 'ok',
            ...change,
          }),
        ],
      ),
    );
    expect(judge({}).ok, isTrue);
    expect(judge({'headless_errors': 1}).ok, isFalse);
    expect(judge({'headless_presses': 0}).ok, isFalse);
    expect(judge({'edits': 50}).ok, isFalse);
  });

  test('a saved file that cannot be read again is no failure: the user may have chosen a cloud folder', () {
    Verdict save(Json data) => saved(
      _report(
        events: [
          _event('report_saved', {'bytes': 9, ...data}),
        ],
      ),
    );
    expect(save({'same': true, 'error': null}).ok, true);
    expect(save({'same': false, 'error': null}).ok, false);
    expect(save({'same': false, 'error': 'PlatformException'}).ok, null);
  });
}
