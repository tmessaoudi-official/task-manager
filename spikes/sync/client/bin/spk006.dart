// SPK-006 experiment runner. Needs the compose services and bin/upload_endpoint.dart running.
// Run: dart run bin/spk006.dart <work directory> <schema.sql> [scenario ...]
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' as pg;
import 'package:spk006_client/common.dart';
import 'package:spk006_client/device.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

late final String dir;
late final String schemaFile;
late final pg.Connection server;

void say(String s) => print(s);
void measure(String what, Object? value) => print('  MEASURE $what = $value');

Future<int> serverCount(String table, String user, List<String> ids) async {
  final r = await server.execute(
    r'SELECT count(*)::int FROM ' +
        table +
        r' WHERE owner_id = $1 AND id = ANY($2)',
    parameters: [user, pg.TypedValue(pg.Type.textArray, ids)],
  );
  return r.first.first as int;
}

Future<Map<String, Object?>?> serverRow(String table, String id) async {
  final r = await server.execute(
    'SELECT * FROM $table WHERE id = \$1',
    parameters: [id],
  );
  return r.isEmpty ? null : (r.first.toColumnMap()..remove('owner_id'));
}

Future<String> perTable(
  Seed s,
  Future<int> Function(String table, List<String> ids) count,
) async {
  final out = <String>[];
  for (final e in s.byTable.entries) {
    out.add('${e.key} ${await count(e.key, e.value)}/${e.value.length}');
  }
  return out.join(', ');
}

/// Number of rows whose local and server copies differ in any column of the client table.
Future<int> differences(Device d, Seed s) async {
  var different = 0;
  for (final e in s.byTable.entries) {
    for (final id in e.value) {
      final a = await d.row(e.key, id);
      final b = await serverRow(e.key, id);
      if (a == null || b == null || a.keys.any((k) => a[k] != b[k]))
        different++;
    }
  }
  return different;
}

String user(String s) => 'spk-$s-${DateTime.now().millisecondsSinceEpoch}';

String newFile(String name, Parents p, [void Function(raw.Database)? more]) =>
    Device.freshFile(dir, name, schemaFile, (db) {
      seedParents(db, p);
      more?.call(db);
    });

Seed newRowsAfter(Parents p, Seed before) {
  final s = Seed();
  s.items.addAll([id7(), id7()]);
  s.reminders.add(id7());
  s.itemTags.add(id7());
  return s;
}

Future<void> writeAfter(
  Device d,
  Parents p,
  Seed s, {
  String? itemId,
}) => d.db.writeTransaction((tx) async {
  for (final id in s.items) {
    await tx.execute(
      "INSERT INTO items (id, kind, title, sort_key, created_at, updated_at) VALUES (?, 'task', 'Written after', 'b', ?, ?)",
      [id, t0 + 100, t0 + 100],
    );
  }
  await tx.execute(
    "INSERT INTO reminders (id, item_id, kind, at_date, at_time, created_at, updated_at) VALUES (?, ?, 'absolute', '2027-03-01', '07:00', ?, ?)",
    [s.reminders[0], itemId ?? s.items[0], t0 + 100, t0 + 100],
  );
  await tx.execute(
    'INSERT INTO item_tags (id, item_id, tag_id, created_at) VALUES (?, ?, ?, ?)',
    [s.itemTags[0], itemId ?? s.items[0], p.tags[5], t0 + 100],
  );
});

// ---------------------------------------------------------------------------

/// Question 1: rows written before registration, nothing else done.
Future<void> noExtraStep() async {
  say('\n== S1 no extra step');
  final p = Parents();
  late Seed before;
  final path = newFile('s1', p, (db) => before = seedRows(db, p));
  final u = user('s1');
  final d = await Device.adopt('A', path, u);
  measure('upload queue right after registration', await d.queued());
  await d.connect();
  await d.db.waitForFirstSync().timeout(const Duration(seconds: 30));
  final after = newRowsAfter(p, before);
  await writeAfter(d, p, after);
  final ms = await waitUntil(
    () async =>
        await serverCount('items', u, after.items) == 2 &&
        await serverCount('reminders', u, after.reminders) == 1 &&
        await serverCount('item_tags', u, after.itemTags) == 1,
  );
  measure(
    'rows written after registration on the server (ms to arrive: $ms)',
    await perTable(after, (t, ids) => serverCount(t, u, ids)),
  );
  await Future<void>.delayed(const Duration(seconds: 5));
  await d.db.disconnect();
  await d.connect();
  await Future<void>.delayed(const Duration(seconds: 5));
  measure(
    'rows written BEFORE registration on the server, 10 s and one reconnect later',
    await perTable(before, (t, ids) => serverCount(t, u, ids)),
  );
  measure(
    'rows written before registration still on the device',
    await perTable(before, d.present),
  );

  say(
    '  -- then the user edits one such row, soft-deletes a second and removes a tag',
  );
  final edited = before.items[2],
      deleted = before.items[7],
      tag = before.itemTags[2];
  await d.db.writeTransaction((tx) async {
    await tx.execute(
      "UPDATE items SET title = 'Edited after sync', updated_at = ? WHERE id = ?",
      [t0 + 200, edited],
    );
    await tx.execute(
      'UPDATE items SET deleted_at = ?, updated_at = ? WHERE id = ?',
      [t0 + 200, t0 + 200, deleted],
    );
    await tx.execute('UPDATE item_tags SET deleted_at = ? WHERE id = ?', [
      t0 + 200,
      tag,
    ]);
  });
  measure('queue', await d.queuedByOp());
  await waitUntil(() async => await d.queued() == 0);
  final gone = await waitUntil(
    () async => await d.present('items', [edited, deleted]) == 0,
    seconds: 15,
  );
  measure('the edited row on the server', await serverRow('items', edited));
  measure('the edited row on the device', await d.row('items', edited));
  measure(
    'the two edited items left on the device (0 = the sync removed them; ms: $gone)',
    await d.present('items', [edited, deleted]),
  );
  measure(
    'the edited item_tags row left on the device',
    await d.present('item_tags', [tag]),
  );
  measure(
    'untouched earlier items left on the device',
    await d.present(
      'items',
      before.items.where((i) => i != edited && i != deleted).toList(),
    ),
  );
  measure('download error', d.db.currentStatus.downloadError);
  measure('foreign_key_check rows', await d.brokenForeignKeys());
  await d.close();
}

/// Same as the edit above, on an item other rows refer to.
Future<void> editParentWithoutBackfill() async {
  say(
    '\n== S1b no extra step, then the user edits an item that has reminders, tags and a sub-task',
  );
  final p = Parents();
  late Seed before;
  final path = newFile('s1b', p, (db) => before = seedRows(db, p));
  final d = await Device.adopt('A', path, user('s1b'));
  await d.connect();
  await d.db.waitForFirstSync().timeout(const Duration(seconds: 30));
  await d.db.execute("UPDATE items SET title = 'Parent edited' WHERE id = ?", [
    before.items[0],
  ]);
  await Future<void>.delayed(const Duration(seconds: 8));
  measure('queue', await d.queued());
  measure(
    'row on the device',
    (await d.row('items', before.items[0]))?['title'],
  );
  measure('download error', d.db.currentStatus.downloadError);
  measure('foreign_key_check rows', await d.brokenForeignKeys());
  await d.close();
}

/// Question 2: the same after a re-write, in four forms.
Future<void> backfills() async {
  for (final how in Backfill.values.skip(1)) {
    say('\n== S2 back-fill: ${how.name}');
    final p = Parents();
    late Seed before;
    final path = newFile('s2_${how.name}', p, (db) => before = seedRows(db, p));
    final u = user('s2-${how.name}');
    final checksum = _contents(path);
    final d = await Device.adopt('A', path, u, backfill: how);
    measure('queue after the step', await d.queuedByOp());
    final afterStep = _contents(path);
    measure(
      'rows of the three tables changed by the step (content or rowid)',
      checksum.entries.where((e) => afterStep[e.key] != e.value).length,
    );
    await d.connect();
    final drained = await waitUntil(
      () async => await d.queued() == 0,
      seconds: 20,
    );
    await d.db.waitForFirstSync().timeout(
      const Duration(seconds: 30),
      onTimeout: () {},
    );
    await Future<void>.delayed(const Duration(seconds: 5));
    measure('queue empty after ms', drained);
    measure(
      'rows written before registration on the server',
      await perTable(before, (t, ids) => serverCount(t, u, ids)),
    );
    measure('rows still on the device', await perTable(before, d.present));
    measure(
      'rows whose device and server copies differ',
      await differences(d, before),
    );
    measure('full-text index integrity', await d.ftsIntegrity());
    measure('foreign_key_check rows', await d.brokenForeignKeys());
    measure('upload error', d.db.currentStatus.uploadError);
    measure('download error', d.db.currentStatus.downloadError);
    await d.close();
  }
}

Map<String, String> _contents(String path) {
  final db = raw.sqlite3.open(path, mode: raw.OpenMode.readOnly);
  try {
    return {
      for (final t in syncedTables)
        for (final r in db.select('SELECT rowid AS _rowid, * FROM $t'))
          '$t/${r['id']}': jsonEncode(r.values),
    };
  } finally {
    db.close();
  }
}

/// The step is one transaction: a failure in it leaves the Phase 1 file as it was.
Future<void> interrupted() async {
  say('\n== S2b the step fails half-way');
  final p = Parents();
  final path = newFile('s2b', p, (db) => seedRows(db, p));
  final db = await openPowerSync(path);
  try {
    await db.writeTransaction((tx) async {
      await installCrudTriggers(tx);
      await runBackfill(tx, Backfill.queuePuts);
      throw StateError('simulated failure');
    });
  } on StateError catch (e) {
    measure('thrown', e.message);
  }
  measure(
    'triggers left',
    (await db.get(
      "SELECT count(*) FROM sqlite_master WHERE name LIKE 'spk_%'",
    )).values.first,
  );
  measure(
    'queue left',
    (await db.get('SELECT count(*) FROM ps_crud')).values.first,
  );
  await db.close();
}

/// Question 3 and 4: two devices, both directions.
Future<void> twoDevices() async {
  say('\n== S3 two devices');
  final p = Parents();
  late Seed s;
  final u = user('s3');
  final a = await Device.adopt(
    'A',
    newFile('s3_a', p, (db) => s = seedRows(db, p)),
    u,
    backfill: Backfill.queuePuts,
  );
  final pathB = newFile('s3_b', p);
  final objectsBefore = schemaObjects(pathB);
  final b = await Device.adopt('B', pathB, u, backfill: Backfill.queuePuts);
  await a.connect();
  await b.connect();
  final total = s.items.length + s.reminders.length + s.itemTags.length;
  final ms = await waitUntil(
    () async =>
        await b.present('items', s.items) +
            await b.present('reminders', s.reminders) +
            await b.present('item_tags', s.itemTags) ==
        total,
  );
  measure('A -> server -> B, ms', ms);
  measure('rows of A on B', await perTable(s, b.present));
  measure('rows whose B and server copies differ', await differences(b, s));
  measure(
    'B queue after the download (0 = downloads are not uploaded again)',
    await b.queued(),
  );
  measure('B PRAGMA foreign_keys', await b.scalar('PRAGMA foreign_keys'));
  measure('B foreign_key_check rows', await b.brokenForeignKeys());
  measure('B full-text index integrity', await b.ftsIntegrity());
  measure(
    'B search "veterinaire" (no accent typed)',
    await b.search('veterinaire'),
  );
  measure('B search "bulk OR epinglee"', await b.search('bulk OR epinglee'));

  say('  -- updates and soft deletes, B -> A');
  await b.db.writeTransaction((tx) async {
    await tx.execute(
      "UPDATE items SET title = 'Rappeler le plombier', updated_at = ? WHERE id = ?",
      [t0 + 300, s.items[0]],
    );
    await tx.execute(
      'UPDATE items SET deleted_at = ?, updated_at = ? WHERE id = ?',
      [t0 + 300, t0 + 300, s.items[2]],
    );
    await tx.execute('UPDATE item_tags SET deleted_at = ? WHERE id = ?', [
      t0 + 300,
      s.itemTags[0],
    ]);
    await tx.execute(
      'UPDATE reminders SET enabled = 0, updated_at = ? WHERE id = ?',
      [t0 + 300, s.reminders[1]],
    );
  });
  measure('B queue', await b.queuedByOp());
  final back = await waitUntil(
    () async =>
        (await a.row('items', s.items[0]))?['title'] ==
            'Rappeler le plombier' &&
        (await a.row('items', s.items[2]))?['deleted_at'] == t0 + 300 &&
        (await a.row('item_tags', s.itemTags[0]))?['deleted_at'] == t0 + 300 &&
        (await a.row('reminders', s.reminders[1]))?['enabled'] == 0,
  );
  measure(
    'update of title, soft delete of an item and of a tag, change of a reminder on A, ms',
    back,
  );
  measure(
    'A search old title / new title',
    '${await a.search('veterinaire')} / ${await a.search('plombier')}',
  );
  measure('A full-text index integrity', await a.ftsIntegrity());

  say('  -- A -> B: restore from the trash, change a body');
  await a.db.writeTransaction((tx) async {
    await tx.execute(
      'UPDATE items SET deleted_at = NULL, updated_at = ? WHERE id = ?',
      [t0 + 400, s.items[2]],
    );
    await tx.execute(
      "UPDATE items SET body = 'Corps modifié', updated_at = ? WHERE id = ?",
      [t0 + 400, s.items[6]],
    );
  });
  final forth = await waitUntil(() async {
    final restored = await b.row('items', s.items[2]);
    return restored != null &&
        restored['deleted_at'] == null &&
        await b.search('modifie') == 1;
  });
  measure('restore and body change on B, ms', forth);

  say(
    '  -- the purge (a physical delete of an item and what hangs on it), A -> B',
  );
  await a.db.writeTransaction((tx) async {
    await tx.execute('DELETE FROM reminders WHERE item_id = ?', [s.items[3]]);
    await tx.execute('DELETE FROM item_tags WHERE item_id = ?', [s.items[3]]);
    await tx.execute('DELETE FROM items WHERE id = ?', [s.items[3]]);
  });
  final purged = await waitUntil(
    () async =>
        await b.present('items', [s.items[3]]) == 0 &&
        await b.present('reminders', [s.reminders[1], s.reminders[2]]) == 0,
  );
  measure('purged on B, ms', purged);
  measure('on the server', await serverRow('items', s.items[3]));
  measure('B search "Timed"', await b.search('timed'));

  say(
    '  -- a row that does not come from a client: written straight into Postgres',
  );
  final direct = id7();
  await _serverItem(u, direct, 'Written on the server');
  measure(
    'on A and B, ms',
    await waitUntil(
      () async =>
          await a.present('items', [direct]) +
              await b.present('items', [direct]) ==
          2,
    ),
  );
  measure(
    'A / B full-text index integrity',
    '${await a.ftsIntegrity()} / ${await b.ftsIntegrity()}',
  );
  measure(
    'A / B foreign_key_check rows',
    '${await a.brokenForeignKeys()} / ${await b.brokenForeignKeys()}',
  );
  measure('A / B queue', '${await a.queued()} / ${await b.queued()}');
  measure(
    'A / B errors',
    '${a.db.currentStatus.anyError} / ${b.db.currentStatus.anyError}',
  );
  measure(
    'A / B PRAGMA user_version',
    '${await a.scalar('PRAGMA user_version')} / ${await b.scalar('PRAGMA user_version')}',
  );

  say('  -- the constraints refuse a bad local write after all this');
  for (final (what, sql) in [
    (
      'CHECK',
      "INSERT INTO items (id, kind, title, sort_key, created_at, updated_at) VALUES ('x1', 'task', ' ', 'a', 1, 1)",
    ),
    (
      'foreign key',
      "INSERT INTO item_tags (id, item_id, tag_id, created_at) VALUES ('x2', 'nope', '${p.tags[0]}', 1)",
    ),
    (
      'partial unique index',
      "INSERT INTO item_tags (id, item_id, tag_id, created_at) SELECT 'x3', item_id, tag_id, 1 FROM item_tags WHERE id = '${s.itemTags[1]}'",
    ),
  ]) {
    try {
      await b.db.execute(sql);
      measure('$what on B', 'ACCEPTED');
    } catch (e) {
      measure('$what on B', _short(e));
    }
  }
  await a.close();
  await b.close();
  final objectsAfter = schemaObjects(pathB);
  measure(
    'objects of schema.sql changed or missing in the file of B',
    '${objectsBefore.entries.where((e) => objectsAfter[e.key] != e.value).length} of ${objectsBefore.length}',
  );

  say('  -- control: the integrity check does fail when a trigger is missing');
  final control = newFile('control', p);
  final cdb = openPhase1(control)..execute('DROP TRIGGER items_fts_insert');
  seedRows(cdb, p);
  try {
    cdb.execute(
      "INSERT INTO items_fts (items_fts, rank) VALUES ('integrity-check', 1)",
    );
    measure('control', 'NOT DETECTED');
  } catch (e) {
    measure('control', _short(e));
  }
  cdb.close();
}

String _short(Object? e) => '$e'.split('\n').first;

Future<void> _serverItem(String u, String id, String title) => server.execute(
  r"INSERT INTO items (id, owner_id, kind, title, body, status, priority, nag_level, sort_key, pinned, due_kind, source, created_at, updated_at) "
  r"VALUES ($1, $2, 'task', $3, '', 'open', 4, 'nudge', 'c', 0, 'none', 'app', 1, 1)",
  parameters: [id, u, title],
);

Future<void> _serverTag(
  pg.Session s,
  String u,
  String id,
  String item,
  String tag, {
  int? deletedAt,
}) => s.execute(
  r'INSERT INTO item_tags (id, owner_id, item_id, tag_id, created_at, deleted_at) VALUES ($1, $2, $3, $4, 1, $5)',
  parameters: [id, u, item, tag, deletedAt],
);

/// Runs [bad] on the server, then writes a good row, and reports whether the device still follows.
Future<void> _stuck(
  String title,
  Future<void> Function(String user, String item, Parents p) bad, {
  Future<void> Function(String user, String item, Parents p)? repair,
  Future<void> Function(Device d, String user, String item, Parents p)? look,
  bool foreignKeys = true,
  bool replaceItemTags = false,
}) async {
  say('\n== S4 $title');
  final p = Parents();
  final u = user('s4');
  final d = await Device.adopt(
    'B',
    newFile('s4', p),
    u,
    foreignKeys: foreignKeys,
    replaceItemTags: replaceItemTags,
  );
  await d.connect();
  await d.db.waitForFirstSync().timeout(const Duration(seconds: 30));
  final item = id7();
  await _serverItem(u, item, 'Good item');
  await waitUntil(() async => await d.present('items', [item]) == 1);
  final logStart = syncLog.length;
  await bad(u, item, p);
  await Future<void>.delayed(const Duration(seconds: 2));
  final later = id7();
  await _serverItem(u, later, 'Later good item');
  final ms = await waitUntil(
    () async => await d.present('items', [later]) == 1,
    seconds: 10,
  );
  measure('a later good row reaches the device, ms (null = sync is stuck)', ms);
  measure('download error', _short(d.db.currentStatus.downloadError));
  measure(
    'failed attempts logged',
    syncLog
        .skip(logStart)
        .where((l) => l.contains('constraint') || l.contains('Sync error'))
        .length,
  );
  if (look != null) await look(d, u, item, p);
  if (repair != null) {
    await repair(u, item, p);
    measure(
      'after repairing the row on the server, the later row arrives, ms',
      await waitUntil(
        () async => await d.present('items', [later]) == 1,
        seconds: 15,
      ),
    );
  }
  measure('foreign_key_check rows', await d.brokenForeignKeys());
  measure('full-text index integrity', await d.ftsIntegrity());
  await d.close();
}

Future<void> constraintsOnDownload() async {
  final badItem = id7();
  await _stuck(
    'CHECK: the server holds an item with a blank title',
    (u, item, p) => _serverItem(u, badItem, ' '),
    repair: (u, item, p) => server.execute(
      "UPDATE items SET title = 'Fixed' WHERE id = \$1",
      parameters: [badItem],
    ),
  );

  final orphan = id7();
  await _stuck(
    'foreign key: item_tags names a tag the device does not have',
    (u, item, p) => _serverTag(server, u, orphan, item, id7()),
    repair: (u, item, p) => server.execute(
      r'DELETE FROM item_tags WHERE id = $1',
      parameters: [orphan],
    ),
  );

  final orphan2 = id7();
  await _stuck(
    "the same with PowerSync's own default (foreign_keys off)",
    (u, item, p) => _serverTag(server, u, orphan2, item, id7()),
    foreignKeys: false,
    look: (d, u, item, p) async {
      measure('PRAGMA foreign_keys', await d.scalar('PRAGMA foreign_keys'));
      measure(
        'orphan row on the device',
        await d.present('item_tags', [orphan2]),
      );
    },
  );
}

/// Everything that differs between the device and the server for this user, in both directions.
/// Empty means equal. [names] gives readable names to ids.
Future<List<String>> compare(
  Device d,
  String u, [
  Map<String, String> names = const {},
]) async {
  final out = <String>[];
  for (final table in syncedTables) {
    final onServer = {
      for (final r in await server.execute(
        'SELECT * FROM $table WHERE owner_id = \$1',
        parameters: [u],
      ))
        r.toColumnMap()['id'] as String: r.toColumnMap()..remove('owner_id'),
    };
    final onDevice = {
      for (final r in await d.db.getAll('SELECT * FROM $table'))
        r['id'] as String: Map<String, Object?>.of(r),
    };
    for (final id in {...onServer.keys, ...onDevice.keys}) {
      final a = onDevice[id], b = onServer[id];
      final name = names[id] ?? '$table/$id';
      if (a == null) {
        out.add(
          '$name is ${b!['deleted_at'] == null ? 'live' : 'soft-deleted'} on the server and missing on the device',
        );
      } else if (b == null) {
        out.add('$name is on the device and not on the server');
      } else {
        final columns = [
          for (final k in a.keys)
            if (a[k] != b[k]) k,
        ];
        if (columns.isNotEmpty) {
          out.add('$name differs in ${columns.join(', ')}');
        }
      }
    }
  }
  return out;
}

/// Waits a little for the two sides to become equal, then reports.
Future<String> settled(
  Device d,
  String u, [
  Map<String, String> names = const {},
]) async {
  await waitUntil(() async => (await compare(d, u, names)).isEmpty, seconds: 5);
  final left = await compare(d, u, names);
  return left.isEmpty ? 'equal' : 'DIFFERENT: ${left.join('; ')}';
}

/// Two live rows for one item and tag on the server, then the server soft-deletes one of them.
/// "early" reaches the server first, "late" second. Varied: the put statement, which of the two ids sorts
/// first, whether the device sees them one after the other or in one server transaction, and which row stays.
Future<void> twoLiveRows() async {
  final summary = <String, List<String>>{};
  for (var run = 1; run <= 2; run++) {
    for (final replace in [false, true]) {
      for (final together in [false, true]) {
        for (final earlySortsFirst in [true, false]) {
          for (final keepsEarly in [true, false]) {
            final key =
                '${replace ? 'INSERT OR REPLACE put' : 'inferred put'}; '
                '${together ? 'both rows in one transaction' : 'one after the other'}; '
                'early id sorts ${earlySortsFirst ? 'first' : 'last'}; server keeps ${keepsEarly ? 'early' : 'late'}';
            say('\n== S4c two live rows, run $run: $key');
            final ids = [id7(), id7()]..sort();
            final early = earlySortsFirst ? ids[0] : ids[1];
            final late_ = earlySortsFirst ? ids[1] : ids[0];
            final names = {early: 'early', late_: 'late'};
            final p = Parents();
            final u = user('s4c');
            final d = await Device.adopt(
              'B',
              newFile('s4c', p),
              u,
              replaceItemTags: replace,
            );
            await d.connect();
            await d.db.waitForFirstSync().timeout(const Duration(seconds: 30));
            final item = id7();
            await _serverItem(u, item, 'Good item');
            await waitUntil(() async => await d.present('items', [item]) == 1);
            if (together) {
              await server.runTx((tx) async {
                await _serverTag(tx, u, early, item, p.tags[0]);
                await _serverTag(tx, u, late_, item, p.tags[0]);
              });
            } else {
              await _serverTag(server, u, early, item, p.tags[0]);
              await waitUntil(
                () async => await d.present('item_tags', [early]) == 1,
              );
              await _serverTag(server, u, late_, item, p.tags[0]);
            }
            final later = id7();
            await _serverItem(u, later, 'Later good item');
            final whileDouble = await waitUntil(
              () async => await d.present('items', [later]) == 1,
              seconds: 10,
            );
            measure(
              'while both are live: a later good row arrives, ms (null = stuck)',
              whileDouble,
            );
            final held = [
              for (final id in [early, late_])
                if (await d.present('item_tags', [id]) == 1) names[id],
            ];
            measure('while both are live: the device holds', held);

            final loser = keepsEarly ? late_ : early;
            final winner = keepsEarly ? early : late_;
            await server.execute(
              r'UPDATE item_tags SET deleted_at = 2 WHERE id = $1',
              parameters: [loser],
            );
            final afterwards = id7();
            await _serverItem(u, afterwards, 'Good item after the resolution');
            final resolved = await waitUntil(
              () async => await d.present('items', [afterwards]) == 1,
              seconds: 15,
            );
            measure(
              'after the server resolved it: a later good row arrives, ms (null = stuck)',
              resolved,
            );
            var state = await settled(d, u, names);
            measure('after the server resolved it: device and server', state);
            measure('download error', _short(d.db.currentStatus.downloadError));
            var outcome =
                '${whileDouble == null ? 'stuck' : 'runs'}, device holds $held -> '
                '${resolved == null ? 'STILL STUCK' : 'runs'}, ${state == 'equal' ? 'equal' : 'DIFFERENT'}';
            if (state != 'equal') {
              await d.db.disconnect();
              await d.connect();
              state = await settled(d, u, names);
              measure('after a reconnect: device and server', state);
              outcome +=
                  ' -> reconnect: ${state == 'equal' ? 'equal' : 'DIFFERENT'}';
            }
            if (state != 'equal') {
              await server.execute(
                'UPDATE item_tags SET created_at = created_at WHERE id = \$1',
                parameters: [winner],
              );
              state = await settled(d, u, names);
              measure(
                'after the server wrote the surviving row again, unchanged: device and server',
                state,
              );
              outcome +=
                  ' -> survivor written again: ${state == 'equal' ? 'equal' : 'DIFFERENT'}';
            }
            measure('foreign_key_check rows', await d.brokenForeignKeys());
            (summary[key] ??= []).add(outcome);
            await d.close();
          }
        }
      }
    }
  }
  say('\n== S4c summary');
  for (final e in summary.entries) {
    say('  ${e.key}');
    for (final o in e.value) {
      say('      $o');
    }
  }
}

/// Two devices add the same tag to the same item while offline. The endpoint resolves the clash in the
/// upload transaction, so the server never commits two live rows (a unique index in init.sql enforces it).
Future<void> resolvedOnUpload() async {
  final summary = <String>[];
  for (final (policy, replace) in [
    for (final replace in [false, true])
      for (final policy in [
        'resolve-old-soft',
        'resolve-new-soft',
        'resolve-old-drop',
        'resolve-new-drop',
      ])
        (policy, replace),
    ('refuse', true),
  ]) {
    for (final aSortsFirst in [true, false]) {
      final key =
          '$policy; ${replace ? 'INSERT OR REPLACE put' : 'inferred put'}; '
          'id of A, which uploads first, sorts ${aSortsFirst ? 'first' : 'last'}';
      say('\n== S4d same tag added on two offline devices: $key');
      final ids = [id7(), id7()]..sort();
      final idA = aSortsFirst ? ids[0] : ids[1];
      final idB = aSortsFirst ? ids[1] : ids[0];
      final names = {idA: 'row of A', idB: 'row of B'};
      final p = Parents();
      final u = user(policy);
      final a = await Device.adopt(
        'A',
        newFile('s4d_a', p),
        u,
        replaceItemTags: replace,
      );
      final b = await Device.adopt(
        'B',
        newFile('s4d_b', p),
        u,
        replaceItemTags: replace,
      );
      final item = id7();
      await _serverItem(u, item, 'Good item');
      for (final d in [a, b]) {
        await d.connect();
        await waitUntil(() async => await d.present('items', [item]) == 1);
        await d.db.disconnect();
      }
      for (final (d, id) in [(a, idA), (b, idB)]) {
        await d.db.execute(
          'INSERT INTO item_tags (id, item_id, tag_id, created_at) VALUES (?, ?, ?, ?)',
          [id, item, p.tags[0], t0],
        );
      }
      await a.connect();
      await waitUntil(
        () async => await serverCount('item_tags', u, [idA]) == 1,
      );
      await b.connect();
      final uploaded = await waitUntil(
        () async => await b.queued() == 0,
        seconds: 10,
      );
      measure('queue of B empty after ms (null = blocked)', uploaded);
      measure('upload error on B', _short(b.db.currentStatus.uploadError));
      final later = id7();
      await _serverItem(u, later, 'Later good item');
      final arrives = <int?>[];
      for (final d in [a, b]) {
        arrives.add(
          await waitUntil(
            () async => await d.present('items', [later]) == 1,
            seconds: 10,
          ),
        );
      }
      measure(
        'a later good row arrives on A / B, ms (null = stuck)',
        arrives.join(' / '),
      );
      final states = [await settled(a, u, names), await settled(b, u, names)];
      measure('A and server', states[0]);
      measure('B and server', states[1]);
      final live = await server.execute(
        r'SELECT id FROM item_tags WHERE owner_id = $1 AND deleted_at IS NULL',
        parameters: [u],
      );
      measure('live rows on the server', [for (final r in live) names[r[0]]]);
      measure('download error on A', _short(a.db.currentStatus.downloadError));
      measure('download error on B', _short(b.db.currentStatus.downloadError));
      measure('queue of A / B', '${await a.queued()} / ${await b.queued()}');
      String word(int i) =>
          '${arrives[i] == null ? 'STUCK' : 'runs'}, ${states[i] == 'equal' ? 'equal' : 'DIFFERENT'}';
      summary.add(
        '$key -> queue of B ${uploaded == null ? 'BLOCKED' : 'empty'}; A ${word(0)}; B ${word(1)}',
      );
      await a.close();
      await b.close();
    }
  }
  say('\n== S4d summary');
  for (final l in summary) {
    say('  $l');
  }
}

/// A purges an item for good while B is offline and edits the same item.
Future<void> editOfPurgedRow() async {
  for (final (what, name) in [
    ('ignores a PATCH for an unknown row (reference behaviour)', 'lenient'),
    ('answers an error to a PATCH for an unknown row', 'strict'),
    ('answers an error unless it remembers purging the row', 'remember'),
  ]) {
    say(
      '\n== S7 offline edit of a row that was purged on the server; the endpoint $what',
    );
    final p = Parents();
    late Seed s;
    final u = user('$name-purge');
    final a = await Device.adopt(
      'A',
      newFile('s7_a', p, (db) => s = seedRows(db, p)),
      u,
      backfill: Backfill.queuePuts,
    );
    final b = await Device.adopt('B', newFile('s7_b', p), u);
    await a.connect();
    await b.connect();
    await waitUntil(
      () async =>
          (await compare(b, u)).isEmpty &&
          await b.present('items', s.items) == s.items.length,
    );
    await b.db.disconnect();
    final target = s.items[2];
    await a.db.execute('DELETE FROM items WHERE id = ?', [target]);
    await waitUntil(() async => await serverRow('items', target) == null);
    // Two transactions on B: the edit of the purged item, then an unrelated edit behind it in the queue.
    await b.db.execute(
      "UPDATE items SET title = 'Edited offline' WHERE id = ?",
      [target],
    );
    await b.db.execute("UPDATE items SET title = 'Other edit' WHERE id = ?", [
      s.items[4],
    ]);
    await b.connect();
    final drained = await waitUntil(
      () async => await b.queued() == 0,
      seconds: 15,
    );
    measure('queue of B empty after ms (null = blocked)', drained);
    measure('queue of B', await b.queued());
    measure('upload error on B', _short(b.db.currentStatus.uploadError));
    final later = id7();
    await _serverItem(u, later, 'Later good item');
    measure(
      'a later good row arrives on B, ms (null = stuck)',
      await waitUntil(
        () async => await b.present('items', [later]) == 1,
        seconds: 10,
      ),
    );
    measure(
      'the purged item on B / on the server',
      '${(await b.row('items', target))?['title']} / ${(await serverRow('items', target))?['title']}',
    );
    measure(
      'the unrelated edit on the server',
      (await serverRow('items', s.items[4]))?['title'],
    );
    measure('B and server', await settled(b, u, {target: 'the purged item'}));
    measure('download error on B', _short(b.db.currentStatus.downloadError));
    await a.close();
    await b.close();
  }

  say(
    '\n== S7b the endpoint that remembers purged rows, and an edit of a row it has never had',
  );
  final p = Parents();
  late Seed before;
  final u = user('remember-unknown');
  final d = await Device.adopt(
    'A',
    newFile('s7b', p, (db) => before = seedRows(db, p)),
    u,
  );
  await d.connect();
  await d.db.waitForFirstSync().timeout(const Duration(seconds: 30));
  await d.db.execute("UPDATE items SET title = 'Edited' WHERE id = ?", [
    before.items[2],
  ]);
  await Future<void>.delayed(const Duration(seconds: 8));
  measure('queue', await d.queued());
  measure(
    'row on the device',
    (await d.row('items', before.items[2]))?['title'],
  );
  measure('upload error', _short(d.db.currentStatus.uploadError));
  await d.close();
}

/// The server state is always valid here (one live row per item and tag); only the way there differs.
Future<void> uniqueOrder() async {
  for (final replace in [false, true]) {
    for (final touchedAgain in [false, true]) {
      for (final newIsGreater in [true, false]) {
        final ids = [id7(), id7()]..sort();
        final oldId = newIsGreater ? ids[0] : ids[1];
        final newId = newIsGreater ? ids[1] : ids[0];
        await _stuck(
          'valid on the server: tag removed and added again${touchedAgain ? ', then the removed row changes once more' : ''}; '
          'new id sorts ${newIsGreater ? 'after' : 'before'} the old one; ${replace ? 'INSERT OR REPLACE put' : 'inferred put'}',
          (u, item, p) async {
            await _serverTag(server, u, oldId, item, p.tags[1]);
            await Future<void>.delayed(const Duration(seconds: 2));
            await server.runTx((tx) async {
              await tx.execute(
                r'UPDATE item_tags SET deleted_at = 5 WHERE id = $1',
                parameters: [oldId],
              );
              await _serverTag(tx, u, newId, item, p.tags[1]);
              if (touchedAgain) {
                await tx.execute(
                  r'UPDATE item_tags SET deleted_at = 6 WHERE id = $1',
                  parameters: [oldId],
                );
              }
            });
          },
          replaceItemTags: replace,
          look: (d, u, item, p) async {
            measure(
              'old row deleted_at',
              (await d.row('item_tags', oldId))?['deleted_at'],
            );
            measure(
              'new row on the device',
              await d.present('item_tags', [newId]),
            );
          },
        );
      }
    }
  }
}

/// Control for S1: the same edit when the endpoint refuses a PATCH for a row it does not have.
Future<void> strictEndpoint() async {
  say('\n== S1c the endpoint answers an error to a PATCH for an unknown row');
  final p = Parents();
  late Seed before;
  final u = user('strict');
  final d = await Device.adopt(
    'A',
    newFile('s1c', p, (db) => before = seedRows(db, p)),
    u,
  );
  await d.connect();
  await d.db.waitForFirstSync().timeout(const Duration(seconds: 30));
  await d.db.execute("UPDATE items SET title = 'Edited' WHERE id = ?", [
    before.items[2],
  ]);
  await Future<void>.delayed(const Duration(seconds: 8));
  measure('queue', await d.queued());
  measure(
    'row on the device',
    (await d.row('items', before.items[2]))?['title'],
  );
  measure('upload error', _short(d.db.currentStatus.uploadError));
  await d.close();
}

/// After registration the file needs the extension for every write.
Future<void> withoutExtension() async {
  say('\n== S5 the file after registration, opened without PowerSync');
  final p = Parents();
  final path = newFile('s5', p, (db) => seedRows(db, p));
  final d = await Device.adopt('A', path, user('s5'));
  await d.close();
  // The extension registers itself for the whole process, so a separate process opens the file.
  final code = '''
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
print('read', db.execute('SELECT count(*) FROM items').fetchone()[0])
try:
    db.execute("UPDATE items SET updated_at = updated_at + 1")
    print('write accepted')
except Exception as e:
    print('write refused:', e)
for (n,) in db.execute("SELECT name FROM sqlite_master WHERE name LIKE 'spk_%'").fetchall():
    db.execute('DROP TRIGGER ' + n)
db.execute("UPDATE items SET updated_at = updated_at + 1")
print('write accepted once the nine triggers are dropped')
print('integrity', db.execute('PRAGMA integrity_check').fetchone()[0])
db.rollback()
''';
  final r = await Process.run('python3', ['-I', '-c', code, path]);
  for (final l in const LineSplitter().convert('${r.stdout}${r.stderr}')) {
    measure('system SQLite', l);
  }
}

Future<void> scale() async {
  say('\n== S6 size: 10,000 more items, 5,000 reminders, 5,000 tags');
  final p = Parents();
  late Seed s;
  final u = user('s6');
  final path = newFile('s6_a', p, (db) => s = seedRows(db, p, extra: 10000));
  int size(String f) => File(f).lengthSync();
  measure('file before, bytes', size(path));
  final a = await Device.adopt('A', path, u, backfill: Backfill.queuePuts);
  measure('triggers and back-fill in one transaction, ms', a.migrationMs);
  measure('queue', await a.queued());
  await a.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
  measure('file with a full queue, bytes', size(path));
  final watch = Stopwatch()..start();
  await a.connect();
  await waitUntil(() async => await a.queued() == 0, seconds: 300);
  measure('upload finished, ms', watch.elapsedMilliseconds);
  measure(
    'on the server',
    await perTable(s, (t, ids) => serverCount(t, u, ids)),
  );
  final b = await Device.adopt('B', newFile('s6_b', p), u);
  final w2 = Stopwatch()..start();
  await b.connect();
  await waitUntil(
    () async => await b.present('item_tags', s.itemTags) == s.itemTags.length,
    seconds: 300,
  );
  measure('download to a second device finished, ms', w2.elapsedMilliseconds);
  measure('on the second device', await perTable(s, b.present));
  measure('second device full-text index integrity', await b.ftsIntegrity());
  await waitUntil(
    () async =>
        (a.db.currentStatus.lastSyncedAt != null) &&
        !a.db.currentStatus.downloading,
    seconds: 60,
  );
  await Future<void>.delayed(const Duration(seconds: 5));
  measure(
    'first device rows after its own rows came back',
    await perTable(s, a.present),
  );
  await a.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
  measure('first device file after the sync, bytes', size(path));
  await a.close();
  await b.close();
}

Future<void> main(List<String> args) async {
  dir = args[0];
  schemaFile = args[1];
  Directory(dir).createSync(recursive: true);
  server = await openServer();
  final all = {
    's1': noExtraStep,
    's1b': editParentWithoutBackfill,
    's1c': strictEndpoint,
    's2': backfills,
    's2b': interrupted,
    's3': twoDevices,
    's4': constraintsOnDownload,
    's4b': uniqueOrder,
    's4c': twoLiveRows,
    's4d': resolvedOnUpload,
    's5': withoutExtension,
    's6': scale,
    's7': editOfPurgedRow,
  };
  final wanted = args.length > 2 ? args.sublist(2) : all.keys.toList();
  for (final name in wanted) {
    await all[name]!();
  }
  await server.close();
  exit(0);
}
