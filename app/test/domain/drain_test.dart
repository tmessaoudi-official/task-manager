import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/drain.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/runs.dart';
import 'package:timezone/data/latest_all.dart' as zones;
import 'package:timezone/timezone.dart';

final _edited = DateTime.utc(2026, 12, 1, 8);
final _nine = DateTime.utc(2026, 12, 3, 8); // 09:00 in Paris

DateTime at(int minutes) => _nine.add(Duration(minutes: minutes));

DrainedItem task({bool open = true, List<Run>? runs, DateTime? updatedAt}) => DrainedItem(
  task: RemindedTask(
    dueDate: DateTime.utc(2026, 12, 3),
    dueMinute: 9 * 60,
    open: open,
    updatedAt: updatedAt ?? _edited,
    reminders: [TimedReminder.relative('r', 0, updatedAt: _edited)],
  ),
  runs: runs ?? [run('run')],
);

Run run(String id, {RunOutcome? outcome, DateTime? scheduledAt}) => Run(
  id: id,
  reminder: 'r',
  key: '2026-12-03T09:00',
  scheduledAt: scheduledAt ?? _nine,
  level: NagLevel.nudge,
  promise: true,
  outcome: outcome,
  endedAt: outcome == null ? null : at(1),
);

String show(Drain drain) => [
  for (final MapEntry(:key, value: item) in drain.items.entries)
    '$key ${item.task.open ? 'open' : 'done ${item.completedAt}'} ${item.task.updatedAt} '
        '${[for (final r in item.runs) '${r.id} ${r.outcome?.name} ${r.endedAt} ${r.chainStart} ${r.snoozeCount}']}',
  (drain.applied.toList()..sort()).join(','),
].join('\n');

void main() {
  zones.initializeTimeZones();
  final paris = getLocation('Europe/Paris'), newYork = getLocation('America/New_York');

  Drain drain(Map<String, DrainedItem> items, {Location? zone}) => Drain(items, zone: zone ?? paris);

  group('REM-011 done', () {
    test('counts from the press, however late it is applied', () {
      for (final (minutes, outcome) in [(-5, RunOutcome.kept), (60, RunOutcome.kept), (61, RunOutcome.late)]) {
        final (after, effect) = drain({'a': task()})
            .apply(InboxAction.done('1', at: at(minutes), item: 'a', run: 'run'));
        final item = after.items['a']!;
        expect((effect, item.task.open, item.completedAt), (DrainEffect.completed, false, at(minutes)));
        expect((item.runs.single.outcome, item.runs.single.endedAt), (outcome, at(minutes)));
        expect(item.task.updatedAt, at(minutes));
      }
    });

    test('keeps an all-day promise until the day of the user ends, whatever else was pending', () {
      final allDay = DrainedItem(
        task: RemindedTask(
          dueDate: DateTime.utc(2026, 12, 3),
          updatedAt: _edited,
          reminders: [TimedReminder.relative('r', 0, updatedAt: _edited)],
        ),
        runs: [run('run')],
      );
      for (final (minutes, outcome) in [(18 * 60 + 59, RunOutcome.kept), (19 * 60, RunOutcome.late)]) {
        final before = Drain(
          {'a': allDay},
          zone: paris,
          settings: const RunSettings(dayStart: 4 * 60),
        );
        final signalled = before.adopt([]).apply(InboxAction.signal('0', at: at(0))).$1;
        final (after, _) = signalled.apply(InboxAction.done('1', at: at(minutes), item: 'a', run: 'run'));
        expect(after.items['a']!.runs.single.outcome, outcome, reason: '$minutes minutes after 09:00');
      }
    });

    test('neither moves the stamp of a later edit back, nor is judged by it', () {
      final (after, _) = drain({'a': task(updatedAt: at(90))}).apply(InboxAction.done('1', at: at(5), item: 'a'));
      final item = after.items['a']!;
      expect((item.task.updatedAt, item.completedAt), (at(90), at(5)));
      expect((item.runs.single.outcome, item.runs.single.endedAt), (RunOutcome.kept, at(5)));
    });

    test('from the widget names no run and ends every live one', () {
      final both = [run('run'), run('other'), run('old', outcome: RunOutcome.moved)];
      final (after, _) = drain({'a': task(runs: both)}).apply(InboxAction.done('1', at: at(5), item: 'a'));
      expect(after.items['a']!.runs.map((r) => r.outcome), [RunOutcome.kept, RunOutcome.kept, RunOutcome.moved]);
    });

    test('still counts when its run was moved or cancelled a moment earlier', () {
      for (final outcome in [RunOutcome.moved, RunOutcome.cancelled, RunOutcome.released]) {
        final before = drain({
          'a': task(
            runs: [
              run('run', outcome: outcome),
              run('new'),
            ],
          ),
        });
        final (after, effect) = before.apply(InboxAction.done('1', at: at(5), item: 'a', run: 'run'));
        expect((effect, after.items['a']!.runs.first.outcome), (DrainEffect.completed, outcome));
      }
    });

    test('does nothing for an occurrence completed before, a task that is not open, or one that is gone', () {
      for (final (items, item) in [
        (
          {
            'a': task(runs: [run('run', outcome: RunOutcome.kept)]),
          },
          'a',
        ),
        (
          {
            'a': task(runs: [run('run', outcome: RunOutcome.late)]),
          },
          'a',
        ),
        ({'a': task(open: false)}, 'a'),
        (<String, DrainedItem>{}, 'a'),
      ]) {
        final before = drain(items);
        final (after, effect) = before.apply(InboxAction.done('1', at: at(5), item: item, run: 'run'));
        expect((effect, after.applied.single), (DrainEffect.refused, '1'));
        expect(after.items, before.items);
      }
    });
  });

  group('REM-011 snooze', () {
    test('starts the chain again and counts', () {
      var state = drain({'a': task()});
      for (final (id, until) in [('1', 15), ('2', 45)]) {
        DrainEffect effect;
        (state, effect) = state.apply(InboxAction.snooze(id, at: at(until - 10), run: 'run', until: at(until)));
        expect(effect, DrainEffect.snoozed);
      }
      final after = state.items['a']!.runs.single;
      expect((after.chainStart, after.snoozeCount, after.scheduledAt, after.isLive), (at(45), 2, _nine, true));
      expect(state.items['a']!.task.updatedAt, _edited);
    });

    test('NAG-013: gives a new hour when it was pressed in the first one, however late it is applied', () {
      for (final (press, until, done, outcome) in [
        (3, 63, 64, RunOutcome.kept),
        (60, 70, 130, RunOutcome.kept),
        (60, 70, 131, RunOutcome.late),
        (61, 71, 72, RunOutcome.late),
      ]) {
        final state = drain({'a': task()})
            .apply(InboxAction.snooze('1', at: at(press), run: 'run', until: at(until)))
            .$1
            .apply(InboxAction.done('2', at: at(done), item: 'a', run: 'run'))
            .$1;
        expect(state.items['a']!.runs.single.outcome, outcome, reason: 'snoozed after $press, done after $done');
      }
    });

    test('of a task that is no longer open is refused, also while a run of it is still live', () {
      final before = drain({'a': task(open: false)});
      final (after, effect) = before.apply(InboxAction.snooze('1', at: at(5), run: 'run', until: at(15)));
      expect((effect, after.items, after.applied.single), (DrainEffect.refused, before.items, '1'));
    });

    test('of a run that ended or is unknown is refused', () {
      final before = drain({
        'a': task(runs: [run('run', outcome: RunOutcome.moved)]),
      });
      for (final name in ['run', 'nowhere']) {
        final (after, effect) = before.apply(InboxAction.snooze('1', at: at(5), run: name, until: at(15)));
        expect((effect, after.items), (DrainEffect.refused, before.items));
      }
    });
  });

  test('REM-011: a signal changes nothing and is applied', () {
    final before = drain({'a': task()});
    final (after, effect) = before.apply(InboxAction.signal('1', at: at(5)));
    expect((effect, after.items, after.applied.single), (DrainEffect.none, before.items, '1'));
  });

  test('REM-011: a floating reminder that native code moved to a new zone is judged by the time it fired', () {
    final fired = at(6 * 60); // 09:00 in New York
    InboxAction done() => InboxAction.done('1', at: fired.add(const Duration(minutes: 5)), item: 'a', run: 'run');
    final state = drain({'a': task()}, zone: newYork);
    expect(state.apply(done()).$1.items['a']!.runs.single.outcome, RunOutcome.late);
    final adopted = state.adopt([NativeRun('run', step0: fired, snoozeCount: 0)]);
    expect(adopted.items['a']!.runs.single.scheduledAt, fired);
    expect(adopted.apply(done()).$1.items['a']!.runs.single.outcome, RunOutcome.kept);
  });

  test('REM-011: the plan of a snoozed or an ended run says nothing about its time', () {
    final snoozed = drain({'a': task()}).apply(InboxAction.snooze('1', at: at(5), run: 'run', until: at(15))).$1;
    final ended = drain({
      'a': task(runs: [run('run', outcome: RunOutcome.moved)]),
    });
    final waiting = drain({'a': task()}); // snoozed natively, the action not applied yet
    for (final (state, count) in [(snoozed, 0), (ended, 0), (waiting, 1)]) {
      final after = state.adopt([NativeRun('run', step0: at(15), snoozeCount: count)]);
      expect(after.items['a']!.runs.single.scheduledAt, _nine);
    }
  });

  test(
    'REM-011: a reminder that native code moved to a new zone and the user snoozed is judged by the time it fired',
    () {
      final fired = at(6 * 60); // 09:00 in New York
      DateTime after(int minutes) => fired.add(Duration(minutes: minutes));
      InboxAction snooze(String id, int press, {DateTime? step0}) =>
          InboxAction.snooze(id, at: after(press), run: 'run', until: after(press + 10), step0: step0);
      for (final (minutes, outcome) in [(12, RunOutcome.kept), (71, RunOutcome.kept), (72, RunOutcome.late)]) {
        final state = drain(
          {'a': task()},
          zone: newYork,
        ).adopt([NativeRun('run', step0: after(11), snoozeCount: 1)]).apply(snooze('1', 1, step0: fired)).$1;
        expect(state.items['a']!.runs.single.scheduledAt, fired);
        final (done, _) = state.apply(InboxAction.done('2', at: after(minutes), item: 'a', run: 'run'));
        expect(done.items['a']!.runs.single.outcome, outcome, reason: 'done $minutes minutes after it rang');
      }

      // A store that was rebuilt after a snooze counts from 0 again, and its plan starts at that snooze.
      final snoozed = drain({'a': task()}).apply(InboxAction.snooze('1', at: at(5), run: 'run', until: at(15))).$1;
      final again = snoozed.apply(InboxAction.snooze('2', at: at(16), run: 'run', until: at(26), step0: at(15))).$1;
      expect(again.items['a']!.runs.single.scheduledAt, _nine);
    },
  );

  test('REM-011: reading what native code knows leaves a completed task as it was', () {
    final done = DrainedItem(task: task(open: false).task, runs: const [], completedAt: at(5));
    expect(drain({'a': done}).adopt(const []).items['a']!.completedAt, at(5));
  });

  test('REM-011: a crash after any commit applies each of ten actions exactly once', () {
    final start = drain({
      for (final id in ['a', 'b', 'c', 'd']) id: task(runs: [run('$id-run')]),
    });
    final actions = [
      InboxAction.snooze('01', at: at(1), run: 'a-run', until: at(11)),
      InboxAction.done('02', at: at(2), item: 'b', run: 'b-run'),
      InboxAction.signal('03', at: at(3)),
      InboxAction.snooze('04', at: at(4), run: 'c-run', until: at(14)),
      InboxAction.snooze('05', at: at(12), run: 'a-run', until: at(22)),
      InboxAction.done('06', at: at(13), item: 'b'),
      InboxAction.snooze('07', at: at(14), run: 'b-run', until: at(24)),
      InboxAction.done('08', at: at(23), item: 'a', run: 'a-run'),
      InboxAction.done('09', at: at(24), item: 'gone', run: 'gone-run'),
      InboxAction.done('10', at: at(70), item: 'd', run: 'd-run'),
    ];
    Drain play(Drain from, Iterable<InboxAction> list) => list.fold(from, (state, action) => state.apply(action).$1);
    final whole = show(play(start, actions));
    expect(whole, contains('a-run kept'));
    expect(whole, contains('d-run late'));
    for (var crash = 1; crash <= actions.length; crash++) {
      final kept = play(start, actions.take(crash));
      for (var acked = 0; acked < crash; acked++) {
        expect(show(play(kept, actions.skip(acked))), whole, reason: 'crash after $crash, $acked acknowledged');
      }
      expect(kept.apply(actions[crash - 1]).$2, DrainEffect.repeated);
    }
  });
}
