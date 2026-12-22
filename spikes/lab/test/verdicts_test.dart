import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone_lab/verdicts.dart';

const _start = 1000000;

Json _report({
  List<Json> fires = const [],
  List<Json> deliveries = const [],
  List<Json> presses = const [],
  List<Json> events = const [],
}) => {'fires': fires, 'deliveries': deliveries, 'presses': presses, 'events': events};

Json _event(String kind, Json data, {int at = _start, int pid = 1, int boot = 1}) => {
  'kind': kind,
  'data': data,
  'at': at,
  'pid': pid,
  'boot': boot,
};

Json _fire(int step, int late, {String kind = 'exact', int? elapsedLate, bool doze = false}) => {
  'test': 't',
  'step': step,
  'kind': kind,
  'planned_at': _start + step * 60000,
  'fired_at': _start + step * 60000 + late,
  'planned_elapsed': step * 60000,
  'fired_elapsed': step * 60000 + (elapsedLate ?? late),
  'planned_boot': 1,
  'boot': 1,
  'data': <String, Object?>{'doze': doze},
};

final _started = _event('chain_started', {'test': 't', 'steps': 3});

void main() {
  test('a chain passes only when every fire came in time', () {
    Verdict judge(List<Json> fires, {List<Json> deliveries = const []}) =>
        chain(_report(events: [_started], fires: fires, deliveries: deliveries), 't');
    expect(judge([]).ok, isNull);
    expect(judge([_fire(0, 20), _fire(1, 30)]).ok, isNull, reason: 'one is missing and may still come');
    expect(judge([_fire(0, 20), _fire(1, 30), _fire(2, 5000)]).ok, isTrue);
    expect(judge([_fire(0, 20), _fire(1, 30), _fire(2, 5001)]).ok, isFalse);
    expect(
      judge([_fire(0, 20), _fire(1, 30), _fire(2, 40, elapsedLate: 9000)]).ok,
      isFalse,
      reason: 'the wall clock was set back',
    );
    final missed = {'run_id': 't', 'catch_up': 1, 'planned_at': _start + 60000};
    expect(judge([_fire(0, 20)], deliveries: [missed]).ok, isFalse);
    expect(judge([_fire(0, 1), _fire(1, 1), _fire(2, 1), _fire(1, 400000, kind: 'control')]).ok, isTrue);
  });

  test('fires of an earlier start do not count', () {
    final again = _event('chain_started', {'test': 't', 'steps': 3}, at: _start + 600000);
    expect(chain(_report(events: [_started, again], fires: [_fire(0, 1), _fire(1, 1), _fire(2, 1)]), 't').ok, isNull);
  });

  test('a record-only test is never judged', () {
    expect(chain(_report(events: [_started], fires: [_fire(0, 900000)]), 't', recordOnly: true).ok, isNull);
  });

  Json press(int i, {int age = 100, int? drained = 2000, int us = 40000}) => {
    'test': 'p',
    'pid': i,
    'process_age_ms': age,
    'receiver_us': us,
    'received_elapsed': 0,
    'acked_elapsed': drained,
  };

  test('presses: 95 % must be fast, and a press in a running app is no cold press', () {
    final twenty = [for (var i = 0; i < 20; i++) press(i)];
    expect(receiver(_report(presses: twenty), 'p', 20).ok, isTrue);
    expect(receiver(_report(presses: twenty), 'p', 200).ok, isNull);
    final slow = [...twenty.take(18), press(18, us: 600000), press(19, us: 600000)];
    expect(receiver(_report(presses: slow), 'p', 20).ok, isFalse);
    expect(coldDrain(_report(presses: twenty), 'p', 20).ok, isTrue);
    expect(coldDrain(_report(presses: [for (var i = 0; i < 20; i++) press(i, age: 60000)]), 'p', 20).ok, isNull);
    final lost = [...twenty.take(18), press(18, drained: null), press(19, drained: 10001)];
    expect(coldDrain(_report(presses: lost), 'p', 20).ok, isFalse);
  });

  test('backup needs three days in a row with the app never opened', () {
    Json day(int d, {bool opened = false, bool ok = true}) =>
        _event('backup', {'ok': ok, 'opened_since_boot': opened}, at: DateTime(2026, 12, d, 9).millisecondsSinceEpoch);
    expect(backup(_report(events: [day(22), day(23), day(24)])).ok, isTrue);
    expect(backup(_report(events: [day(22), day(23), day(25)])).ok, isNull);
    expect(backup(_report(events: [day(22), day(23), day(24, opened: true)])).ok, isNull);
    expect(backup(_report(events: [day(22), day(23), day(24, ok: false)])).ok, isFalse);
    expect(
      backup(
        _report(
          events: [
            day(30),
            day(31),
            _event('backup', {
              'ok': true,
              'opened_since_boot': false,
            }, at: DateTime(2027, 1, 1, 9).millisecondsSinceEpoch),
          ],
        ),
      ).ok,
      isTrue,
    );
  });

  test('widget: a tick or a turn in a process with a Flutter engine proves nothing', () {
    Json tick(int pid, {int ms = 300}) => _event('widget_tick', {'redraw_ms': ms}, at: _start + 10, pid: pid);
    Json turn(int pid) => _event('widget_turn', {'late_ms': 100}, at: _start + 20, pid: pid);
    final engine = _event('engine_attached', {'headless': false}, pid: 1);
    expect(widget(_report(events: [engine, tick(2), turn(2)])).ok, isTrue);
    expect(widget(_report(events: [engine, tick(1), turn(1)])).ok, isNull);
    expect(widget(_report(events: [engine, tick(2, ms: 1001), turn(2)])).ok, isFalse);
  });

  test('one process: a headless engine elsewhere is a failure', () {
    final presses = [press(7)];
    expect(
      oneProcess(
        _report(
          presses: presses,
          events: [
            _event('engine_attached', {'headless': true}, pid: 7),
          ],
        ),
      ).ok,
      isTrue,
    );
    expect(
      oneProcess(
        _report(
          presses: presses,
          events: [
            _event('engine_attached', {'headless': true}, pid: 8),
          ],
        ),
      ).ok,
      isFalse,
    );
  });
}
