import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lab_native/lab_native.dart';
import 'package:nagdone_lab/store.dart';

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
