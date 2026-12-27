import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/data/app_database.dart';
import 'package:nagdone/domain/drain.dart';
import 'package:nagdone/domain/entry.dart';
import 'package:nagdone/domain/history.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/ports.dart';
import 'package:nagdone/domain/runs.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 10), schema = File('assets/schema_1.sql').readAsStringSync();
  var ids = 0;
  String newId() => 'new${++ids}';
  late Directory folder;
  late String path;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('nagdone');
    path = '${folder.path}/app.db';
  });
  tearDown(() => folder.deleteSync(recursive: true));

  AppDatabase open() {
    final database = AppDatabase.open(path, schema: schema, newId: newId);
    addTearDown(database.close);
    return database;
  }

  List<Map<String, Object?>> rows(String sql) {
    final raw = sqlite3.open(path);
    try {
      return [
        for (final row in raw.select(sql)) {...row},
      ];
    } finally {
      raw.close();
    }
  }

  Entry task({
    String id = 't',
    String title = 'call mum',
    List<Run> runs = const [],
    List<TimedReminder>? reminders,
    String? project,
  }) => Entry(
    id: id,
    title: title,
    sortKey: 'V',
    body: 'her new number',
    priority: 1,
    estimate: 20,
    tags: const ['family'],
    projectId: project,
    runs: runs,
    task: RemindedTask(
      updatedAt: now,
      dueDate: DateTime.utc(2026, 12, 28),
      dueMinute: 15 * 60 + 5,
      level: NagLevel.nag,
      reminders: reminders ?? [TimedReminder.relative('r', -30, updatedAt: now)],
    ),
  );
  final run = Run(
    id: 'u',
    reminder: 'r',
    key: '2026-12-28T14:35',
    scheduledAt: DateTime.utc(2026, 12, 28, 13, 35),
    chainStart: DateTime.utc(2026, 12, 28, 13, 50),
    hourFrom: DateTime.utc(2026, 12, 28, 13, 50),
    level: NagLevel.nag,
    promise: true,
    snoozeCount: 1,
  );

  test('DAT-007: the app carries the schema of the spec', () {
    expect(schema, File('../docs/spec/schema.sql').readAsStringSync());
    expect(
      File('../packages/nagdone_native/android/src/main/assets/schema-native.sql').readAsStringSync(),
      File('../docs/spec/schema-native.sql').readAsStringSync(),
    );
  });

  test('DAT-001: a new file has the schema, write-ahead logging and foreign keys', () {
    final database = open();
    expect(database.pragma('journal_mode'), 'wal');
    expect(database.pragma('foreign_keys'), 1);
    expect(database.pragma('user_version'), 1);
  });

  test('DAT-004: everything comes back after a restart', () {
    open().save(
      Saved(
        entries: [
          task(runs: [run], project: 'p'),
          Entry(
            id: 'n',
            title: 'idea',
            sortKey: 'W',
            isNote: true,
            task: RemindedTask(updatedAt: now),
          ),
          Entry(
            id: 'd',
            title: 'done',
            sortKey: 'X',
            completedAt: now,
            task: RemindedTask(updatedAt: now, open: false, dueDate: DateTime.utc(2026, 12, 26)),
          ),
        ],
        projects: const {'p': 'house', 'q': 'garden'},
        archived: const {'q'},
        settings: const {'day_start': '04:00', 'all_day_reminder_time': '08:00', 'from_the_future': 'x'},
      ),
      now: now,
    );
    final saved = open().load();
    final [first, note, done] = saved.entries;
    expect(
      [first.title, first.body, first.priority, first.estimate, first.projectId, first.sortKey, ...first.tags],
      ['call mum', 'her new number', 1, 20, 'p', 'V', 'family'],
    );
    expect(
      [first.task.dueDate, first.task.dueMinute, first.task.level, first.task.open, first.task.updatedAt],
      [DateTime.utc(2026, 12, 28), 905, NagLevel.nag, true, now],
    );
    expect([first.task.reminders.single.id, first.task.reminders.single.offsetMin], ['r', -30]);
    final back = first.runs.single;
    expect(
      [back.id, back.reminder, back.key, back.scheduledAt, back.chainStart, back.hourFrom, back.level, back.promise],
      [run.id, run.reminder, run.key, run.scheduledAt, run.chainStart, run.hourFrom, run.level, run.promise],
    );
    expect([back.snoozeCount, back.isLive, back.posted], [1, true, null]);
    expect([note.isNote, note.task.dueDate, done.completedAt, done.task.open], [true, null, now, false]);
    expect([done.task.dueDate, done.task.dueMinute], [DateTime.utc(2026, 12, 26), null]);
    expect(saved.projects, {'p': 'house', 'q': 'garden'});
    expect(saved.projects.keys, ['p', 'q']);
    expect(saved.archived, {'q'});
    expect(saved.settings, {'day_start': '04:00', 'all_day_reminder_time': '08:00', 'from_the_future': 'x'});
    expect(saved.allDayChanged, now);
  });

  test('DAT-002: a removed reminder stays as a deleted row, because its history refers to it', () {
    final database = open()
      ..save(
        Saved(
          entries: [
            task(runs: [run]),
          ],
        ),
        now: now,
      );
    final ended = run.copyWith(outcome: RunOutcome.moved, endedAt: now);
    database.save(
      Saved(
        entries: [
          task(runs: [ended], reminders: []),
        ],
      ),
      now: now,
    );
    expect(rows('SELECT deleted_at FROM reminders').single['deleted_at'], now.millisecondsSinceEpoch);
    final entry = open().load().entries.single;
    expect([entry.task.reminders, entry.runs.single.outcome], [isEmpty, RunOutcome.moved]);
    database.save(
      Saved(
        entries: [
          task(runs: [run]),
        ],
      ),
      now: now,
    );
    expect(rows('SELECT deleted_at FROM reminders').single['deleted_at'], isNull, reason: 'Undo brings it back');
  });

  test('TSK-006: two spellings of a tag are one tag, and a tag is tied to an item once', () {
    Entry tagged(String id, String tag) => Entry(
      id: id,
      title: id,
      sortKey: id,
      tags: [tag],
      task: RemindedTask(updatedAt: now),
    );
    final database = open()..save(Saved(entries: [tagged('a', 'Été'), tagged('b', 'été')]), now: now);
    database.save(Saved(entries: [tagged('a', 'Été'), tagged('b', 'été')]), now: now);
    expect(rows('SELECT name FROM tags').single['name'], 'Été');
    expect(rows('SELECT * FROM item_tags'), hasLength(2));
  });

  test('UIX-010: an undone capture leaves no row', () {
    final database = open()
      ..save(
        Saved(
          entries: [
            task(runs: [run], project: 'p'),
          ],
          projects: const {'p': 'house'},
        ),
        now: now,
      );
    database.save(const Saved(), now: now);
    for (final table in ['items', 'reminders', 'reminder_runs', 'item_tags', 'projects']) {
      expect(rows('SELECT * FROM $table'), isEmpty, reason: table);
    }
    expect(rows('PRAGMA foreign_key_check'), isEmpty);
  });

  test('REM-011: an action is stored with its effect, or neither is', () {
    final database = open(), action = InboxAction.done('a', at: now, item: 't', run: 'u');
    database.save(
      Saved(entries: [task()]),
      now: now,
      actions: [action],
    );
    expect(database.applied(['a', 'b']), {'a'});
    final second = InboxAction.done('b', at: now, item: 't', run: 'u');
    expect(
      () => database.save(
        Saved(entries: [task(title: ' ')]),
        now: now,
        actions: [second],
      ),
      throwsA(isA<StorageFailure>()),
    );
    expect(database.applied(['a', 'b']), {'a'});
    expect(database.load().entries.single.title, 'call mum');
    database.save(
      Saved(entries: [task(title: 'call dad')]),
      now: now,
      actions: [second],
    );
    expect(open().load().entries.single.title, 'call dad', reason: 'the next change is stored again');
  });

  test('DAT-007: a file of a later version is left as it is', () {
    sqlite3.open(path)
      ..execute('PRAGMA user_version = 99')
      ..close();
    final before = File(path).readAsBytesSync();
    expect(() => AppDatabase.open(path, schema: schema, newId: newId), throwsA(isA<StorageFailure>()));
    expect(File(path).readAsBytesSync(), before);
  });

  test('DAT-013: a damaged file is refused and left as it is', () {
    File(path).writeAsBytesSync(List.filled(8192, 7));
    expect(() => AppDatabase.open(path, schema: schema, newId: newId), throwsA(isA<StorageFailure>()));
    expect(File(path).readAsBytesSync(), List.filled(8192, 7));
  });

  test('UIX-010, DAT-005: an item that is removed takes its whole history with it, and no other', () {
    const created = (kind: EventKind.created, from: null, to: null);
    final database = open()
      ..save(
        Saved(
          entries: [
            task(),
            task(id: 'other', reminders: const []),
          ],
        ),
        now: now,
        events: [
          for (final item in ['t', 'other']) ItemEvent('of $item', item: item, at: now, change: created),
        ],
      );
    database.save(
      Saved(
        entries: [task(id: 'other', reminders: const [])],
      ),
      now: now,
    );
    expect(rows('SELECT id FROM item_events'), [
      {'id': 'of other'},
    ]);
  });

  test('DAT-005: a removed reminder or tag goes after 30 days, unless something still names it', () {
    TimedReminder reminder(String id) => TimedReminder.relative(id, -30, updatedAt: now);
    final database = open()
      ..save(
        Saved(
          entries: [
            task(runs: [run], reminders: [reminder('r'), reminder('unused')]),
          ],
        ),
        now: now,
      );
    final bare = task(runs: [run], reminders: []);
    Saved without() => Saved(
      entries: [Entry(id: bare.id, title: bare.title, sortKey: bare.sortKey, runs: bare.runs, task: bare.task)],
    );
    List<Object?> left() => [
      for (final table in ['reminders', 'item_tags', 'tags']) rows('SELECT id FROM $table').length,
    ];
    database.save(without(), now: now);
    expect(left(), [2, 1, 1], reason: 'only marked');
    database.save(without(), now: now.add(const Duration(days: 30) - const Duration(milliseconds: 1)));
    expect(left(), [2, 1, 1]);
    database.save(without(), now: now.add(const Duration(days: 30)));
    expect(left(), [1, 0, 1], reason: 'a run names the first reminder, and the tag was never deleted');
    expect(rows('SELECT id FROM reminders').single['id'], 'r');
  });

  test('DAT-005: an erased item keeps only the reminders of its runs, at once', () {
    TimedReminder reminder(String id) => TimedReminder.relative(id, -30, updatedAt: now);
    final whole = task(runs: [run], reminders: [reminder('r'), reminder('unused')]);
    open()
      ..save(Saved(entries: [whole]), now: now)
      ..save(
        Saved(
          entries: [
            Entry(
              id: 't',
              title: '-',
              sortKey: 'V',
              runs: whole.runs,
              task: whole.task.copyWith(open: false, reminders: [reminder('r')]),
              deletedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
            ),
          ],
        ),
        now: now,
      );
    expect(rows('SELECT id FROM reminders').single['id'], 'r');
    expect(rows('SELECT id FROM item_tags'), isEmpty);
  });
}
