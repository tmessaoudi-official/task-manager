import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/data/app_database.dart';
import 'package:nagdone/domain/drain.dart';
import 'package:nagdone/domain/health.dart';
import 'package:nagdone/domain/runs.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/ui/session.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:timezone/timezone.dart';

import 'fake_phone.dart';

void main() {
  late MovingClock clock;
  late FakePhone phone;
  late Directory folder;
  final schema = File('assets/schema_1.sql').readAsStringSync();

  setUp(() {
    clock = MovingClock();
    phone = FakePhone();
    folder = Directory.systemTemp.createTempSync('nagdone');
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<Session> start() async {
    final database = AppDatabase.open('${folder.path}/app.db', schema: schema, newId: () => newId(clock.now()));
    addTearDown(database.close);
    final session = Session(clock: clock, zone: UTC, storage: database, phone: phone);
    await session.start((entry, run) => 'detail');
    return session;
  }

  Future<String> capture(Session session, String text) async {
    session.capture([session.parse(text)]);
    await session.settled;
    return session.inbox.first.id;
  }

  List<DateTime> times() => [for (final fire in phone.armed.single.plan) fire.at];
  DateTime at(int hour, int minute) => DateTime.utc(2026, 12, 2, hour, minute);

  test('DAT-003: ids are version 7 and sort by the time they were made', () {
    final ids = [for (var i = 0; i < 1000; i++) newId(clock.now().add(Duration(milliseconds: i)))];
    expect(ids.toSet(), hasLength(1000));
    expect(ids, [...ids]..sort());
    expect(ids, everyElement(matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });

  test('REM-005, NAG-003: a captured task is armed with all its times, and survives a restart', () async {
    final session = await start();
    session.capture([session.parse('call mum 15:00 #family')]);
    await session.settled;
    expect(times(), [at(15, 0), at(15, 10), at(15, 30)]);
    expect([phone.armed.single.title, phone.armed.single.detail], ['call mum', 'detail']);
    final id = phone.armed.single.id;
    phone.armed = [];
    final again = await start();
    expect([again.inbox, again.projects.values.single], [isEmpty, 'family']);
    expect([times().first, phone.armed.single.id], [at(15, 0), id], reason: 'the same run, not a second one');
  });

  test('REM-011: Done on the notification completes the task once, at the time of the press', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    phone.waiting.add(InboxAction.done('a', at: at(15, 2), item: id, run: phone.armed.single.id));
    clock.at = at(18, 0);
    phone.change!();
    await session.settled;
    expect(session.done.single.completedAt, at(15, 2));
    expect(session.done.single.runs.single.outcome, RunOutcome.kept);
    expect([phone.armed, phone.waiting], [isEmpty, isEmpty]);
    session.reopen(id);
    await session.settled;
    phone.waiting.add(InboxAction.done('a', at: at(15, 2), item: id));
    await session.refresh();
    expect(session.done, isEmpty, reason: 'the acknowledgement was lost, the action was not');
  });

  test('UIX-010: a press outside the app is not taken back by an older Undo', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    session.edit(id, title: 'call dad');
    session.complete(await capture(session, 'other'));
    expect(session.canUndo, isTrue);
    phone.waiting.add(InboxAction.done('a', at: at(15, 2), item: id));
    await session.refresh();
    expect(session.canUndo, isFalse);
  });

  test('REM-011, NAG-013: Snooze moves the chain, and the new hour outlives the app', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00'), run = phone.armed.single.id;
    phone
      ..states[run] = (run: NativeRun(run, step0: at(15, 50), snoozeCount: 1), posted: false)
      ..waiting.add(InboxAction.snooze('s', at: at(15, 40), run: run, until: at(15, 50), step0: at(15, 0)));
    clock.at = at(15, 41);
    await session.refresh();
    expect(times(), [at(15, 50), at(16, 0), at(16, 20)]);
    expect(phone.armed.single.snoozeCount, 1);
    clock.at = at(16, 45);
    final again = await start();
    again.complete(id);
    expect(again.done.single.runs.single.outcome, RunOutcome.kept);
  });

  test('NAG-018: an early reminder comes once', () async {
    final session = await start();
    await capture(session, 'pay rent 15:00 ^1h');
    expect([for (final run in phone.armed) run.plan.length], unorderedEquals([1, 3]));
  });

  test('REM-020: completing, deleting and Undo change what is armed', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    session.complete(id);
    await session.settled;
    expect(phone.armed, isEmpty);
    session.undo();
    await session.settled;
    expect(times().first, at(15, 0));
    session.delete(id);
    await session.settled;
    expect(phone.armed, isEmpty);
    expect((await start()).trash.single.title, 'call mum');
  });

  test('REM-007: another zone keeps the time on the clock', () async {
    final session = await start();
    await capture(session, 'call mum 15:00');
    phone.place = Location('phone', [minTime], [0], [
      const TimeZone(Duration(hours: 1), isDst: false, abbreviation: 'x'),
    ]);
    await session.refresh();
    expect(times().first, at(14, 0));
  });

  test('REM-005: what changes nothing for the phone leaves the alarms alone', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00'), before = phone.syncs;
    session
      ..tick()
      ..edit(id, body: 'her new number');
    await session.settled;
    expect(phone.syncs, before);
    session.set(Setting.quietEnd, 8 * 60);
    await session.settled;
    expect([phone.syncs, phone.settings!.quietEnd], [before + 1, '08:00']);
  });

  /// What the history says, oldest first.
  List<String> history() {
    final raw = sqlite3.open('${folder.path}/app.db');
    try {
      return [
        for (final row in raw.select('SELECT * FROM item_events ORDER BY at, id'))
          [
            DateTime.fromMillisecondsSinceEpoch(row['at'] as int, isUtc: true).toIso8601String().substring(11, 16),
            row['kind'],
            ?row['from_value'],
            ?row['to_value'],
          ].join(' '),
      ];
    } finally {
      raw.close();
    }
  }

  test('TSK-002, TSK-007, TSK-014: every action leaves one event, a pass and an edit none', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    for (final action in <void Function()>[
      () => session.edit(id, title: 'call dad'),
      session.tick,
      () => session.setDue(id, DateTime.utc(2026, 12, 3), null),
      () => session.complete(id),
      () => session.reopen(id),
      () => session.delete(id),
      () => session.restore(id),
    ]) {
      clock.at = clock.at.add(const Duration(minutes: 1));
      action();
    }
    expect(history(), [
      '10:00 created',
      '10:03 rescheduled 2026-12-02T15:00 2026-12-03',
      '10:04 completed',
      '10:05 reopened',
      '10:07 restored',
    ]);
  });

  test('UIX-010: Undo takes its events back and records nothing', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    session
      ..complete(id)
      ..undo();
    expect(history(), ['10:00 created']);
    session
      ..capture([session.parse('other')])
      ..undo();
    expect(
      [session.takeRefused(), history()],
      [
        false,
        ['10:00 created'],
      ],
    );
    phone.waiting.add(InboxAction.snooze('s', at: at(16, 1), run: 'nobody', until: at(16, 11)));
    await session.refresh();
    expect(history(), ['10:00 created'], reason: 'an action that did nothing leaves nothing');
  });

  test('REM-011, ADP-010: what was pressed outside is told at the time of each press, once', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00'), run = phone.armed.single.id;
    phone.waiting.addAll([
      InboxAction.snooze('s1', at: at(15, 1), run: run, until: at(15, 11), step0: at(15, 0)),
      InboxAction.snooze('s2', at: at(15, 12), run: run, until: at(15, 22)),
      InboxAction.done('d', at: at(15, 23), item: id, run: run),
    ]);
    clock.at = at(18, 0);
    await session.refresh();
    final told = [
      '10:00 created',
      '15:01 snoozed notification 10m',
      '15:12 snoozed notification 10m',
      '15:23 completed',
    ];
    expect(history(), told);
    phone.waiting.add(InboxAction.done('d', at: at(15, 23), item: id, run: run));
    await session.refresh();
    expect(history(), told);
  });

  test('DAT-010: a refused change leaves no event, and none for the next change', () async {
    final session = await start();
    session.capture([session.parse('call mum')], body: 'x' * 100001);
    expect([session.takeRefused(), history()], [true, isEmpty]);
    session.capture([session.parse('call dad')]);
    expect(history(), ['10:00 created']);
  });

  test('DAT-010: a change that the database refuses is taken back and said', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    session.edit(id, body: 'x' * 100001);
    expect([session.takeRefused(), session.takeRefused(), session[id]!.body], [true, false, '']);
    session.edit(id, body: 'short');
    expect([session.takeRefused(), session[id]!.body], [false, 'short']);
  });

  test('REM-016: the first thing that stands in the way of a reminder', () async {
    expect((await start()).obstacle, FixIt.noExactAlarms);
  });

  test('AND-005: a notification opens its item, a deleted one opens nothing', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    phone.open!(id);
    expect([session.takeOpened(), session.takeOpened()], [id, null]);
    session.delete(id);
    phone.open!(id);
    expect(session.takeOpened(), isNull);
  });
}
