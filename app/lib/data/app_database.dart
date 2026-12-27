import 'package:sqlite3/sqlite3.dart';

import '../domain/drain.dart';
import '../domain/entry.dart';
import '../domain/history.dart';
import '../domain/nag_plan.dart';
import '../domain/names.dart';
import '../domain/ports.dart';
import '../domain/runs.dart';
import '../domain/settings.dart';
import '../domain/sort_key.dart';

typedef _Row = Map<String, Object?>;

/// The app database, opened by Dart only (DAT-001, DAT-006). It knows the rows as they were last stored and writes those
/// that differ, so that a caller only says how things are now.
class AppDatabase implements Storage {
  AppDatabase._(this._db, this._newId);

  /// Opens or creates the file. Throws [StorageFailure] and leaves the file as it is when it is damaged or belongs to a
  /// later version (DAT-007, DAT-013).
  factory AppDatabase.open(String path, {required String schema, required String Function() newId}) {
    final db = sqlite3.open(path);
    try {
      final version = db.userVersion;
      if (version > _version) throw StateError('version $version');
      if (db.select('PRAGMA quick_check').first.values.first != 'ok') throw StateError('damaged');
      db
        ..execute('PRAGMA busy_timeout = 5000')
        ..execute('PRAGMA journal_mode = WAL')
        ..execute('PRAGMA foreign_keys = ON')
        ..execute('PRAGMA secure_delete = ON');
      if (version == 0) {
        db
          ..execute('BEGIN IMMEDIATE')
          ..execute(schema)
          ..execute('COMMIT');
      }
      // Else the search index only marks a word as gone, and it stays readable in the file (DAT-005).
      if (db.select("SELECT v FROM items_fts_config WHERE k = 'secure-delete'").firstOrNull?['v'] != 1) _clean(db);
      return AppDatabase._(db, newId).._read();
    } catch (error) {
      db.close();
      throw StorageFailure(error);
    }
  }

  /// Writes the file anew, for pieces of what was deleted can stay between the rows, whatever `secure_delete` says
  /// (DAT-005). The deletion itself has set the mark, so that what fails or is cut short is done again at the next opening.
  static void _clean(Database db) {
    try {
      db
        ..execute(_unclean)
        ..execute('VACUUM')
        ..execute("INSERT INTO items_fts (items_fts) VALUES ('rebuild')"); // VACUUM may give the rows new numbers
      // The log holds the old text until it is emptied, which a reader of the file can prevent.
      final isBusy = db.select('PRAGMA wal_checkpoint(TRUNCATE)').first['busy'] != 0;
      if (!isBusy) db.execute("INSERT INTO items_fts (items_fts, rank) VALUES ('secure-delete', 1)");
    } on SqliteException {
      // No space for a second copy of the file. What the user did is stored all the same.
    }
  }

  /// The mark is a setting of the search index, and off until the file is clean.
  static const _unclean = "INSERT INTO items_fts (items_fts, rank) VALUES ('secure-delete', 0)";

  static const _version = 1;

  /// The columns that this class keeps. The others keep their defaults until a milestone writes them.
  static const _columns = {
    'projects': ['name', 'color', 'sort_key', 'archived_at', 'deleted_at'],
    'tags': ['name', 'deleted_at'],
    'items': [
      'kind', 'project_id', 'parent_id', 'title', 'body', 'status', 'priority', 'nag_level', 'sort_key', 'due_kind', //
      'due_date', 'due_time', 'est_min', 'completed_at', 'updated_at', 'deleted_at',
    ],
    'item_tags': ['item_id', 'tag_id', 'deleted_at'],
    'reminders': [
      'item_id', 'kind', 'at_date', 'at_time', 'offset_min', 'nag_level', 'enabled', 'updated_at', 'deleted_at', //
    ],
    'reminder_runs': [
      'reminder_id', 'item_id', 'occurrence_key', 'scheduled_at', 'chain_start_at', 'hour_from_at', 'level', //
      'outcome', 'in_ledger', 'snooze_count', 'ended_at',
    ],
    'settings': ['value', 'scope'],
  };

  /// Tables whose row says when it was made, and those that say when it was changed.
  static const _created = {'projects', 'tags', 'items', 'item_tags', 'reminders', 'reminder_runs'};
  static const _updated = {'projects', 'tags', 'items', 'reminders', 'reminder_runs', 'settings'};

  /// The mark of an item of which only the reminders that count are left (DAT-005).
  static const _Row _erased = {'deleted_at': 0};

  /// Where the text or the history of an item lives outside its own row.
  static const _hanging = [
    ('item_events', 'item_id'),
    ('item_links', 'from_item_id'),
    ('item_links', 'to_item_id'),
    ('time_entries', 'item_id'),
    ('note_suggestions', 'note_id'),
    ('note_suggestions', 'task_id'),
    ('suggestions', 'subject_id'),
  ];

  final Database _db;

  /// For the rows that the domain does not know of: what ties a tag to an item.
  final String Function() _newId;
  var _stored = <String, Map<String, _Row>>{};
  DateTime? _allDayChanged;

  void close() => _db.close();

  Object? pragma(String name) => _db.select('PRAGMA $name').first.values.first;

  void _read() {
    _stored = {
      for (final MapEntry(key: table, value: columns) in _columns.entries)
        table: {
          for (final row in _db.select('SELECT id, ${columns.join(', ')} FROM $table'))
            row['id'] as String: {for (final column in columns) column: row[column]},
        },
    };
    final changed = _db.select('SELECT updated_at FROM settings WHERE id = ?', [Setting.allDayReminder.key]);
    _allDayChanged = changed.isEmpty ? null : _instant(changed.first['updated_at']);
  }

  // Reading ----------------------------------------------------------------------------------------------------------

  Map<String, _Row> _live(String table) => {
    for (final MapEntry(:key, :value) in _stored[table]!.entries)
      if (value['deleted_at'] == null) key: value,
  };

  @override
  Saved load() {
    final reminders = <String, List<TimedReminder>>{}, runs = <String, List<Run>>{}, tags = <String, List<String>>{};
    for (final MapEntry(key: id, value: row) in _live('reminders').entries) {
      if (_reminder(id, row) case final reminder?) (reminders[row['item_id']! as String] ??= []).add(reminder);
    }
    for (final MapEntry(key: id, value: row) in _stored['reminder_runs']!.entries) {
      if (_run(id, row) case final run?) (runs[row['item_id']! as String] ??= []).add(run);
    }
    final names = _live('tags');
    for (final row in _live('item_tags').values) {
      final tag = row['tag_id']! as String;
      if (names.containsKey(tag)) (tags[row['item_id']! as String] ??= []).add(tag);
    }
    final projects = _live('projects').entries.toList()
      ..sort((a, b) => (a.value['sort_key']! as String).compareTo(b.value['sort_key']! as String));
    return Saved(
      entries: [
        for (final MapEntry(key: id, value: row) in _stored['items']!.entries)
          _entry(id, row, reminders[id] ?? const [], runs[id] ?? const [], tags[id] ?? const []),
      ],
      projects: {for (final MapEntry(:key, :value) in projects) key: value['name']! as String},
      archived: {
        for (final MapEntry(:key, :value) in projects)
          if (value['archived_at'] != null) key,
      },
      colors: {
        for (final MapEntry(:key, :value) in projects)
          if (ProjectColor.values.byName(value['color']! as String) case final color && != ProjectColor.slate)
            key: color,
      },
      tags: {for (final MapEntry(:key, :value) in names.entries) key: value['name']! as String},
      settings: {for (final MapEntry(:key, :value) in _stored['settings']!.entries) key: value['value']! as String},
      allDayChanged: _allDayChanged,
    );
  }

  static Entry _entry(String id, _Row row, List<TimedReminder> reminders, List<Run> runs, List<String> tags) => Entry(
    id: id,
    title: row['title']! as String,
    sortKey: row['sort_key']! as String,
    isNote: row['kind'] == 'note',
    body: row['body']! as String,
    priority: row['priority']! as int,
    estimate: row['est_min'] as int?,
    tags: tags,
    projectId: row['project_id'] as String?,
    parentId: row['parent_id'] as String?,
    runs: runs,
    completedAt: _instant(row['completed_at']),
    deletedAt: _instant(row['deleted_at']),
    isDropped: row['status'] == 'dropped',
    task: RemindedTask(
      updatedAt: _instant(row['updated_at'])!,
      dueDate: _date(row['due_date']),
      dueMinute: _minute(row['due_time']),
      level: NagLevel.values.byName(row['nag_level']! as String),
      reminders: reminders,
      open: row['status'] == 'open' && row['deleted_at'] == null,
    ),
  );

  /// Null for a kind that this version does not know.
  static TimedReminder? _reminder(String id, _Row row) {
    final updatedAt = _instant(row['updated_at'])!, enabled = row['enabled'] == 1;
    final level = row['nag_level'] == null ? null : NagLevel.values.byName(row['nag_level']! as String);
    return switch (row['kind']) {
      'relative' => TimedReminder.relative(
        id,
        row['offset_min']! as int,
        updatedAt: updatedAt,
        level: level,
        enabled: enabled,
      ),
      'absolute' => TimedReminder.absolute(
        id,
        _date(row['at_date'])!.add(Duration(minutes: _minute(row['at_time'])!)),
        updatedAt: updatedAt,
        level: level,
        enabled: enabled,
      ),
      _ => null,
    };
  }

  static Run? _run(String id, _Row row) {
    final outcome = row['outcome']! as String;
    final ended = RunOutcome.values.where((value) => value.name == outcome).firstOrNull;
    if (ended == null && outcome != 'live') return null;
    return Run(
      id: id,
      reminder: row['reminder_id']! as String,
      key: row['occurrence_key']! as String,
      scheduledAt: _instant(row['scheduled_at'])!,
      chainStart: _instant(row['chain_start_at']),
      hourFrom: _instant(row['hour_from_at']),
      level: NagLevel.values.byName(row['level']! as String),
      promise: row['in_ledger'] == 1,
      outcome: ended,
      endedAt: _instant(row['ended_at']),
      snoozeCount: row['snooze_count']! as int,
    );
  }

  // Writing ----------------------------------------------------------------------------------------------------------

  @override
  void save(
    Saved state, {
    required DateTime now,
    Iterable<InboxAction> actions = const [],
    Iterable<ItemEvent> events = const [],
    Iterable<String> withdrawn = const [],
  }) {
    final wanted = _wanted(state, now, withdrawn: withdrawn.toSet());
    final gone = [
      for (final MapEntry(key: id, value: item) in _stored['items']!.entries)
        if (item['deleted_at'] != 0 && (wanted['items']![id] ?? _erased)['deleted_at'] == 0) id,
    ];
    try {
      _db.execute('BEGIN IMMEDIATE');
      for (final table in _columns.keys) {
        _write(table, wanted[table]!, now);
      }
      _writeHistory(events, withdrawn, gone: gone);
      for (final action in actions) {
        _db.execute('INSERT INTO applied_actions (id, action, applied_at) VALUES (?, ?, ?)', [
          action.id,
          action.name,
          now.millisecondsSinceEpoch,
        ]);
      }
      if (gone.isNotEmpty) _db.execute(_unclean);
      _db.execute('COMMIT');
    } on SqliteException catch (error) {
      if (!_db.autocommit) _db.execute('ROLLBACK');
      throw StorageFailure(error);
    }
    if (wanted['settings']![Setting.allDayReminder.key]?['value'] !=
        _stored['settings']![Setting.allDayReminder.key]?['value']) {
      _allDayChanged = now;
    }
    _stored = wanted;
    if (gone.isNotEmpty) _clean(_db);
  }

  void _write(String table, Map<String, _Row> wanted, DateTime now) {
    final before = _stored[table]!, at = now.millisecondsSinceEpoch;
    for (final id in before.keys) {
      if (!wanted.containsKey(id)) _db.execute('DELETE FROM $table WHERE id = ?', [id]);
    }
    for (final MapEntry(key: id, value: row) in wanted.entries) {
      final old = before[id];
      if (old == null) {
        final all = {
          if (_created.contains(table)) 'created_at': at,
          if (_updated.contains(table)) 'updated_at': at,
          ...row,
        };
        _db.execute('INSERT INTO $table (id, ${all.keys.join(', ')}) VALUES (?${', ?' * all.length})', [
          id,
          ...all.values,
        ]);
      } else {
        final changed = {
          for (final MapEntry(:key, :value) in row.entries)
            if (old[key] != value) key: value,
        };
        if (changed.isEmpty) continue;
        final all = {if (_updated.contains(table)) 'updated_at': at, ...changed};
        if (row.containsKey('updated_at')) all['updated_at'] = row['updated_at'];
        _db.execute('UPDATE $table SET ${all.keys.map((key) => '$key = ?').join(', ')} WHERE id = ?', [
          ...all.values,
          id,
        ]);
      }
    }
  }

  /// The history is only added to, and not read here: it grows for as long as the app is used. What hangs on
  /// an item that is removed or erased goes with it (UIX-010, DAT-005).
  void _writeHistory(Iterable<ItemEvent> events, Iterable<String> withdrawn, {required Iterable<String> gone}) {
    for (final id in withdrawn) {
      _db.execute('DELETE FROM item_events WHERE id = ?', [id]);
    }
    for (final id in gone) {
      for (final (table, column) in _hanging) {
        _db.execute('DELETE FROM $table WHERE $column = ?', [id]);
      }
      _db.execute('UPDATE reviews SET first_step_item_id = NULL WHERE first_step_item_id = ?', [id]);
    }
    for (final ItemEvent(:id, :item, :at, :change) in events) {
      _db.execute('INSERT INTO item_events (id, item_id, at, kind, from_value, to_value) VALUES (?, ?, ?, ?, ?, ?)', [
        id,
        item,
        at.millisecondsSinceEpoch,
        change.kind.name,
        change.from,
        change.to,
      ]);
    }
  }

  /// The rows that say what [state] says. A reminder or a tag that went is marked as deleted (DAT-002); an item that is
  /// not there any more was never meant to be, for only the Undo of a capture takes one away.
  Map<String, Map<String, _Row>> _wanted(Saved state, DateTime now, {required Set<String> withdrawn}) {
    final at = now.millisecondsSinceEpoch;
    final wanted = {for (final table in _columns.keys) table: <String, _Row>{}};
    final stored = _stored;

    var lastKey = stored['projects']!.values.map((row) => row['sort_key']! as String).fold<String?>(null, _later);
    for (final MapEntry(key: id, value: name) in state.projects.entries) {
      final old = stored['projects']![id];
      final key = old?['sort_key'] as String? ?? (lastKey = keyBetween(lastKey, null));
      wanted['projects']![id] = {
        'name': name,
        'color': (state.colors[id] ?? ProjectColor.slate).name,
        'sort_key': key,
        'archived_at': state.archived.contains(id) ? (old?['archived_at'] ?? at) : null,
        'deleted_at': null,
      };
    }

    for (final MapEntry(key: id, value: name) in state.tags.entries) {
      wanted['tags']![id] = {'name': name, 'deleted_at': null};
    }
    final links = {
      for (final MapEntry(key: id, value: row) in stored['item_tags']!.entries) (row['item_id'], row['tag_id']): id,
    };
    for (final entry in state.entries) {
      final task = entry.task, id = entry.id;
      wanted['items']![id] = {
        'kind': entry.isNote ? 'note' : 'task',
        'project_id': entry.projectId,
        'parent_id': entry.parentId,
        'title': entry.title,
        'body': entry.body,
        'status': entry.isDropped
            ? 'dropped'
            : entry.completedAt == null
            ? 'open'
            : 'done',
        'priority': entry.priority,
        'nag_level': task.level.name,
        'sort_key': entry.sortKey,
        'due_kind': task.dueDate == null
            ? 'none'
            : task.dueMinute == null
            ? 'date'
            : 'datetime',
        'due_date': task.dueDate == null ? null : _day(task.dueDate!),
        'due_time': task.dueMinute == null ? null : _clock(task.dueMinute!),
        'est_min': entry.estimate,
        'completed_at': entry.completedAt?.millisecondsSinceEpoch,
        'updated_at': task.updatedAt.millisecondsSinceEpoch,
        'deleted_at': entry.deletedAt?.millisecondsSinceEpoch,
      };
      for (final tag in entry.tags) {
        wanted['item_tags']![links[(id, tag)] ??= _newId()] = {'item_id': id, 'tag_id': tag, 'deleted_at': null};
      }
      for (final reminder in task.reminders) {
        final wall = reminder.wall;
        wanted['reminders']![reminder.id] = {
          'item_id': id,
          'kind': wall == null ? 'relative' : 'absolute',
          'at_date': wall == null ? null : _day(wall),
          'at_time': wall == null ? null : _clock(wall.hour * 60 + wall.minute),
          'offset_min': reminder.offsetMin,
          'nag_level': reminder.level?.name,
          'enabled': reminder.enabled ? 1 : 0,
          'updated_at': reminder.updatedAt.millisecondsSinceEpoch,
          'deleted_at': null,
        };
      }
      for (final run in entry.runs) {
        wanted['reminder_runs']![run.id!] = {
          'reminder_id': run.reminder,
          'item_id': id,
          'occurrence_key': run.key,
          'scheduled_at': run.scheduledAt.millisecondsSinceEpoch,
          'chain_start_at': run.chainStart?.millisecondsSinceEpoch,
          'hour_from_at': run.hourFrom?.millisecondsSinceEpoch,
          'level': run.level.name,
          'outcome': run.outcome?.name ?? 'live',
          'in_ledger': run.promise ? 1 : 0,
          'snooze_count': run.snoozeCount,
          'ended_at': run.endedAt?.millisecondsSinceEpoch,
        };
      }
    }
    for (final table in ['projects', 'tags']) {
      for (final MapEntry(key: id, value: row) in stored[table]!.entries) {
        if (wanted[table]!.containsKey(id) || withdrawn.contains(id)) continue;
        wanted[table]![id] = {...row, 'deleted_at': row['deleted_at'] ?? at};
      }
    }
    for (final table in ['reminders', 'item_tags']) {
      for (final MapEntry(key: id, value: row) in stored[table]!.entries) {
        if (wanted[table]!.containsKey(id) || !wanted['items']!.containsKey(row['item_id'])) continue;
        if (withdrawn.contains(row['tag_id'])) continue; // it goes with the tag that Undo takes away
        wanted[table]![id] = {...row, 'deleted_at': row['deleted_at'] ?? at};
      }
    }
    _purge(wanted, before: now.subtract(const Duration(days: 30)).millisecondsSinceEpoch);
    final perDevice = {
      for (final setting in Setting.all)
        if (setting.perDevice) setting.key,
    };
    for (final MapEntry(:key, :value) in state.settings.entries) {
      wanted['settings']![key] = {
        'value': value,
        'scope': stored['settings']![key]?['scope'] ?? (perDevice.contains(key) ? 'device' : 'user'),
      };
    }
    return wanted;
  }

  /// Takes out what was deleted before [before], or hung on an erased item, once nothing refers to it (DAT-005).
  static void _purge(Map<String, Map<String, _Row>> wanted, {required int before}) {
    bool isOld(_Row row) =>
        row['deleted_at'] != null &&
        ((row['deleted_at']! as int) <= before || wanted['items']![row['item_id']]?['deleted_at'] == 0);
    wanted['item_tags']!.removeWhere((_, row) => isOld(row));
    final named = {
      for (final run in wanted['reminder_runs']!.values) run['reminder_id'],
      for (final link in wanted['item_tags']!.values) link['tag_id'],
      for (final item in wanted['items']!.values) item['project_id'],
    };
    for (final table in ['reminders', 'tags', 'projects']) {
      wanted[table]!.removeWhere((id, row) => isOld(row) && !named.contains(id));
    }
  }

  static String _later(String? last, String key) => last == null || key.compareTo(last) > 0 ? key : last;

  @override
  Set<String> applied(Iterable<String> ids) => {
    for (final id in ids)
      if (_db.select('SELECT 1 FROM applied_actions WHERE id = ?', [id]).isNotEmpty) id,
  };

  // Forms of time (DAT-004) ------------------------------------------------------------------------------------------

  static DateTime? _instant(Object? value) =>
      value == null ? null : DateTime.fromMillisecondsSinceEpoch(value as int, isUtc: true);

  static DateTime? _date(Object? value) {
    if (value == null) return null;
    final [year, month, day] = [for (final part in (value as String).split('-')) int.parse(part)];
    return DateTime.utc(year, month, day);
  }

  static int? _minute(Object? value) {
    if (value == null) return null;
    final [hour, minute] = [for (final part in (value as String).split(':')) int.parse(part)];
    return hour * 60 + minute;
  }

  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);
  static String _clock(int minute) => '${_two(minute ~/ 60)}:${_two(minute % 60)}';
  static String _two(int value) => '$value'.padLeft(2, '0');
}
