// SPK-006: shared pieces of the throwaway client. Local test values only.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:powersync/native.dart';
import 'package:powersync/powersync.dart';
import 'package:sqlite3/sqlite3.dart' as raw;
import 'package:sqlite_async/sqlite_async.dart';

const serviceUrl = 'http://127.0.0.1:18080';
const uploadUrl = 'http://127.0.0.1:18081';

/// LOCAL TEST VALUE, not a secret: the same text is in service/service.yaml.
const localTestJwtKey = 'local-test-only-not-a-secret-spk006';

const syncedTables = ['items', 'reminders', 'item_tags'];

// --- Phase 1 side -----------------------------------------------------------

/// Creates the app database the way Phase 1 does: plain SQLite, no PowerSync loaded.
raw.Database openPhase1(String path) {
  final db = raw.sqlite3.open(path);
  db.execute('PRAGMA journal_mode = WAL');
  db.execute('PRAGMA busy_timeout = 5000');
  db.execute('PRAGMA foreign_keys = ON');
  return db;
}

void createPhase1Database(String path, String schemaFile) {
  for (final suffix in ['', '-wal', '-shm']) {
    final f = File('$path$suffix');
    if (f.existsSync()) f.deleteSync();
  }
  final db = openPhase1(path);
  db.execute(File(schemaFile).readAsStringSync());
  db.close();
}

/// name -> SQL text of every object of schema.sql in the file.
Map<String, String?> schemaObjects(String path) {
  final db = raw.sqlite3.open(path, mode: raw.OpenMode.readOnly);
  try {
    return {
      for (final r in db.select(
        'SELECT type, name, tbl_name, sql FROM sqlite_master',
      ))
        '${r['type']} ${r['name']}': r['sql'] as String?,
    };
  } finally {
    db.close();
  }
}

// --- PowerSync side ---------------------------------------------------------

/// PowerSync does not switch foreign keys on; Phase 1 requires them on (DAT-001).
base class ForeignKeyFactory extends NativePowerSyncOpenFactory {
  ForeignKeyFactory({required super.path});

  @override
  List<String> pragmaStatements(SqliteOpenOptions options) => [
    ...super.pragmaStatements(options),
    'PRAGMA foreign_keys = ON',
  ];
}

List<RawTable> rawTables({bool replaceItemTags = false}) => [
  const RawTable.inferred(name: 'items', schema: RawTableSchema()),
  const RawTable.inferred(name: 'reminders', schema: RawTableSchema()),
  if (replaceItemTags)
    RawTable.inferred(
      name: 'item_tags',
      schema: const RawTableSchema(),
      put: PendingStatement(
        sql:
            'INSERT OR REPLACE INTO item_tags (id, item_id, tag_id, created_at, deleted_at) VALUES (?, ?, ?, ?, ?)',
        params: [
          const PendingStatementValue.id(),
          PendingStatementValue.column('item_id'),
          PendingStatementValue.column('tag_id'),
          PendingStatementValue.column('created_at'),
          PendingStatementValue.column('deleted_at'),
        ],
      ),
    )
  else
    const RawTable.inferred(name: 'item_tags', schema: RawTableSchema()),
];

final List<String> syncLog = [];
bool _logging = false;

Future<PowerSyncDatabase> openPowerSync(
  String path, {
  bool foreignKeys = true,
  bool replaceItemTags = false,
}) async {
  if (!_logging) {
    _logging = true;
    Logger.root.level = Level.INFO;
    Logger.root.onRecord.listen((r) {
      final line =
          '${r.level.name} ${r.message}${r.error == null ? '' : ' | ${r.error}'}';
      syncLog.add(line);
      if (Platform.environment['SPK_VERBOSE'] == '1')
        stderr.writeln('  [sync] $line');
    });
  }
  final db = PowerSyncDatabase.withFactory(
    foreignKeys
        ? ForeignKeyFactory(path: path)
        : NativePowerSyncOpenFactory(path: path),
    schema: Schema(
      const [],
      rawTables: rawTables(replaceItemTags: replaceItemTags),
    ),
    logger: attachedLogger,
  );
  await db.initialize();
  return db;
}

/// Installs the triggers that record local writes, as the raw-table documentation says.
Future<void> installCrudTriggers(SqliteWriteContext db) async {
  for (final t in rawTables()) {
    for (final op in ['INSERT', 'UPDATE', 'DELETE']) {
      await db.execute(
        'SELECT powersync_create_raw_table_crud_trigger(?, ?, ?)',
        [jsonEncode(t), 'spk_${t.name}_${op.toLowerCase()}', op],
      );
    }
  }
}

String b64(List<int> b) => base64Url.encode(b).replaceAll('=', '');

String signTest(String text) => b64(
  Hmac(sha256, utf8.encode(localTestJwtKey)).convert(utf8.encode(text)).bytes,
);

bool hasValidSignature(List<String> parts) =>
    signTest('${parts[0]}.${parts[1]}') == parts[2];

String testToken(String userId) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final head = b64(
    utf8.encode(
      jsonEncode({'alg': 'HS256', 'typ': 'JWT', 'kid': 'spk006-local'}),
    ),
  );
  final body = b64(
    utf8.encode(
      jsonEncode({
        'sub': userId,
        'aud': 'spk006-local',
        'iat': now - 5,
        'exp': now + 3000,
      }),
    ),
  );
  return '$head.$body.${signTest('$head.$body')}';
}

class LocalConnector extends PowerSyncBackendConnector {
  LocalConnector(this.userId);
  final String userId;

  /// Every operation handed to the endpoint, for the report.
  final List<CrudEntry> sent = [];

  @override
  Future<PowerSyncCredentials?> fetchCredentials() async =>
      PowerSyncCredentials(endpoint: serviceUrl, token: testToken(userId));

  @override
  Future<void> uploadData(PowerSyncDatabase database) async {
    await for (final tx in database.getCrudTransactions()) {
      final response = await http.post(
        Uri.parse('$uploadUrl/api/data'),
        headers: {
          'content-type': 'application/json',
          'authorization': 'Bearer ${testToken(userId)}',
        },
        body: jsonEncode({'ops': tx.crud}),
      );
      if (response.statusCode != 200) {
        throw HttpException(
          'upload answered ${response.statusCode}: ${response.body}',
        );
      }
      sent.addAll(tx.crud);
      await tx.complete();
    }
  }
}

const fastOptions = SyncOptions(retryDelay: Duration(milliseconds: 500));

// --- Server side, read directly from Postgres --------------------------------

Future<pg.Connection> openServer() => pg.Connection.open(
  // LOCAL TEST VALUES, the same as in compose.yaml.
  pg.Endpoint(
    host: '127.0.0.1',
    port: 15432,
    database: 'nagdone_test',
    username: 'postgres',
    password: 'local-test-only',
  ),
  settings: const pg.ConnectionSettings(sslMode: pg.SslMode.disable),
);

/// Waits until [test] answers true; returns the elapsed milliseconds, or null on timeout.
Future<int?> waitUntil(Future<bool> Function() test, {int seconds = 20}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed.inSeconds < seconds) {
    if (await test()) return watch.elapsedMilliseconds;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}
