import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:lab_native/lab_native.dart';
import 'package:path_provider/path_provider.dart';

import 'store.dart';
import 'verdicts.dart';

final api = LabApi();

class NativeInbox implements Inbox {
  @override
  Future<List<InboxAction>> read() => api.readInbox(50);

  @override
  Future<void> ack(List<String> ids) => api.ackInbox(ids);
}

Future<AppDb> openAppDb() async {
  final dir = await getApplicationSupportDirectory();
  return AppDb.open(File('${dir.path}/nagdone.db'), await rootBundle.loadString('assets/schema.sql'));
}

/// The body of the headless entry point: drain, report, done (REM-011).
Future<void> headlessDrain() async {
  final clock = Stopwatch()..start();
  final result = <String, Object?>{};
  try {
    final db = await openAppDb();
    await db.count('0');
    result['open_ms'] = clock.elapsedMilliseconds;
    result['applied'] = await drain(db, NativeInbox());
    await db.close();
  } catch (e) {
    result['error'] = '$e';
  }
  result['ms'] = clock.elapsedMilliseconds;
  await api.headlessDone(jsonEncode(result));
}

Future<Json> readReport() async => jsonDecode(await api.report()) as Json;

/// Presses of the test named [test] answer the tasks this creates, so that the effect on the app database can be counted.
Future<void> startPresses(AppDb db, String test, int count, int gapMs, {required bool cold}) async {
  await db.customStatement('DELETE FROM items WHERE id LIKE ?', ['item-$test-%']);
  for (var i = 1; i <= count; i++) {
    await db.addTask('item-$test-$i', 'Press $i');
  }
  await api.startPresses(test, count, gapMs, cold);
}

/// REM-013: 200 presses while this engine edits 200 rows and headless engines drain.
Future<Json> stressTest(AppDb db) async {
  Future<List<Json>> drains() async => [
    for (final e in ((await readReport())['events']! as List).cast<Json>())
      if (e['kind'] == 'headless_drain') e['data']! as Json,
  ];
  for (var i = 1; i <= 200; i++) {
    await db.addTask('edit-$i', 'Text $i');
  }
  final before = (await drains()).length;
  await startPresses(db, 'stress', 200, 50, cold: false);

  var edits = 0, errors = 0;
  final texts = <String, int>{};
  final limit = DateTime.now().add(const Duration(minutes: 3));
  const allDone = "id LIKE 'item-stress-%' AND status = 'done'";
  while (await db.count(allDone) < 200 && DateTime.now().isBefore(limit)) {
    for (final kind in Edit.values) {
      final found = await editMany(db, 25, kind);
      edits += 25;
      errors += found.values.fold(0, (a, b) => a + b);
      texts.addAll(found);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  // The last drain writes its event a moment after its last press is applied.
  await Future<void>.delayed(const Duration(seconds: 3));
  final headless = (await drains()).skip(before).toList();
  final failed = headless.where((d) => d['finished'] != true || (d['result'] as Json?)?['error'] != null).toList();
  final result = <String, Object?>{
    'done': await db.count(allDone),
    'edits': edits,
    'errors': errors,
    'error_texts': texts,
    'headless': headless.length,
    'headless_presses': headless.fold<int>(0, (sum, d) => sum + ((d['result'] as Json?)?['applied'] as int? ?? 0)),
    'headless_errors': failed.length,
    'headless_error_texts': [for (final d in failed) (d['result'] as Json?)?['error'] ?? 'stopped ${d['stopped']}'],
    'app_db': await db.integrity(),
    'native_db': await api.integrity(),
  };
  await api.logEvent('stress', jsonEncode(result));
  return result;
}
