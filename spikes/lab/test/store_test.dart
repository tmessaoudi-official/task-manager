import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lab_native/lab_native.dart';
import 'package:nagdone_lab/store.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException, sqlite3;

class ListInbox implements Inbox {
  ListInbox(this.pending);
  final List<InboxAction> pending;

  /// Simulates a kill between the commit and its confirmation.
  int? loseAckAfter;
  var acks = 0;

  @override
  Future<List<InboxAction>> read() async => pending.take(50).toList();

  @override
  Future<void> ack(List<String> ids) async {
    if (acks == loseAckAfter) throw StateError('killed');
    acks++;
    pending.removeWhere((a) => ids.contains(a.id));
  }
}

void main() {
  final schema = File('assets/schema.sql').readAsStringSync();
  late Directory dir;
  AppDb open() => AppDb.open(File('${dir.path}/app.db'), schema);

  setUp(() => dir = Directory.systemTemp.createTempSync('lab'));
  tearDown(() => dir.deleteSync(recursive: true));

  List<InboxAction> actions(int n) => [
    for (var i = 1; i <= n; i++) InboxAction(id: 'a$i', at: i, action: 'done', itemId: 'item-$i'),
  ];

  test('the copied schemas are those of the spec', () {
    expect(schema, File('../../docs/spec/schema.sql').readAsStringSync());
    expect(
      File('packages/lab_native/android/src/main/assets/schema-native.sql').readAsStringSync(),
      File('../../docs/spec/schema-native.sql').readAsStringSync(),
    );
  });

  test('two connections can open a new file at the same moment', () async {
    final both = [open(), open()];
    await Future.wait([for (final db in both) db.count('1')]);
    for (final db in both) {
      await db.close();
    }
  });

  group('a write that finds the database busy', () {
    Future<int> run(List<Object?> outcomes, {Duration patience = const Duration(seconds: 5)}) async {
      var calls = 0;
      await whenFree(() async {
        final outcome = outcomes[calls < outcomes.length ? calls : outcomes.length - 1];
        calls++;
        if (outcome != null) throw outcome;
      }, patience: patience);
      return calls;
    }

    SqliteException error(int code) => SqliteException(extendedResultCode: code, message: 'test');

    test('waits for a real lock that SQLite reports at once', () async {
      final db = open();
      await db.addTask('a', 'before');
      await db.customStatement('PRAGMA busy_timeout = 0');
      final other = sqlite3.open('${dir.path}/app.db')..execute('BEGIN IMMEDIATE');
      await expectLater(db.transaction(() => db.addTask('a', 'lost')), throwsA(anything), reason: 'the control');
      Future<void>.delayed(const Duration(milliseconds: 200), () => other.execute('COMMIT'));
      await whenFree(() => db.transaction(() => db.addTask('a', 'after')));
      expect(await db.count("title = 'after'"), 1);
      other.close();
      await db.close();
    });
    test('is repeated until it goes through', () async {
      expect(await run([error(5), error(5), null]), 3);
      expect(await run([error(517), null]), 2, reason: 'SQLITE_BUSY_SNAPSHOT is one of its kinds');
    });
    test('is given up after its patience', () async {
      await expectLater(run([error(5)], patience: const Duration(milliseconds: 60)), throwsA(isA<SqliteException>()));
    });
    test('is not repeated for another error', () async {
      var calls = 0;
      Future<void> broken() async {
        calls++;
        throw error(19);
      }

      await expectLater(whenFree(broken), throwsA(isA<SqliteException>()));
      expect(calls, 1);
    });
  });

  test('a drain killed before its confirmation applies nothing twice', () async {
    final db = open();
    for (var i = 1; i <= 10; i++) {
      await db.addTask('item-$i', 'Task $i');
    }
    final inbox = ListInbox(actions(10))..loseAckAfter = 5;
    await expectLater(drain(db, inbox), throwsStateError);
    expect(await db.count("status = 'done'"), 6);
    inbox.loseAckAfter = null;
    expect(await drain(db, inbox), 4);
    expect(await db.count("status = 'done'"), 10);
    await db.close();
  });

  for (final kind in Edit.values) {
    test('stress on two connections: ${kind.label}', () async {
      final ui = open();
      for (var i = 1; i <= 400; i++) {
        await ui.addTask('item-$i', 'Task $i');
        await ui.addTask('edit-$i', 'Text $i');
      }
      final headless = open();
      late Map<String, int> errors;
      await Future.wait([drain(headless, ListInbox(actions(400))), editMany(ui, 400, kind).then((e) => errors = e)]);
      expect(await ui.count("status = 'done'"), 400);
      expect(await ui.integrity(), 'ok');
      expect(errors, isEmpty);
      await headless.close();
      await ui.close();
    });
  }
}
