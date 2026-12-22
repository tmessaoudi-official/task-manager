// SPK-006: minimal upload endpoint on 127.0.0.1:18081. Local test only.
// Applies one uploaded transaction per request with the semantics of PowerSync's reference write
// endpoint: PUT upserts the columns it carries, PATCH updates an existing row only (no-op when the row
// is missing), DELETE removes the row. The owner comes from the token. Every operation is logged.
//
// The name of the test user selects a variant:
//   spk-strict-...    a PATCH for a row the server does not have is an error
//   spk-remember-...  the same, unless the row was purged: then the PATCH is dropped and reported as done
//   spk-resolve-...   a PUT that would make a second live item_tags row is resolved in the same transaction
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' as pg;
import 'package:spk006_client/common.dart';

final _identifier = RegExp(r'^[a-z_][a-z0-9_]*$');

String userOf(HttpRequest request) {
  final token = (request.headers.value('authorization') ?? '').replaceFirst(
    'Bearer ',
    '',
  );
  final parts = token.split('.');
  if (parts.length != 3 || !hasValidSignature(parts))
    throw const FormatException('bad token');
  final claims =
      jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))))
          as Map;
  return claims['sub'] as String;
}

/// Resolves a second live row for one item and tag before it is written. The four policies are the two
/// possible winners, each with the loser soft-deleted or absent. Returns false when the new row is dropped.
Future<bool> resolvePair(
  pg.TxSession tx,
  String id,
  Map<String, Object?> data,
  String owner,
) async {
  if (data['deleted_at'] != null) return true;
  final other = await tx.execute(
    r'SELECT id FROM item_tags WHERE owner_id = $1 AND item_id = $2 AND tag_id = $3 '
    r'AND deleted_at IS NULL AND id <> $4',
    parameters: [owner, data['item_id'], data['tag_id'], id],
  );
  if (other.isEmpty) return true;
  final old = other.first.first as String;
  if (owner.startsWith('spk-resolve-old-soft')) {
    data['deleted_at'] = 7;
  } else if (owner.startsWith('spk-resolve-old-drop')) {
    return false;
  } else if (owner.startsWith('spk-resolve-new-soft')) {
    await tx.execute(
      r'UPDATE item_tags SET deleted_at = 7 WHERE id = $1',
      parameters: [old],
    );
  } else if (owner.startsWith('spk-resolve-new-drop')) {
    await tx.execute(r'DELETE FROM item_tags WHERE id = $1', parameters: [old]);
  } else {
    throw FormatException('unknown policy: $owner');
  }
  return true;
}

Future<int> apply(pg.TxSession tx, Map op, String owner) async {
  final table = op['type'] as String;
  if (!syncedTables.contains(table))
    throw FormatException('table not allowed: $table');
  final data = ((op['data'] as Map?) ?? const {}).cast<String, Object?>();
  if (!data.keys.every(_identifier.hasMatch))
    throw const FormatException('bad column name');
  final id = op['id'] as String;
  switch (op['op']) {
    case 'PUT':
      if (table == 'item_tags' &&
          owner.startsWith('spk-resolve-') &&
          !await resolvePair(tx, id, data, owner)) {
        return 0;
      }
      final columns = ['id', 'owner_id', ...data.keys];
      final values = [
        for (var i = 1; i <= columns.length; i++) '\$$i',
      ].join(', ');
      final sets = [for (final c in data.keys) '$c = excluded.$c'].join(', ');
      final result = await tx.execute(
        'INSERT INTO $table (${columns.join(', ')}) VALUES ($values) '
        'ON CONFLICT (id) DO ${sets.isEmpty ? 'NOTHING' : 'UPDATE SET $sets'}',
        parameters: [id, owner, ...data.values],
      );
      return result.affectedRows;
    case 'PATCH':
      if (data.isEmpty) return 0;
      var i = 2;
      final sets = [for (final c in data.keys) '$c = \$${++i}'].join(', ');
      final result = await tx.execute(
        'UPDATE $table SET $sets WHERE id = \$1 AND owner_id = \$2',
        parameters: [id, owner, ...data.values],
      );
      if (result.affectedRows > 0) return result.affectedRows;
      var refuse = owner.startsWith('spk-strict-');
      if (owner.startsWith('spk-remember-')) {
        final purged = await tx.execute(
          r'SELECT 1 FROM purged_rows WHERE owner_id = $1 AND table_name = $2 AND id = $3',
          parameters: [owner, table, id],
        );
        refuse = purged.isEmpty;
      }
      if (refuse) {
        throw FormatException(
          'PATCH for a row the server does not have: $table',
        );
      }
      return 0;
    case 'DELETE':
      final result = await tx.execute(
        'DELETE FROM $table WHERE id = \$1 AND owner_id = \$2',
        parameters: [id, owner],
      );
      if (result.affectedRows > 0) {
        await tx.execute(
          r'INSERT INTO purged_rows (owner_id, table_name, id) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING',
          parameters: [owner, table, id],
        );
      }
      return result.affectedRows;
    default:
      throw FormatException('unknown op ${op['op']}');
  }
}

Future<void> main() async {
  final db = await openServer();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 18081);
  print('upload endpoint on ${server.address.address}:${server.port}');
  await for (final request in server) {
    try {
      final owner = userOf(request);
      final body = jsonDecode(await utf8.decodeStream(request)) as Map;
      final ops = (body['ops'] as List).cast<Map>();
      final counts = <String, int>{};
      await db.runTx((tx) async {
        for (final op in ops) {
          final affected = await apply(tx, op, owner);
          final key = '${op['op']} ${op['type']} rows=$affected';
          counts[key] = (counts[key] ?? 0) + 1;
        }
      });
      print('$owner: $counts');
      request.response.write('{"ok":true}');
    } catch (e) {
      print('ERROR $e');
      request.response.statusCode = 500;
      request.response.write(jsonEncode({'message': '$e'}));
    }
    await request.response.close();
  }
}
