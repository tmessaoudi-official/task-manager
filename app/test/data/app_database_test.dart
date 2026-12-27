import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/data/app_database.dart';
import 'package:nagdone/domain/drain.dart';
import 'package:nagdone/domain/entry.dart';
import 'package:nagdone/domain/history.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/names.dart';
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
    tags: const ['g'],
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
        tags: const {'g': 'family'},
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
        colors: const {'q': ProjectColor.teal},
        settings: const {'day_start': '04:00', 'all_day_reminder_time': '08:00', 'from_the_future': 'x'},
      ),
      now: now,
    );
    final saved = open().load();
    final [first, note, done] = saved.entries;
    expect(
      [first.title, first.body, first.priority, first.estimate, first.projectId, first.sortKey, ...first.tags],
      ['call mum', 'her new number', 1, 20, 'p', 'V', 'g'],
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
    expect(saved.colors, {'q': ProjectColor.teal});
    expect(saved.tags, {'g': 'family'});
    expect(saved.settings, {'day_start': '04:00', 'all_day_reminder_time': '08:00', 'from_the_future': 'x'});
    expect(saved.allDayChanged, now);
  });

  test('DAT-002: a removed reminder stays as a deleted row, because its history refers to it', () {
    final database = open()
      ..save(
        Saved(
          tags: const {'g': 'family'},
          entries: [
            task(runs: [run]),
          ],
        ),
        now: now,
      );
    final ended = run.copyWith(outcome: RunOutcome.moved, endedAt: now);
    database.save(
      Saved(
        tags: const {'g': 'family'},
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
        tags: const {'g': 'family'},
        entries: [
          task(runs: [run]),
        ],
      ),
      now: now,
    );
    expect(rows('SELECT deleted_at FROM reminders').single['deleted_at'], isNull, reason: 'Undo brings it back');
  });

  test('TSK-006, DAT-002: a tag is tied to an item once; renamed it stays the same row, deleted it is only marked', () {
    Entry tagged(String id, {bool still = true}) => Entry(
      id: id,
      title: id,
      sortKey: id,
      tags: [if (still) 'g'],
      task: RemindedTask(updatedAt: now),
    );
    final database = open();
    for (final name in ['été', 'été', 'hiver']) {
      database.save(
        Saved(tags: {'g': name}, entries: [tagged('a'), tagged('b')]),
        now: now,
      );
    }
    expect(rows('SELECT id, name FROM tags').single.values, ['g', 'hiver']);
    expect(rows('SELECT * FROM item_tags'), hasLength(2));
    database.save(Saved(entries: [tagged('a', still: false), tagged('b', still: false)]), now: now);
    expect(rows('SELECT deleted_at FROM tags').single['deleted_at'], now.millisecondsSinceEpoch);
    expect(open().load().tags, isEmpty);
    database.save(
      Saved(tags: const {'h': 'HIVER'}, entries: [tagged('a', still: false)]),
      now: now,
    );
    expect(open().load().tags, {'h': 'HIVER'}, reason: 'the name is free again');
  });

  test('TSK-005, DAT-005: a deleted project stays as a marked row while an item in Trash still names it', () {
    Saved state({bool inTrash = true}) => Saved(
      tags: const {'g': 'family'},
      entries: [if (inTrash) task(project: 'p').copyWith(deletedAt: (now,))],
    );
    final database = open()
      ..save(
        Saved(
          projects: const {'p': 'house'},
          tags: const {'g': 'family'},
          entries: [task(project: 'p')],
        ),
        now: now,
      )
      ..save(state(), now: now);
    expect(rows('SELECT deleted_at FROM projects').single['deleted_at'], now.millisecondsSinceEpoch);
    expect(open().load().projects, isEmpty);
    final later = now.add(const Duration(days: 30));
    database.save(state(), now: later);
    expect(rows('SELECT id FROM projects'), hasLength(1));
    database.save(state(inTrash: false), now: later);
    expect(rows('SELECT id FROM projects'), isEmpty);
  });

  test('UIX-010: an undone capture leaves no row', () {
    final database = open()
      ..save(
        Saved(
          tags: const {'g': 'family'},
          entries: [
            task(runs: [run], project: 'p'),
          ],
          projects: const {'p': 'house'},
        ),
        now: now,
      );
    database.save(const Saved(), now: now, withdrawn: ['p', 'g']);
    for (final table in ['items', 'reminders', 'reminder_runs', 'item_tags', 'projects', 'tags']) {
      expect(rows('SELECT * FROM $table'), isEmpty, reason: table);
    }
    expect(rows('PRAGMA foreign_key_check'), isEmpty);
  });

  test('REM-011: an action is stored with its effect, or neither is', () {
    final database = open(), action = InboxAction.done('a', at: now, item: 't', run: 'u');
    database.save(
      Saved(tags: const {'g': 'family'}, entries: [task()]),
      now: now,
      actions: [action],
    );
    expect(database.applied(['a', 'b']), {'a'});
    final second = InboxAction.done('b', at: now, item: 't', run: 'u');
    expect(
      () => database.save(
        Saved(
          tags: const {'g': 'family'},
          entries: [task(title: ' ')],
        ),
        now: now,
        actions: [second],
      ),
      throwsA(isA<StorageFailure>()),
    );
    expect(database.applied(['a', 'b']), {'a'});
    expect(database.load().entries.single.title, 'call mum');
    database.save(
      Saved(
        tags: const {'g': 'family'},
        entries: [task(title: 'call dad')],
      ),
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
          tags: const {'g': 'family'},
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
        tags: const {'g': 'family'},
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
          tags: const {'g': 'family'},
          entries: [
            task(runs: [run], reminders: [reminder('r'), reminder('unused')]),
          ],
        ),
        now: now,
      );
    final bare = task(runs: [run], reminders: []);
    Saved without() => Saved(
      tags: const {'g': 'family'},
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
      ..save(
        Saved(tags: const {'g': 'family'}, entries: [whole]),
        now: now,
      )
      ..save(
        Saved(
          tags: const {'g': 'family'},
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

  test('DAT-005: the words of what is deleted forever are in no file any more, the search index included', () {
    Entry named(int i, String title) => Entry(
      id: '$i',
      title: title,
      body: title,
      sortKey: 'V$i',
      task: RemindedTask(updatedAt: now),
    );
    final others = [for (var i = 0; i < 40; i++) named(i, 'word$i')];
    bool inFiles(String word) => folder.listSync().whereType<File>().any(
      (file) => String.fromCharCodes(file.readAsBytesSync()).toLowerCase().contains(word),
    );
    final database = open()..save(Saved(entries: [...others, named(50, 'Xylophone'), named(51, 'Quagmire')]), now: now);
    expect([inFiles('xylophone'), inFiles('quagmire')], [true, true]);
    database.save(Saved(entries: [...others, named(51, 'Quagmire')]), now: now);
    // The index leaves out letters that a word shares with the word before it.
    expect([inFiles('ylophone'), inFiles('quagmire')], [false, true]);
    final erased = Entry(
      id: '51',
      title: '-',
      sortKey: 'V',
      task: RemindedTask(updatedAt: now, open: false),
      deletedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
    database.save(Saved(entries: [...others, erased]), now: now);
    expect(inFiles('uagmire'), isFalse);
    expect(rows("SELECT * FROM items_fts WHERE items_fts MATCH 'word3'"), hasLength(1));
  });

  test('DAT-005: words that version 0.2.0 left in the file go when this version opens it', () {
    open().close();
    // As 0.2.0 kept its file: nothing overwritten, a body saved letter by letter.
    final old = sqlite3.open(path)
      ..execute('PRAGMA secure_delete = OFF')
      ..execute("INSERT INTO items_fts (items_fts, rank) VALUES ('secure-delete', 0)")
      ..execute(
        "INSERT INTO items (id, kind, title, sort_key, created_at, updated_at) VALUES ('o', 'task', 'Zahnarztbesuch', 'V', 1, 1)",
      );
    const body = 'mit der Karte und dem Heft hingehen, danach zur Apotheke';
    for (var i = 1; i <= body.length; i++) {
      old.execute('UPDATE items SET body = ? WHERE id = ?', [body.substring(0, i), 'o']);
    }
    old
      ..execute("DELETE FROM items WHERE id = 'o'")
      ..close();
    bool inFile(String word) => folder.listSync().whereType<File>().any(
      (file) => String.fromCharCodes(file.readAsBytesSync()).toLowerCase().contains(word),
    );
    expect(inFile('zahnarzt'), isTrue, reason: 'otherwise this proves nothing');
    open();
    expect([inFile('zahnarzt'), inFile('apotheke')], [false, false]);
    expect(rows("SELECT v FROM items_fts_config WHERE k = 'secure-delete'").single['v'], 1);
  });

  test('DAT-005: a clean-up that could not finish is done at the next opening', () {
    Saved saved(String? title) => Saved(
      entries: [
        task(id: 'k', reminders: const []),
        if (title != null) task(title: title, reminders: const []),
      ],
      tags: const {'g': 'family'},
    );
    int mark() => rows("SELECT v FROM items_fts_config WHERE k = 'secure-delete'").single['v']! as int;
    final database = open()..save(saved('Zahnarztbesuch'), now: now);
    expect(mark(), 1);
    // Somebody reads the file, so that the log cannot be emptied.
    final reader = sqlite3.open(path)
      ..execute('BEGIN')
      ..select('SELECT * FROM items');
    database.save(saved(null), now: now);
    expect(mark(), 0);
    reader.close();
    database.close();
    open();
    expect(mark(), 1);
    expect(
      folder.listSync().whereType<File>().any(
        (file) => String.fromCharCodes(file.readAsBytesSync()).contains('ahnarzt'),
      ),
      isFalse,
    );
  });
}
