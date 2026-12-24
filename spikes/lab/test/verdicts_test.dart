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
  int widgets = 1,
}) => {
  'fires': fires,
  'deliveries': deliveries,
  'presses': presses,
  'events': events,
  'condition': <String, Object?>{'now': now, 'widget_count': widgets},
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
Json _started(String test, {int steps = 3, int at = _t0, List<int> controls = const []}) => _event('chain_started', {
  'test': test,
  'controls': controls,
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
  int bucket = 10,
  bool restricted = false,
}) => {
  'test': test,
  'step': step,
  'kind': kind,
  'planned_at': _t0 + (step + 1) * _minute - (kind == 'exact' ? 0 : 30000),
  'fired_at': _t0 + (step + 1) * _minute - (kind == 'control' ? 30000 : 0) + late,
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
    'bucket': bucket,
    'background_restricted': restricted,
  },
};

/// One announcement for the missed steps [first] to [last].
Json _missed(String test, int first, int last, {int? at}) => {
  'run_id': test,
  'step': last,
  'exact': 0,
  'catch_up': 1,
  'planned_at': _t0 + (first + 1) * _minute,
  'fired_at': at ?? _t0 + (last + 1) * _minute,
};

/// The restart of the phone: the app hears of it [after] milliseconds after the phone came up.
Json _restarted({int at = _t0 + 30000, int after = 25000, String why = 'BOOT_COMPLETED', bool restricted = false}) => {
  ..._event('rearm', {'why': why, 'background_restricted': restricted}, at: at, boot: 2),
  'elapsed': after,
};

/// The app was swiped away: its screen closed for good.
final _swipe = _event('ui_closed', {'finishing': true}, at: _t0 + 5000);

void main() {
  group('a chain', () {
    Verdict judge(
      String test,
      List<Json> fires, {
      List<Json> deliveries = const [],
      List<Json> events = const [],
      List<int> controls = const [],
      bool swipe = true,
    }) => chain(
      _report(
        events: [
          _started(test, controls: controls),
          if (swipe) _swipe,
          ...events,
        ],
        fires: fires,
        deliveries: deliveries,
      ),
      test,
    );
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
      expect(judge('restart', three('restart', boot: 2), events: [_restarted()]).ok, isTrue);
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

    test('"App closed" needs a sign that the app was swiped away', () {
      final fires = three('swiped');
      expect(judge('swiped', fires, swipe: false).ok, isNull, reason: 'only Home was pressed');
      expect(judge('swiped', fires, swipe: false).text, contains('no swipe'));
      expect(
        judge(
          'swiped',
          fires,
          swipe: false,
          events: [
            _event('ui_closed', {'finishing': false}, at: _t0 + 5000),
          ],
        ).ok,
        isNull,
      );
      Json exit(int endedAt) =>
          _event('exit', {'ended_at': endedAt, 'reason': 10, 'text': 'remove task'}, at: _t0 + 9000000);
      expect(judge('swiped', fires, swipe: false, events: [exit(_t0 + 5000)]).ok, isTrue);
      expect(judge('swiped', fires, swipe: false, events: [exit(_t0 - 5000)]).ok, isNull, reason: 'an earlier swipe');
      expect(judge('swiped', fires, swipe: false, events: [exit(_t0 + 9 * _minute)]).ok, isNull, reason: 'a later one');
      final closedLater = _event('ui_closed', {'finishing': true}, at: _t0 + 9 * _minute);
      expect(judge('swiped', fires, swipe: false, events: [closedLater]).ok, isNull, reason: 'a later one');
    });

    test('a restart is judged only when the app heard of it soon, in the new boot, and lost nothing', () {
      final fires = three('restart', boot: 2);
      expect(judge('restart', fires, events: [_restarted(after: 180000)]).ok, isTrue);
      final late = judge('restart', fires, events: [_restarted(after: 690000)]);
      expect(late.ok, isNull);
      expect(late.text, contains('690.0 s after it'));
      final up = _restarted(at: _t0 + _minute + 1000);
      expect(
        judge('restart', fires.skip(1).toList(), deliveries: [_missed('restart', 0, 0)], events: [up]).ok,
        isNull,
        reason: 'one fire was lost while the phone started',
      );
      expect(
        judge('restart', fires.skip(1).toList(), deliveries: [_missed('restart', 0, 0)], events: [_restarted()]).ok,
        isFalse,
        reason: 'due when the phone was up',
      );
      final sameBoot = {..._restarted(at: _t0 + _minute + 1000), 'boot': 1};
      expect(
        judge('restart', fires.skip(1).toList(), deliveries: [_missed('restart', 0, 0)], events: [sameBoot]).ok,
        isFalse,
        reason: 'Android 15 sends the same message after a force stop',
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
      Json rearm(String why) => _restarted(why: why);
      final fires = three('restart', boot: 2);
      expect(judge('restart', fires, events: [rearm('BOOT_COMPLETED')]).ok, isTrue);
      expect(judge('restart', fires, events: [rearm('BOOT_COMPLETED'), rearm('app_open')]).ok, isNull);
      expect(judge('restart', fires, events: [rearm('app_open')]).ok, isFalse);
    });

    group('held back by the phone:', () {
      List<Json> fires(String test, {int bucket = 10, bool restricted = false, bool charging = false}) => [
        for (var i = 0; i < 3; i++) _fire(test, i, 20, bucket: bucket, restricted: restricted, charging: charging),
      ];

      test('the battery setting and the standby bucket are two tests, each read from its own state', () {
        expect(judge('restricted', fires('restricted', restricted: true)).text, startsWith('recorded'));
        expect(judge('restricted', fires('restricted', bucket: 45)).text, contains('please repeat'));
        expect(judge('bucket', fires('bucket', bucket: 45)).text, startsWith('recorded'));
        expect(judge('bucket', fires('bucket', restricted: true)).text, contains('please repeat'));
        expect(judge('bucket', fires('bucket', bucket: 45, charging: true)).text, contains('please repeat'));
      });

      test('says whether the control alarm was held back', () {
        String text(List<Json> controls) =>
            judge('restricted', [...fires('restricted', restricted: true), ...controls], controls: [30]).text;
        Json control(int step, int late) => _fire('restricted', step, late, kind: 'control');
        expect(text([]), contains('3 of 3 control alarms held back'));
        expect(text([control(0, 10), control(1, 30000)]), contains('2 of 3 control alarms held back'));
        expect(text([for (var i = 0; i < 3; i++) control(i, 10)]), contains('0 of 3 control alarms held back'));
      });

      test('a restart while restricted says when the app heard of it', () {
        String text(List<Json> events, {List<Json> fires = const []}) => judge(
          'restart_restricted',
          fires,
          deliveries: [_missed('restart_restricted', 0, 2, at: _t0 + 9 * _minute + 50)],
          events: events,
        ).text;
        final opened = _restarted(at: _t0 + 9 * _minute + 100, why: 'app_open', restricted: true);
        final heard = _restarted(at: _t0 + 9 * _minute + 60, after: 500000, restricted: true);
        expect(text([heard, opened]), allOf(startsWith('recorded'), contains('only when you opened the app')));
        expect(text([opened]), allOf(startsWith('recorded'), contains('only when you opened the app')));
        expect(text([opened]), contains('3 announced as missed'));
        final openedLater = _restarted(at: _t0 + 50 * _minute, why: 'app_open');
        expect(
          text([heard, opened, openedLater]),
          startsWith('recorded'),
          reason: 'the setting was put back afterwards',
        );
        expect(text([_restarted(restricted: true), opened]), contains('told the app of the restart after 25.0 s'));
        expect(
          text([_restarted(), opened]),
          contains('please repeat'),
          reason: 'the setting was off after the restart',
        );
        expect(
          text([
            {...opened, 'boot': 1},
          ]),
          contains('please repeat'),
          reason: 'no restart',
        );
      });
    });

    test('a restart behind a lock counts only when the unlock came after the first reminder', () {
      String text(List<Json> events) => judge(
        'restart_locked',
        [_fire('restart_locked', 2, 20, boot: 2)],
        deliveries: [_missed('restart_locked', 0, 1, at: _t0 + 2 * _minute + 5000)],
        events: events,
      ).text;
      final unlocked = _t0 + 2 * _minute + 5000;
      expect(
        text([_restarted(at: unlocked)]),
        allOf(startsWith('recorded: 1 of 3'), contains('2 due while the phone was starting')),
      );
      expect(text([_restarted(at: _t0 + _minute - 1000)]), contains('was not locked long enough'));
      expect(text([]), contains('was not locked long enough'));
      expect(text([_restarted(at: unlocked, why: 'app_open')]), contains('was not locked long enough'));
    });

    test('a withdrawn permission says who announced the missed steps, and how late', () {
      String text(String why) => judge(
        'withdrawn',
        [],
        deliveries: [_missed('withdrawn', 0, 2, at: _t0 + 6 * _minute)],
        events: [
          _event('rearm', {'why': why, 'exact_allowed': false}, at: _t0 + 6 * _minute + 5),
        ],
      ).text;
      expect(text('backstop'), contains('3 by the extra alarm, up to 300.0 s late'));
      expect(text('app_open'), contains('3 only when the app was opened'));
      expect(judge('withdrawn', three('withdrawn', exact: false)).text, contains('3 by an inexact alarm'));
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

  group('backup', () {
    int noon(int d) => DateTime(2026, 12, d, 12).millisecondsSinceEpoch;
    Json day(int d, {bool opened = false, bool ok = true, String period = '24h', int plus = 0}) => _event('backup', {
      'ok': ok,
      'period': period,
      'opened_since_boot': opened,
      'error': ok ? null : 'not created',
    }, at: noon(d) + plus);
    Verdict judge(List<Json> days, {int from = 1, List<Json> fires = const []}) => backup(
      _report(
        fires: fires,
        events: [
          _event('backup_started', {}, at: noon(from)),
          ...days,
        ],
      ),
    );

    test('needs three files of the daily job in a row with the app never opened, since the latest start', () {
      expect(judge([day(22), day(23), day(24)]).ok, isTrue);
      expect(judge([day(22), day(23), day(25)]).ok, isNull);
      expect(judge([day(22), day(23), day(24, opened: true)]).ok, isNull);
      expect(judge([day(22), day(23), day(24, ok: false)]).ok, isNull, reason: 'the next run may repair it');
      expect(judge([day(22), day(23), day(24, ok: false), day(24, ok: false, period: '6h')]).ok, isFalse);
      expect(judge([day(22), day(22, ok: false, period: '6h'), day(23), day(24)]).ok, isTrue);
      expect(judge([day(30), day(31), day(32)]).ok, isTrue, reason: 'across the new year');
      expect(judge([day(21, ok: false), day(22), day(23), day(24)], from: 22).ok, isTrue, reason: 'an earlier failure');
      const later = 11 * 3600000 + 50 * 60000;
      expect(
        judge([day(22), day(23, plus: later), day(25, plus: -later)]).ok,
        isTrue,
        reason: 'one slid past midnight',
      );
    });

    test('the six-hour job alone proves nothing about the daily one', () {
      final v = judge([
        for (final d in [22, 23, 24]) day(d, period: '6h'),
      ]);
      expect(v.ok, isNull);
      expect(v.text, allOf(contains('0 files of the daily job'), contains('3 of the six-hour job')));
    });

    test('calls that the app of the folder did not answer are named, and decide nothing', () {
      Json refused(int d, {String period = '24h'}) =>
          _event('backup_refused', {'period': period, 'attempt': 1}, at: noon(d) - 1000);
      final v = judge([refused(20), refused(22), day(22), day(23), refused(24), day(24)], from: 21);
      expect(v.ok, isTrue);
      expect(v.text, contains('2 calls that the app of the folder did not answer'));
      expect(judge([day(22)]).text, isNot(contains('did not answer')));
      // The emulator freezes that app on purpose, and one of those runs has to fail.
      final onPurpose = judge([
        refused(22, period: 'frozen'),
        day(22, ok: false, period: 'frozen'),
        day(22, ok: false, period: 'frozen', plus: 1000),
      ]);
      expect((onPurpose.ok, onPurpose.text), (null, 'started, nothing written yet'));
    });

    test('a file written just after an alarm of the lab may owe it to that alarm', () {
      Json alarm(int d, int before) => {..._fire('three_days', 0, 0), 'fired_at': noon(d) - before * _minute};
      final days = [day(22), day(23), day(24)];
      expect(judge(days, fires: [alarm(23, 59)]).ok, isNull);
      expect(judge(days, fires: [alarm(23, 59)]).text, contains('1 of them within an hour of an alarm'));
      expect(judge(days, fires: [alarm(23, 300), alarm(23, -300)]).ok, isTrue);
    });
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

  group('the widget over the days alone', () {
    const day = 1440 * _minute;
    final start = _event('widget_started', {'turn_at': _t0 + day, 'widgets': 1, 'first': 'w-day0-1'});
    Json turn(int n, {bool doze = true, int boot = 2}) => _event(
      'widget_turn',
      {'first': 'w-day$n-1', 'doze': doze, 'charging': false},
      at: _t0 + n * day,
      boot: boot,
      pid: 2,
    );
    Json drawn(int n, int after) =>
        _event('widget_drawn', {'first': 'w-day$n-1', 'done': <String>[]}, at: _t0 + n * day + after, boot: 2, pid: 2);
    int lastTurn(List<Json> events) => events.where((e) => e['kind'] == 'widget_turn').last['at']! as int;
    Verdict judge(List<Json> events) => widgetDays(
      _report(events: [start, ...events], now: events.isEmpty ? _t0 + 4 * day : lastTurn(events) + 10 * _minute),
    );

    test('passes when a sleeping phone turned the page in time, after a restart', () {
      final v = judge([turn(1), drawn(1, 900), turn(2, doze: false), drawn(2, 400)]);
      expect(v.ok, isTrue);
      expect(v.text, contains('1 of 2 in deep sleep'));
      expect(judge([turn(1, boot: 1), drawn(1, 900)]).ok, isNull, reason: 'the phone was not restarted');
      expect(judge([turn(1, doze: false), drawn(1, 900)]).ok, isNull, reason: 'it never slept');
    });
    test('a page that turned late is open, one that never turned is a failure', () {
      expect(judge([turn(1), drawn(1, 61000)]).ok, isNull);
      expect(judge([turn(1), drawn(1, 61000)]).text, contains('61.0 s'));
      expect(judge([turn(1), drawn(0, 200), turn(2), drawn(2, 200)]).ok, isFalse);
      expect(judge([turn(2), drawn(2, 200)]).ok, isNull, reason: 'the first of two turns is missing');
      expect(judge([]).ok, isFalse, reason: 'four days and no alarm');
    });
    test('a widget that has left the home screen proves nothing about the page', () {
      final events = [start, turn(1)], now = lastTurn([turn(1)]) + 10 * _minute;
      expect(widgetDays(_report(events: events, now: now)).ok, isFalse);
      final gone = widgetDays(_report(events: events, now: now, widgets: 0));
      expect(gone.ok, isNull);
      expect(gone.text, contains('no longer on the home screen'));
    });
    test('does not disturb the test of the same day, nor the other way round', () {
      final short = _event('widget_started', {
        'turn_at': _t0 - 100000,
        'widgets': 1,
        'first': 'w-today-1',
      }, at: _t0 - 300000);
      final events = [short, start, turn(1), drawn(1, 900)];
      expect(widget(_report(events: events)).text, contains('0 ticks'));
      expect(widgetDays(_report(events: events, now: _t0 + day + 10 * _minute)).ok, isTrue);
      expect(widgetDays(_report(events: [short])).text, 'not started');
      expect(widget(_report(events: [start])).text, 'not started');
    });
  });

  group('Bluetooth', () {
    Json seen(String kind, int minute, {bool ui = false, int device = 1, int plus = 0, int age = 300}) =>
        _event(kind, {'device': device, 'ui_open': ui, 'process_age_ms': age}, at: _t0 + minute * _minute + plus);
    List<Json> times(int n, {bool ui = false, int age = 300}) => [
      for (var i = 1; i <= n; i++) ...[
        seen('bt_connect', 2 * i, ui: ui, age: age),
        seen('bt_connect', 2 * i, ui: ui, plus: 1500, age: age),
        seen('bt_disconnect', 2 * i + 1, ui: ui, age: age),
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
      expect(judge(times(10, age: 600000), 10).ok, isNull, reason: 'the process was still there each time');
      final mixed = [...times(10), seen('bt_connect', 30, age: 90000), seen('bt_disconnect', 31, age: 90000)];
      expect(judge(mixed, 11).ok, isTrue, reason: 'ten of eleven found the app closed');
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
