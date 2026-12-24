import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart';
import 'package:lab_native/lab_native.dart';
import 'package:sqlite3/sqlite3.dart' show Database, SqliteException;

/// The app database, opened by Dart only, with the spec's own schema and no generated tables.
class AppDb extends GeneratedDatabase {
  AppDb(super.executor);

  factory AppDb.open(File file, String schema) => AppDb(
    NativeDatabase.createInBackground(
      file,
      setup: (raw) {
        raw.execute('PRAGMA busy_timeout = 5000');
        _switchToWal(raw);
        raw
          ..execute('PRAGMA foreign_keys = ON')
          // Two engines may open a new file at the same moment: the write lock comes before the look at the version.
          ..execute('BEGIN IMMEDIATE');
        if (raw.userVersion == 0) raw.execute(schema);
        raw.execute('COMMIT');
      },
    ),
  );

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  int get schemaVersion => 1;

  Future<void> addTask(String id, String title) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return customStatement(
      // Never INSERT OR REPLACE here: it removes the old row without firing the trigger that keeps the full-text index.
      "INSERT INTO items (id, kind, title, sort_key, created_at, updated_at) VALUES (?, 'task', ?, ?, ?, ?) "
      "ON CONFLICT (id) DO UPDATE SET title = excluded.title, status = 'open', completed_at = NULL",
      [id, title, id, now, now],
    );
  }

  Future<int> count(String where) async =>
      (await customSelect('SELECT count(*) AS n FROM items WHERE $where').getSingle()).read<int>('n');

  /// Applies one action exactly once (REM-011): the action's id and its effect are written in one transaction.
  Future<bool> apply(InboxAction action) => whenFree(() => transaction(() => _apply(action)));

  Future<bool> _apply(InboxAction action) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final isNew = await customUpdate(
      'INSERT OR IGNORE INTO applied_actions (id, action, applied_at) VALUES (?, ?, ?)',
      variables: [Variable(action.id), Variable(action.action), Variable(now)],
    );
    if (isNew == 0) return false;
    if (action.action == 'done' && action.itemId != null) {
      await customUpdate(
        "UPDATE items SET status = 'done', completed_at = ?, updated_at = max(updated_at, ?) "
        "WHERE id = ? AND status = 'open'",
        variables: [Variable(action.at), Variable(action.at), Variable(action.itemId)],
      );
    }
    return true;
  }

  Future<String> integrity() async {
    final rows = await customSelect('PRAGMA integrity_check').get();
    return rows.map((r) => r.data.values.first).join('; ');
  }
}

/// Repeats a write, or a whole transaction, that found the database busy. The busy timeout is not enough: with two engines
/// writing, BEGIN IMMEDIATE now and then returns SQLITE_BUSY at once (measured: about once in 1,300 with nothing between
/// the writes), and SQLite promises no more: https://www.sqlite.org/c3ref/busy_handler.html. What failed was rolled back.
Future<T> whenFree<T>(Future<T> Function() write, {Duration patience = const Duration(seconds: 5)}) async {
  final waited = Stopwatch()..start();
  while (true) {
    try {
      return await write();
    } on Exception catch (e) {
      final cause = e is DriftRemoteException ? e.remoteCause : e;
      if (cause is! SqliteException || cause.resultCode != 5 || waited.elapsed > patience) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }
}

/// SQLite does not wait for the busy timeout here: with two engines opening a new file at the same moment the loser gets
/// "database is locked" at once (measured in store_test.dart), so this one statement is repeated for up to 5 seconds.
void _switchToWal(Database raw) {
  for (var tries = 1; ; tries++) {
    try {
      raw.execute('PRAGMA journal_mode = WAL');
      return;
    } on SqliteException catch (e) {
      if (e.resultCode != 5 || tries == 100) rethrow;
      sleep(const Duration(milliseconds: 50));
    }
  }
}

/// Where actions come from: the native store in the app, a list in the tests.
abstract interface class Inbox {
  Future<List<InboxAction>> read();
  Future<void> ack(List<String> ids);
}

/// Drains until the inbox is empty; an action is confirmed only after its transaction is committed.
Future<int> drain(AppDb db, Inbox inbox) async {
  var applied = 0;
  while (true) {
    final batch = await inbox.read();
    if (batch.isEmpty) return applied;
    for (final action in batch) {
      if (await db.apply(action)) applied++;
      await inbox.ack([action.id]);
    }
  }
}

/// How the second writer opens its transactions in the stress test.
enum Edit {
  /// One UPDATE, as most edits are.
  single('UPDATE only'),

  /// SELECT and then UPDATE inside drift's transaction(). It holds because drift 2.36 begins with BEGIN IMMEDIATE; with a
  /// plain BEGIN, a commit of the other engine in between would fail the UPDATE at once.
  readThenWrite('read, then write');

  const Edit(this.label);
  final String label;
}

/// Runs [count] edits of its own rows and returns the error texts, grouped, with their number.
Future<Map<String, int>> editMany(AppDb db, int count, Edit kind) async {
  final errors = <String, int>{};
  for (var i = 1; i <= count; i++) {
    final id = 'edit-$i';
    Future<void> write(String title) =>
        db.customUpdate('UPDATE items SET title = ? WHERE id = ?', variables: [Variable(title), Variable(id)]);
    try {
      if (kind == Edit.single) {
        await whenFree(() => write('Edited $i'));
        continue;
      }
      await whenFree(
        () => db.transaction(() async {
          final row = await db
              .customSelect('SELECT title FROM items WHERE id = ?', variables: [Variable(id)])
              .getSingle();
          await write('${row.read<String>('title').split(' +').first} +$i');
        }),
      );
    } catch (e) {
      final text = RegExp(r'database is locked|SqliteException\(\d+\)').firstMatch('$e')?.group(0) ?? '$e';
      errors[text] = (errors[text] ?? 0) + 1;
    }
  }
  return errors;
}
