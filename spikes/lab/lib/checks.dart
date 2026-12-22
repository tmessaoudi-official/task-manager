import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:rrule/rrule.dart';
import 'package:sodium/sodium.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import 'store.dart';

/// SPK-004: does every package of chapter 15 really work in the release build, not only compile? Each check uses the
/// package once and returns a short fact; anything it throws is the failure text.
Map<String, Future<String> Function()> packageChecks(AppDb db) => {
  'drift, sqlite3': () async {
    final row = await db.customSelect('SELECT sqlite_version() AS v').getSingle();
    await db.addTask('check', 'Zoé wäscht 東京');
    final hits = await db.customSelect("SELECT count(*) AS n FROM items_fts WHERE items_fts MATCH 'zoe*'").getSingle();
    _expect(hits.read<int>('n') >= 1, 'full-text search finds nothing');
    return 'SQLite ${row.read<String>('v')}, full-text search works';
  },
  'timezone': () async {
    zones.initializeTimeZones();
    final paris = tz.getLocation('Europe/Paris');
    final t = tz.TZDateTime(paris, 2027, 3, 28, 12);
    _expect(t.timeZoneOffset.inHours == 2, 'wrong offset');
    return '${tz.timeZoneDatabase.locations.length} zones';
  },
  'rrule': () async {
    final rule = RecurrenceRule.fromString('RRULE:FREQ=MONTHLY;BYMONTHDAY=-1');
    final next = rule.getInstances(start: DateTime.utc(2028, 1, 31)).skip(1).first;
    _expect(next == DateTime.utc(2028, 2, 29), 'got $next');
    return 'last day of February 2028 is the 29th';
  },
  'uuid': () async {
    final id = const Uuid().v7();
    _expect(id[14] == '7', 'not version 7');
    return 'version 7 ids';
  },
  'intl': () async {
    await initializeDateFormatting('fr');
    final text = DateFormat.yMMMMd('fr').format(DateTime(2026, 12, 22));
    _expect(text == '22 décembre 2026', text);
    return text;
  },
  'sodium': () async {
    final sodium = await SodiumInit.init();
    final box = sodium.crypto.secretBox;
    final key = box.keygen();
    final nonce = sodium.randombytes.buf(box.nonceBytes);
    final message = Uint8List.fromList(utf8.encode('Nagdone'));
    final back = box.openEasy(
      cipherText: box.easy(message: message, nonce: nonce, key: key),
      nonce: nonce,
      key: key,
    );
    key.dispose();
    _expect(utf8.decode(back) == 'Nagdone', 'round trip differs');
    return 'libsodium ${sodium.version}, encrypts and decrypts';
  },
  'flutter_secure_storage': () async {
    const storage = FlutterSecureStorage();
    await storage.write(key: 'lab', value: 'secret');
    final back = await storage.read(key: 'lab');
    await storage.delete(key: 'lab');
    _expect(back == 'secret', 'read back $back');
    return 'writes and reads';
  },
  'permission_handler': () async {
    final notifications = await Permission.notification.status;
    final bluetooth = await Permission.bluetoothConnect.status;
    return 'notifications ${notifications.name}, Bluetooth ${bluetooth.name}';
  },
  'file_picker': () async {
    await FilePicker.clearTemporaryFiles();
    return 'answers; saving is checked with the report';
  },
  'receive_sharing_intent': () async {
    final media = await ReceiveSharingIntent.instance.getInitialMedia();
    return 'answers, ${media.length} shared items';
  },
  'quick_actions': () async {
    const actions = QuickActions();
    await actions.initialize((_) {});
    await actions.setShortcutItems([const ShortcutItem(type: 'lab', localizedTitle: 'Lab shortcut')]);
    return 'one app shortcut set';
  },
  'flutter_riverpod': () async {
    final container = ProviderContainer();
    final value = container.read(Provider((ref) => 'answers'));
    container.dispose();
    return value;
  },
};

void _expect(bool ok, String problem) {
  if (!ok) throw StateError(problem);
}

/// Runs all checks one after the other; a value starting with `FAILED` is a failure.
Future<Map<String, String>> runChecks(AppDb db) async {
  final results = <String, String>{};
  for (final MapEntry(:key, :value) in packageChecks(db).entries) {
    try {
      results[key] = await value().timeout(const Duration(seconds: 20));
    } catch (e) {
      results[key] = 'FAILED: $e';
    }
  }
  return results;
}
