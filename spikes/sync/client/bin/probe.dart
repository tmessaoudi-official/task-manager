// SPK-006 probe: what the core extension generates for the three raw tables, with no server involved.
// Run: dart run bin/probe.dart <work directory> <schema.sql>
import 'dart:convert';
import 'dart:io';

import 'package:spk006_client/common.dart';

Future<void> main(List<String> args) async {
  final dir = Directory(args[0])..createSync(recursive: true);
  final path = '${dir.path}/probe.db';
  createPhase1Database(path, args[1]);
  final before = schemaObjects(path);
  final db = await openPowerSync(path);
  print('sqlite_version: ${await db.get('SELECT sqlite_version() v')}');
  print(
    'powersync_rs_version: ${await db.get('SELECT powersync_rs_version() v')}',
  );
  for (final p in [
    'user_version',
    'journal_mode',
    'foreign_keys',
    'recursive_triggers',
    'busy_timeout',
  ]) {
    print('PRAGMA $p: ${(await db.get('PRAGMA $p')).values}');
  }
  for (final t in rawTables()) {
    print('raw table json: ${jsonEncode(t)}');
  }
  await installCrudTriggers(db);
  for (final row in await db.getAll(
    "SELECT name, sql FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'spk_%'",
  )) {
    print('--- ${row['name']}\n${row['sql']}');
  }
  await db.close();
  final after = schemaObjects(path);
  final changed = before.entries.where((e) => after[e.key] != e.value).toList();
  final added = after.keys.where((k) => !before.containsKey(k)).toList()
    ..sort();
  print(
    'objects of schema.sql: ${before.length}, changed or missing after opening: ${changed.length}',
  );
  print('objects added to the file: $added');
  exit(0);
}
