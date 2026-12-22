// SPK-006: one simulated device, from its Phase 1 life (plain SQLite) to its synced life.
import 'dart:convert';
import 'dart:io';

import 'package:powersync/powersync.dart';
import 'package:sqlite3/sqlite3.dart' as raw;
import 'package:sqlite_async/sqlite_async.dart';
import 'package:uuid/uuid.dart';

import 'common.dart';

const _uuid = Uuid();
String id7() => _uuid.v7();

/// Parents in tables that are NOT registered for sync in this experiment. Both devices hold them
/// with the same ids, because items, reminders and item_tags refer to them.
class Parents {
  final project = id7();
  final moment = id7();
  final tags = [for (var i = 0; i < 40; i++) id7()];
}

class Seed {
  final items = <String>[];
  final reminders = <String>[];
  final itemTags = <String>[];
  Map<String, List<String>> get byTable => {
    'items': items,
    'reminders': reminders,
    'item_tags': itemTags,
  };
}

const t0 = 1797000000000; // an instant in December 2026

void seedParents(raw.Database db, Parents p) {
  db.execute(
    'INSERT INTO projects (id, name, sort_key, created_at, updated_at) VALUES (?, ?, ?, ?, ?)',
    [p.project, 'Maison', 'a0', t0, t0],
  );
  for (final (i, tag) in p.tags.indexed) {
    db.execute(
      'INSERT INTO tags (id, name, created_at, updated_at) VALUES (?, ?, ?, ?)',
      [tag, 'tag$i', t0, t0],
    );
  }
  db.execute(
    'INSERT INTO moments (id, label, kind, device_address, device_name, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
    [
      p.moment,
      'voiture',
      'bt_connect',
      '00:00:00:00:00:00',
      'Test device',
      t0,
      t0,
    ],
  );
}

/// The rows of a Phase 1 user: every shape the CHECK constraints distinguish.
Seed seedRows(raw.Database db, Parents p, {int extra = 0}) {
  final s = Seed();
  void item(Map<String, Object?> v) {
    final id = id7();
    s.items.add(id);
    final row = {
      'id': id,
      'sort_key': 'a${s.items.length}',
      'created_at': t0,
      'updated_at': t0,
      ...v,
    };
    db.execute(
      'INSERT INTO items (${row.keys.join(', ')}) VALUES (${List.filled(row.length, '?').join(', ')})',
      row.values.toList(),
    );
  }

  void reminder(Map<String, Object?> v) {
    final id = id7();
    s.reminders.add(id);
    final row = {'id': id, 'created_at': t0, 'updated_at': t0, ...v};
    db.execute(
      'INSERT INTO reminders (${row.keys.join(', ')}) VALUES (${List.filled(row.length, '?').join(', ')})',
      row.values.toList(),
    );
  }

  void tag(String item, String tag, {int? deletedAt}) {
    final id = id7();
    s.itemTags.add(id);
    db.execute(
      'INSERT INTO item_tags (id, item_id, tag_id, created_at, deleted_at) VALUES (?, ?, ?, ?, ?)',
      [id, item, tag, t0, deletedAt],
    );
  }

  db.execute('BEGIN');
  item({
    'kind': 'task',
    'title': 'Appeler le vétérinaire',
    'body': 'Numéro sur le frigo',
    'project_id': p.project,
  });
  item({
    'kind': 'task',
    'title': 'Sous-tâche',
    'parent_id': s.items[0],
    'project_id': p.project,
  });
  item({
    'kind': 'task',
    'title': 'All day',
    'due_kind': 'date',
    'due_date': '2027-01-05',
  });
  item({
    'kind': 'task',
    'title': 'Timed',
    'due_kind': 'datetime',
    'due_date': '2027-01-05',
    'due_time': '09:00',
    'due_tz': 'Europe/Paris',
    'priority': 1,
    'est_min': 25,
  });
  item({
    'kind': 'task',
    'title': 'Weekly',
    'due_kind': 'date',
    'due_date': '2027-01-04',
    'rrule': 'FREQ=WEEKLY',
    'rrule_mode': 'fixed',
    'rrule_anchor': '2027-01-04',
    'occurrence_key': '2027-01-04',
  });
  item({
    'kind': 'task',
    'title': 'Finished',
    'status': 'done',
    'completed_at': t0 + 5,
  });
  item({
    'kind': 'note',
    'title': 'Note épinglée',
    'body': '# Titre\n"quotes" \\ back\u{1F600}\n- [ ] ligne',
    'pinned': 1,
  });
  item({'kind': 'note', 'title': 'Archived note', 'status': 'archived'});
  item({'kind': 'task', 'title': 'In the trash', 'deleted_at': t0 + 9});
  item({
    'kind': 'task',
    'title': '12345',
    'body': '0012',
  }); // text that looks like a number
  reminder({
    'item_id': s.items[0],
    'kind': 'absolute',
    'at_date': '2027-01-02',
    'at_time': '08:30',
  });
  reminder({
    'item_id': s.items[3],
    'kind': 'relative',
    'offset_min': -15,
    'nag_level': 'nag',
  });
  reminder({'item_id': s.items[3], 'kind': 'relative', 'offset_min': 0});
  reminder({
    'item_id': s.items[0],
    'kind': 'moment',
    'moment_id': p.moment,
    'once': 1,
  });
  reminder({
    'item_id': s.items[6],
    'kind': 'absolute',
    'at_date': '2027-01-03',
    'at_time': '10:00',
    'deleted_at': t0 + 3,
  });
  tag(s.items[0], p.tags[0]);
  tag(s.items[0], p.tags[1]);
  tag(s.items[3], p.tags[0]);
  tag(
    s.items[6],
    p.tags[2],
    deletedAt: t0 + 4,
  ); // removed, then added again: the partial index allows it
  tag(s.items[6], p.tags[2]);
  for (var i = 0; i < extra; i++) {
    item({
      'kind': 'task',
      'title': 'Bulk task $i',
      'body': 'Body text of bulk task number $i, a sentence long.',
    });
    if (i.isEven) {
      reminder({
        'item_id': s.items.last,
        'kind': 'absolute',
        'at_date': '2027-02-01',
        'at_time': '08:00',
      });
      tag(s.items.last, p.tags[i % p.tags.length]);
    }
  }
  db.execute('COMMIT');
  return s;
}

/// The four ways tried to make the rows of Phase 1 reach the server.
enum Backfill {
  none,

  /// Re-write without changing anything.
  noopUpdate,

  /// Re-write one column.
  touchUpdate,

  /// Delete and insert every row in one statement.
  replaceRows,

  /// Leave the rows alone and queue one PUT per row.
  queuePuts,
}

Future<void> runBackfill(SqliteWriteContext tx, Backfill how) async {
  for (final t in syncedTables) {
    final hasUpdatedAt = t != 'item_tags';
    switch (how) {
      case Backfill.none:
        break;
      case Backfill.noopUpdate:
        await tx.execute('UPDATE $t SET created_at = created_at');
      case Backfill.touchUpdate:
        final c = hasUpdatedAt ? 'updated_at' : 'created_at';
        await tx.execute('UPDATE $t SET $c = $c + 1');
      case Backfill.replaceRows:
        await tx.execute('INSERT OR REPLACE INTO $t SELECT * FROM $t');
      case Backfill.queuePuts:
        final columns = await tx.getAll(
          'SELECT name FROM pragma_table_info(?) WHERE name <> ?',
          [t, 'id'],
        );
        final pairs = [
          for (final c in columns) "'${c['name']}', \"${c['name']}\"",
        ].join(', ');
        await tx.execute(
          "INSERT INTO powersync_crud (op, id, type, data) SELECT 'PUT', id, '$t', json_object($pairs) FROM $t",
        );
    }
  }
}

class Device {
  Device._(this.name, this.path, this.user, this.db)
    : connector = LocalConnector(user);
  final String name;
  final String path;
  final String user;
  final PowerSyncDatabase db;
  final LocalConnector connector;
  int migrationMs = 0;

  static String freshFile(
    String dir,
    String name,
    String schemaFile,
    void Function(raw.Database) seed,
  ) {
    final path = '$dir/$name.db';
    createPhase1Database(path, schemaFile);
    final db = openPhase1(path);
    seed(db);
    db.close();
    return path;
  }

  /// Hands an existing Phase 1 file over: registers the raw tables, then triggers and back-fill in one transaction.
  static Future<Device> adopt(
    String name,
    String path,
    String user, {
    Backfill backfill = Backfill.none,
    bool foreignKeys = true,
    bool replaceItemTags = false,
  }) async {
    final db = await openPowerSync(
      path,
      foreignKeys: foreignKeys,
      replaceItemTags: replaceItemTags,
    );
    final d = Device._(name, path, user, db);
    final watch = Stopwatch()..start();
    await db.writeTransaction((tx) async {
      await installCrudTriggers(tx);
      await runBackfill(tx, backfill);
    });
    d.migrationMs = watch.elapsedMilliseconds;
    return d;
  }

  Future<void> connect() =>
      db.connect(connector: connector, options: fastOptions);

  Future<int> scalar(String sql, [List<Object?> args = const []]) async =>
      (await db.get(sql, args)).values.first as int;

  Future<int> queued() => scalar('SELECT count(*) FROM ps_crud');

  Future<Map<String, int>> queuedByOp() async => {
    for (final r in await db.getAll(
      "SELECT data ->> 'op' AS op, data ->> 'type' AS type, count(*) AS n FROM ps_crud GROUP BY 1, 2 ORDER BY 1, 2",
    ))
      '${r['op']} ${r['type']}': r['n'] as int,
  };

  Future<Map<String, Object?>?> row(String table, String id) async {
    final r = await db.getOptional('SELECT * FROM $table WHERE id = ?', [id]);
    return r == null ? null : Map.of(r);
  }

  Future<int> present(String table, List<String> ids) => scalar(
    'SELECT count(*) FROM $table WHERE id IN (SELECT value FROM json_each(?))',
    [jsonEncode(ids)],
  );

  /// 'ok' or the error: compares the full-text index with the items table.
  Future<String> ftsIntegrity() async {
    try {
      await db.execute(
        "INSERT INTO items_fts (items_fts, rank) VALUES ('integrity-check', 1)",
      );
      return 'ok';
    } catch (e) {
      return '$e'.split('\n').first;
    }
  }

  Future<int> search(String text) =>
      scalar('SELECT count(*) FROM items_fts WHERE items_fts MATCH ?', [text]);

  Future<int> brokenForeignKeys() async =>
      (await db.getAll('PRAGMA foreign_key_check')).length;

  Future<void> close() async {
    await db.close();
  }
}

void deleteFile(String path) {
  final f = File(path);
  if (f.existsSync()) f.deleteSync();
}
