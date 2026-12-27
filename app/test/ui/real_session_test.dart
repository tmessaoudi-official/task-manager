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

  test('TSK-003, TSK-004: a dropped task is in no list but its own, and can be opened again', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    session.capture([session.parse('find her number 14:00')], parentId: id);
    session.drop(id, all: true);
    await session.settled;
    expect([session.today, session.inbox, session.upcoming, session.done, phone.armed], everyElement(isEmpty));
    final again = await start();
    expect(again.dropped, hasLength(2));
    expect(again.dropped.expand((entry) => entry.runs).map((run) => run.outcome).toSet(), {RunOutcome.cancelled});
    again.reopen(id);
    await again.settled;
    expect([again.dropped.single.title, times().first], ['find her number', at(15, 0)]);
    expect(history().toSet(), {'10:00 created', '10:00 dropped', '10:00 reopened'});
  });

  test('NAG-013: after its reminder came, a dropped task let it go and a deleted one moved it', () async {
    final session = await start();
    final a = await capture(session, 'one 10:01'), b = await capture(session, 'two 10:01');
    clock.at = at(10, 5);
    session
      ..drop(a)
      ..delete(b);
    expect([session[a]!.runs.single.outcome, session[b]!.runs.single.outcome], [RunOutcome.released, RunOutcome.moved]);
  });

  /// How many rows of [table] there are.
  int count(String table) {
    final raw = sqlite3.open('${folder.path}/app.db');
    try {
      return raw.select('SELECT count(*) AS n FROM $table').first['n'] as int;
    } finally {
      raw.close();
    }
  }

  test('DAT-005, TSK-014: Delete forever leaves no word, and no way back', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00 @phone');
    session.capture([session.parse('find her number')], parentId: id);
    final sub = session.subtasks(id).single.id;
    session
      ..delete(id)
      ..deleteForever(id);
    expect([session.takeRefused(), session.canUndo, session[id], session[sub]!.parentId], [false, false, null, null]);
    expect([count('items'), count('reminders'), count('reminder_runs'), count('item_tags')], [1, 0, 0, 0]);
    expect((await start()).trash.single.id, sub);
  });

  test('DAT-005, INS-002: a reminder that counts outlives the text by 90 days', () async {
    final session = await start(), id = await capture(session, 'call mum 10:01 @phone');
    session.edit(id, body: 'her number');
    clock.at = at(10, 5);
    session
      ..complete(id)
      ..delete(id)
      ..deleteForever(id);
    expect(session.takeRefused(), isFalse);
    var again = await start();
    expect([again.trash, again.done, again.inbox, history()], everyElement(isEmpty));
    expect([again[id]!.title, again[id]!.body, again[id]!.runs.single.outcome], ['-', '', RunOutcome.kept]);
    clock.at = DateTime.utc(2027, 3, 3);
    again = await start();
    expect([again[id], count('items'), count('reminders'), count('reminder_runs')], [null, 0, 0, 0]);
  });

  test('DAT-005: what is older than 30 days in Trash goes by itself, and not a minute before', () async {
    final session = await start(), id = await capture(session, 'call mum');
    session.delete(id);
    clock.at = clock.at.add(const Duration(days: 30) - const Duration(minutes: 1));
    expect((await start()).trash, hasLength(1));
    clock.at = clock.at.add(const Duration(minutes: 1));
    await start();
    expect([count('items'), count('item_events')], [0, 0]);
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

  test('TSK-003: what was closed meanwhile is not dropped or completed again, and nothing is said', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    phone.waiting.add(InboxAction.done('a', at: at(15, 2), item: id));
    clock.at = at(15, 5);
    await session.refresh();
    session.drop(id);
    expect([session.takeRefused(), session.didIt, session[id]!.isDropped], [false, false, false]);
    session.complete(id);
    expect([session.didIt, session[id]!.completedAt], [false, at(15, 2)]);
    session.reopen(id);
    expect(session.didIt, isTrue);
  });

  test('TSK-014: Delete forever of what is gone or not in Trash does nothing', () async {
    final session = await start(), id = await capture(session, 'call mum 15:00');
    session.deleteForever(id);
    expect([session.didIt, session[id]!.title], [false, 'call mum']);
    session.delete(id);
    clock.at = clock.at.add(const Duration(days: 30));
    session.tick();
    expect(session[id], isNull);
    expect(session.stillCounts(id), isFalse);
    session.deleteForever(id);
    expect([session.didIt, session.takeRefused()], [false, false]);
  });

  test('UIX-010, DAT-005: what goes from Trash by itself takes an older Undo with it', () async {
    final session = await start(), id = await capture(session, 'trip');
    session.capture([session.parse('pack')], parentId: id);
    final child = session.subtasks(id).single.id;
    session.delete(id);
    clock.at = clock.at.add(const Duration(days: 30) - const Duration(seconds: 2));
    session.restore(child);
    expect(session.canUndo, isTrue);
    session.tick();
    expect(session.canUndo, isTrue, reason: 'nothing has gone yet');
    clock.at = clock.at.add(const Duration(seconds: 3));
    session.tick();
    expect([session.canUndo, session[id], session[child]!.title], [false, null, 'pack']);
  });

  test('UIX-010: Undo takes a new tag off again, in the database too', () async {
    final session = await start(), id = await capture(session, 'call mum');
    session.addTag(id, 'family');
    expect(session.didIt, isTrue);
    session.undo();
    expect([session.didIt, session.tags, session[id]!.tags], [true, isEmpty, isEmpty]);
    session.addTag(id, 'family');
    expect(
      [(await start()).tags.values.single, session.tagNames(session[id]!)],
      [
        'family',
        ['family'],
      ],
    );
  });

  test('CAP-010, DAT-010: whatever quick-add offers to save can be saved', () async {
    final session = await start();
    const parts = [
      '#x', '@x', '#"x y"', '#" x "', '#"  "', '#"\u00a0"', '//', '!1', '!!!', '~9999m', '~99h59', '~24h', '^99999d', //
      '^40320m', '^40321m', '^0m', 'tomorrow', '31/12/9999', '25:00', '15:00', 'in 9999 days', '"', r'\#', '\u{1F600}',
    ];
    final names = [
      for (final count in [40, 41, 80, 81]) ...['@${'é' * count}', '#${'t' * count}', '#"${'\u{1F600}' * count}"'],
    ];
    final texts = [
      for (final part in [...parts, ...names]) ...['buy milk $part', '$part buy milk', '// buy milk $part'],
      for (final a in parts)
        for (final b in parts) 'buy $a milk $b',
    ];
    for (final text in texts) {
      for (final pasted in [false, true]) {
        final draft = session.parse(text, pasted: pasted);
        if (draft.titleProblem != null) continue;
        session.capture([draft]);
        expect(session.didIt, isTrue, reason: text);
      }
    }
  });

  test('TSK-004: what is deleted together comes back together, however long the deletion takes', () async {
    clock.step = const Duration(milliseconds: 1);
    final session = await start(), trip = await capture(session, 'trip');
    session.moveTo(trip, session.addProject('house'));
    for (final title in ['pack', 'book', 'pay']) {
      session.capture([session.parse(title)], parentId: trip);
    }
    final subs = [for (final sub in session.subtasks(trip)) sub.id];
    session
      ..deleteAll([subs.first, trip])
      ..restore(trip);
    expect(session.subtasks(trip), hasLength(3));
    session
      ..deleteProject(session.projects.keys.single, deleteItems: true)
      ..restore(trip);
    expect([session.subtasks(trip).length, session.trash], [3, isEmpty]);
  });

  test('UIX-010: a press on another task leaves the Undo alone', () async {
    final session = await start(),
        id = await capture(session, 'call mum 15:00'),
        other = await capture(session, 'other');
    session.delete(other);
    phone.waiting.add(InboxAction.done('a', at: at(15, 2), item: id));
    await session.refresh();
    session.undo();
    expect([session[other]!.deletedAt, session[id]!.completedAt], [null, at(15, 2)]);
  });

  test('TSK-004: a sub-task typed as a note is a task', () async {
    final session = await start(), trip = await capture(session, 'trip');
    session.capture([session.parse('// milk')], parentId: trip);
    expect(
      [session.didIt, session.subtasks(trip).single.title, session.subtasks(trip).single.isNote],
      [true, 'milk', false],
    );
  });
}
