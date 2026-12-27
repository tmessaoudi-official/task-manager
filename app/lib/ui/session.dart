import 'package:flutter/foundation.dart';
import 'package:timezone/timezone.dart';
import 'package:uuid/data.dart';
import 'package:uuid/uuid.dart';

import '../domain/clock.dart';
import '../domain/day_lists.dart';
import '../domain/drain.dart';
import '../domain/entry.dart';
import '../domain/health.dart';
import '../domain/history.dart';
import '../domain/item_tree.dart';
import '../domain/nag_plan.dart';
import '../domain/names.dart';
import '../domain/ports.dart';
import '../domain/purge.dart';
import '../domain/quick_add.dart';
import '../domain/runs.dart';
import '../domain/settings.dart';
import '../domain/sort_key.dart';
import '../domain/task_edit.dart';
import '../domain/undo.dart';
import '../domain/zone.dart';

export '../domain/entry.dart';

/// A new id (DAT-003).
String newId(DateTime now) => const Uuid().v7(config: V7Options(now.millisecondsSinceEpoch, null));

/// What the screens show and what they do, over the rules of `domain`. With a [storage] every change is kept at once,
/// and with a [phone] the reminders ring. Without them it is an example with a clock of its own, which the tests walk
/// through.
class Session extends ChangeNotifier {
  Session({required this.clock, required this.zone, this.storage, this.phone}) {
    final saved = storage?.load();
    if (saved == null) return;
    for (final entry in saved.entries) {
      _entries[entry.id] = entry;
    }
    projects.addAll(saved.projects);
    archived.addAll(saved.archived);
    colors.addAll(saved.colors);
    tags.addAll(saved.tags);
    _rows.addAll(saved.settings);
    _allDayChanged = saved.allDayChanged;
    _good = _state;
  }

  final Storage? storage;
  final Phone? phone;
  bool get isExample => storage == null;

  final Clock clock;
  Location zone;

  /// How far the user has moved the clock of the example ahead.
  Duration ahead = Duration.zero;

  /// What was typed when the sheet was closed (CAP-012).
  String unsaved = '';

  /// The language of the phone, for quick-add.
  Language phoneLanguage = Language.en;

  final _rows = <String, String>{};
  final _entries = <String, Entry>{};
  final projects = <String, String>{};
  final archived = <String>{};
  final colors = <String, ProjectColor>{};
  final tags = <String, String>{};
  var _ids = 0;
  DateTime? _allDayChanged;
  _Undo? _undo;

  /// The titles whose reminders came since the last call of [takeRings].
  final _rings = <String>[];

  DateTime get now => clock.now().add(ahead);
  T setting<T>(Setting<T> setting) => setting.read(_rows[setting.key]);
  Language get language => setting(Setting.language) ?? phoneLanguage;

  RunSettings get _runSettings => RunSettings(
    dayStart: setting(Setting.dayStart),
    allDayReminder: setting(Setting.allDayReminder),
    allDayReminderChanged: _allDayChanged,
  );

  void set<T>(Setting<T> setting, T value) {
    _rows[setting.key] = setting.write(value);
    if (setting.key == Setting.allDayReminder.key) _allDayChanged = now;
    _passAll();
    _changed();
  }

  // Reading ----------------------------------------------------------------------------------------------------------

  Entry? operator [](String id) => _entries[id];
  Iterable<Entry> get _present => _entries.values.where((entry) => entry.deletedAt == null);
  bool _isArchived(Entry entry) => archived.contains(entry.projectId);

  DayLists get days =>
      DayLists(now: now, zone: zone, dayStart: setting(Setting.dayStart), weekStart: setting(Setting.weekStart));

  ListedTask listed(Entry entry) => ListedTask(
    id: entry.id,
    priority: entry.priority,
    sortKey: entry.sortKey,
    dueDate: entry.task.dueDate,
    dueMinute: entry.task.dueMinute,
    dueZone: entry.task.dueZone,
    completedAt: entry.completedAt,
    inArchivedProject: _isArchived(entry),
    liveRunAt: entry.runs
        .where((run) => run.isLive)
        .fold(null, (first, run) => first == null || run.scheduledAt.isBefore(first) ? run.scheduledAt : first),
  );

  Iterable<ListedTask> get _tasks => _present.where((entry) => !entry.isNote && !entry.isDropped).map(listed);
  Map<TodayGroup, List<ListedTask>> get today => days.today(_tasks);
  List<UpcomingGroup> get upcoming => days.upcoming(_tasks);

  List<Entry> _sorted(bool Function(Entry) test) =>
      _present.where(test).toList()
        ..sort((a, b) => a.sortKey == b.sortKey ? a.id.compareTo(b.id) : a.sortKey.compareTo(b.sortKey));

  /// Newest first (TSK-009). A sub-task whose parent is closed is listed as an ordinary row (TSK-004).
  List<Entry> get inbox =>
      _present.where((entry) => entry.projectId == null && entry.isOpen && !_isUnderOpen(entry)).toList()..sort((a, b) {
        final byAge = _madeAt(b).compareTo(_madeAt(a));
        return byAge == 0 ? b.sortKey.compareTo(a.sortKey) : byAge; // the lines of one paste
      });

  /// The time in the id (DAT-003). The key for the order by hand says nothing about age once a row was moved.
  static String _madeAt(Entry entry) => entry.id.length > 13 ? entry.id.substring(0, 13) : entry.id;

  Entry? _openParent(Entry entry) => switch (_entries[entry.parentId]) {
    final parent? when parent.isOpen => parent,
    _ => null,
  };
  bool _isUnderOpen(Entry entry) => _openParent(entry) != null;

  /// The last edited first; those of an archived project stand under that project only (NTE-004, TSK-005).
  List<Entry> get notes => _notes((entry) => !_isArchived(entry));
  List<Entry> notesOf(String projectId) => _notes((entry) => entry.projectId == projectId);
  List<Entry> notesTagged(String tag) => _notes((entry) => entry.tags.contains(tag) && !_isArchived(entry));
  List<Entry> _notes(bool Function(Entry) test) =>
      _sorted((entry) => entry.isNote && test(entry))..sort((a, b) => b.task.updatedAt.compareTo(a.task.updatedAt));
  List<Entry> get done =>
      _sorted((entry) => entry.completedAt != null)..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));
  List<Entry> get dropped =>
      _sorted((entry) => entry.isDropped)..sort((a, b) => b.task.updatedAt.compareTo(a.task.updatedAt));
  List<Entry> ofProject(String id) =>
      _sorted((entry) => !entry.isNote && entry.projectId == id && entry.isOpen && !_isUnderOpen(entry));

  /// A sub-task stands under its parent when that has the tag too.
  List<Entry> ofTag(String id) =>
      _sorted((entry) => _isOpenWithTag(entry, id) && !(_openParent(entry)?.tags.contains(id) ?? false));
  bool _isOpenWithTag(Entry entry, String id) =>
      !entry.isNote && entry.tags.contains(id) && entry.isOpen && !_isArchived(entry);

  /// The open tasks, sub-tasks included (UIX-011).
  int openWithTag(String id) => _present.where((entry) => _isOpenWithTag(entry, id)).length;
  int openInProject(String id) =>
      _present.where((entry) => !entry.isNote && entry.projectId == id && entry.isOpen).length;

  /// The tasks and notes that deleting the project asks about.
  int itemsOf(String projectId) => _present.where((entry) => entry.projectId == projectId).length;

  /// The project that a capture with this name takes out of the archive, by the name it has (TSK-005).
  String? unarchives(String? name) {
    final id = name == null ? null : idOfName(projects, name);
    return archived.contains(id) ? projects[id] : null;
  }

  List<Entry> subtasks(String id) => _sorted((entry) => entry.parentId == id);
  List<Entry> get trash => _entries.values.where((entry) => isInTrash(entry.deletedAt, now)).toList();

  RunRules _rules(Entry entry) => RunRules(entry.task, zone: zone, now: now, settings: _runSettings);

  /// Nothing will ring any more for a task that has reminders (UIX-006).
  bool timeHasPassed(Entry entry) => _rules(entry).timeHasPassed(entry.runs);

  Draft parse(String text, {bool pasted = false}) => (pasted ? parsePastedLine : parseQuickAdd)(
    text,
    now: now,
    zone: zone,
    language: language,
    settings: QuickAddSettings(
      dayStart: setting(Setting.dayStart),
      weekStart: setting(Setting.weekStart),
      morning: setting(Setting.morning),
      afternoon: setting(Setting.afternoon),
      evening: setting(Setting.evening),
      night: setting(Setting.night),
      defaultLevel: setting(Setting.defaultLevel),
      autoReminderTimed: setting(Setting.autoReminderTimed),
    ),
  );

  /// The same for a sub-task, which is a task also when its text begins as a note does (TSK-004).
  Draft parseSubtask(String text) => parse(text.trimLeft().replaceFirst(RegExp('^//'), ''));

  /// When the next reminder of the task comes, and the times at which it comes back until it is answered (NAG-003).
  List<DateTime> fires(Entry entry) {
    final run = entry.runs
        .where((run) => run.isLive)
        .fold<Run?>(null, (first, run) => first == null || run.start.isBefore(first.start) ? run : first);
    if (run == null) return const [];
    return [for (final fire in _chain(entry, run)) toWall(fire.at, zone)];
  }

  List<Fire> _chain(Entry entry, Run run) {
    final chain = planChain(
      run.level,
      run.start,
      quietStart: setting(Setting.quietStart),
      quietEnd: setting(Setting.quietEnd),
      zone: zone,
    );
    return _rules(entry).isEarly(run) ? [chain.first] : chain;
  }

  /// The wall-clock time of the example.
  DateTime get wallNow => toWall(now, zone);

  /// Whether all reminders of the draft lie in the past (CAP-011).
  bool draftHasPassed(Draft draft) =>
      RunRules(_taskOf(draft), zone: zone, now: now, settings: _runSettings).timeHasPassed(const []);

  RemindedTask _taskOf(Draft draft) => RemindedTask(
    updatedAt: now,
    dueDate: draft.dueDate,
    dueMinute: draft.dueMinute,
    level: draft.level ?? NagLevel.whisper,
    reminders: [for (final offset in draft.reminders) TimedReminder.relative(_nextId(), offset, updatedAt: now)],
  );

  // Writing ----------------------------------------------------------------------------------------------------------

  /// The highest key of the whole table (DAT-009).
  String? get _lastKey => _entries.values.fold(
    null,
    (last, entry) => last == null || entry.sortKey.compareTo(last) > 0 ? entry.sortKey : last,
  );

  String _nextId() => isExample ? '${++_ids}'.padLeft(6, '0') : newId(now);

  void capture(List<Draft> drafts, {String body = '', String? parentId}) {
    final known = {...projects.keys, ...tags.keys}, hidden = {...archived};
    final next = <Entry>[];
    var last = _lastKey;
    for (final draft in drafts) {
      last = keyBetween(last, null);
      next.add(
        Entry(
          id: _nextId(),
          title: draft.title,
          sortKey: last,
          task: _taskOf(draft),
          isNote: draft.isNote && parentId == null, // a sub-task is a task (TSK-004)
          body: body,
          priority: draft.priority,
          estimate: draft.estimate,
          tags: _tagIds(draft.tags),
          parentId: parentId,
          projectId: parentId == null ? _projectOf(draft.project) : _entries[parentId]!.projectId,
        ),
      );
    }
    _write(
      next,
      created: [
        for (final id in [...projects.keys, ...tags.keys])
          if (!known.contains(id)) id,
      ],
      unarchived: hidden.difference(archived),
    );
  }

  String? _projectOf(String? text) {
    if (text == null) return null;
    final name = text.trim(), id = idOfName(projects, name) ?? _nextId();
    projects.putIfAbsent(id, () => name);
    archived.remove(id); // the preview has said so (TSK-005)
    return id;
  }

  /// The ids of these tags, the known ones whatever their case (TSK-006).
  List<String> _tagIds(Iterable<String> names) =>
      {for (final name in names) idOfName(tags, name) ?? _newTag(name)}.toList();

  String _newTag(String name) {
    final id = _nextId();
    tags[id] = name;
    return id;
  }

  /// Writes the entries as one action, which [undo] takes back, and runs a pass over them.
  void _write(Iterable<Entry> changed, {List<String> created = const [], Set<String> unarchived = const {}}) {
    _didIt = _wasRefused = false;
    if (changed.isEmpty) return;
    _action++;
    final told = _events.length;
    for (final entry in changed) {
      _tell(entry.id, now, changesOf(_entries[entry.id], entry));
    }
    _undo = (
      events: [for (final event in _events.skip(told)) event.id],
      before: {for (final entry in changed) entry.id: _entries[entry.id]},
      after: {for (final entry in changed) entry.id: entry.task},
      created: created,
      unarchived: unarchived,
    );
    for (final entry in changed) {
      _entries[entry.id] = _passed(entry);
    }
    _changed();
  }

  void _tell(String item, DateTime at, Iterable<Change> changes) =>
      _events.addAll([for (final change in changes) ItemEvent(_nextId(), item: item, at: at, change: change)]);

  bool get canUndo => _undo != null;

  /// The number of the last action. An offer of Undo that is still on the screen keeps the one it was made for.
  int get action => _action;
  int _action = 0;

  /// Takes back the last action, or nothing when that is not [only] any more.
  void undo([int? only]) {
    final undo = _undo;
    if (undo == null || (only != null && only != _action)) return;
    _undo = null;
    _withdrawn.addAll(undo.events);
    for (final MapEntry(key: id, value: before) in undo.before.entries) {
      final entry = _entries[id];
      if (before == null || entry == null) {
        _entries.remove(id);
        continue;
      }
      final (task, runs) = TaskUndo(
        before: before.task,
        after: undo.after[id]!,
        runs: before.runs,
      ).apply(entry.task, entry.runs, now: now);
      _entries[id] = _passed(before.copyWith(task: task, runs: runs));
    }
    _withdrawn.addAll(undo.created);
    undo.created.forEach(projects.remove);
    undo.created.forEach(tags.remove);
    archived.addAll(undo.unarchived);
    _changed();
  }

  /// The entry after a scheduler pass (REM-003). New runs get their id here, as the database will do.
  Entry _passed(Entry entry) {
    if (entry.isNote) return entry;
    return entry.copyWith(
      runs: [
        for (final run in _rules(entry).pass(entry.runs))
          run.id != null
              ? run
              : Run(
                  id: _nextId(),
                  reminder: run.reminder,
                  key: run.key,
                  scheduledAt: run.scheduledAt,
                  level: run.level,
                  promise: run.promise,
                  chainStart: run.chainStart,
                  posted: run.posted,
                ),
      ],
    );
  }

  void _passAll() {
    final due = [
      for (final entry in _entries.values)
        if (isPurgeDue(entry, now)) entry.id,
    ];
    // An older Undo could bring back something that hangs on what goes now.
    if (due.any((id) => !_entries[id]!.isErased)) _undo = null;
    _purge(due);
    _entries.updateAll((_, entry) => entry.deletedAt == null ? _passed(entry) : entry);
  }

  Entry? _leftOf(String id) => leftOf(_entries[id]!, now: now, zone: zone, dayStart: setting(Setting.dayStart));

  /// Whether reminders of the item stay for the scores when it is deleted for good.
  bool stillCounts(String id) => _entries.containsKey(id) && _leftOf(id) != null;

  void _purge(List<String> ids) {
    if (ids.isEmpty) return;
    for (final id in ids) {
      final left = _leftOf(id);
      left == null ? _entries.remove(id) : _entries[id] = left;
    }
    _entries.updateAll((_, entry) => ids.contains(entry.parentId) ? entry.copyWith(parentId: (null,)) : entry);
  }

  /// There is no way back, so the screen asks first (TSK-014).
  void deleteForever(String id) {
    _didIt = _wasRefused = false;
    if (_entries[id]?.deletedAt == null) return;
    _undo = null;
    _purge([id]);
    _changed();
  }

  Entry _closed(Entry entry, RunEnd end) => entry.copyWith(
    task: entry.task.copyWith(open: false, updatedAt: _editTime(entry)),
    runs: _rules(entry).end(entry.runs, end),
  );

  /// A note goes by its last edit, which going to Trash and coming back is not (NTE-004).
  DateTime _editTime(Entry entry) => entry.isNote ? entry.task.updatedAt : now;

  ItemTree get _tree => ItemTree([
    for (final entry in _entries.values)
      TreeItem(
        id: entry.id,
        parentId: entry.parentId,
        projectId: entry.projectId,
        isOpen: entry.completedAt == null && !entry.isDropped,
        isNote: entry.isNote,
        deletedAt: entry.deletedAt,
      ),
  ]);

  /// The open sub-tasks of these tasks that are not among them: closing the tasks asks about them (TSK-004).
  int openSubtasksOf(Iterable<String> ids) => {
    for (final id in ids)
      for (final sub in _tree.openSubtasks(id))
        if (!ids.contains(sub.id)) sub.id,
  }.length;

  /// Completes the task and, when [all] is set, its open sub-tasks with it (TSK-004).
  void complete(String id, {bool all = false}) => completeAll([id], subtasks: all);

  /// Several at once are one action with one Undo (TSK-010).
  void completeAll(Iterable<String> ids, {bool subtasks = false}) => _write([
    for (final entry in _open(ids, subtasks: subtasks)) _closed(entry, RunEnd.done).copyWith(completedAt: (now,)),
  ]);

  /// Closes the task without its being done, with its open sub-tasks when [all] is set (TSK-003, TSK-004).
  void drop(String id, {bool all = false}) => _write([
    for (final entry in _open([id], subtasks: all)) _closed(entry, RunEnd.drop).copyWith(isDropped: true),
  ]);

  /// Those that are open still: one can have been closed meanwhile, on its notification for one.
  Iterable<Entry> _open(Iterable<String> ids, {required bool subtasks}) => {
    for (final id in ids)
      if (_entries[id]!.isOpen) ...[
        id,
        if (subtasks)
          for (final item in _tree.openSubtasks(id)) item.id,
      ],
  }.map((id) => _entries[id]!);

  void reopen(String id) {
    final entry = _entries[id]!;
    _write([
      entry.copyWith(
        completedAt: (null,),
        isDropped: false,
        task: entry.task.copyWith(open: true, updatedAt: now),
      ),
    ]);
  }

  void delete(String id) => deleteAll([id]);

  void deleteAll(Iterable<String> ids) {
    final at = now; // the same for all, for it tells what comes back together (TSK-004)
    _write([
      for (final id in {
        for (final id in ids)
          for (final item in _tree.delete(id, at)) item.id,
      })
        _closed(_entries[id]!, RunEnd.changed).copyWith(deletedAt: (at,)),
    ]);
  }

  void restore(String id) => _write([
    for (final item in _tree.restore(id, deletedProjects: _deletedProjects))
      _entries[item.id]!.copyWith(
        deletedAt: (null,),
        projectId: (item.projectId,),
        parentId: (item.parentId,),
        task: _entries[item.id]!.task.copyWith(open: item.isOpen, updatedAt: _editTime(_entries[item.id]!)),
      ),
  ]);

  void moveTo(String id, String? projectId) => moveAllTo([id], projectId);

  void moveAllTo(Iterable<String> ids, String? projectId) => _write([
    for (final item in _tree.moveAllTo(ids, projectId))
      _entries[item.id]!.copyWith(projectId: (item.projectId,), parentId: (item.parentId,)),
  ]);

  /// The row at [from] of a list, shown as [ids], is dropped so that it then stands at [to] (TSK-011, DAT-009).
  void reorder(List<String> ids, int from, int to) => _write([
    for (final MapEntry(key: row, value: key) in keysAfterMove(
      [for (final id in ids) _entries[id]!.sortKey],
      from,
      to,
    ).entries)
      _entries[ids[row]]!.copyWith(sortKey: key),
  ]);

  void detach(String id) =>
      _write([for (final item in _tree.detach(id)) _entries[item.id]!.copyWith(parentId: (item.parentId,))]);

  Set<String> get _deletedProjects => {
    for (final entry in _entries.values)
      if (entry.projectId case final id? when !projects.containsKey(id)) id,
  };

  /// The names of the tags of an item, in the order in which it got them.
  List<String> tagNames(Entry entry) => [for (final id in entry.tags) ?tags[id]];

  void addTag(String id, String name) {
    final entry = _entries[id]!, known = tags.length;
    final tag = _tagIds([name]).single;
    _write(
      [
        entry.copyWith(tags: {...entry.tags, tag}.toList()),
      ],
      created: [if (tags.length > known) tag],
    );
  }

  void removeTag(String id, String tag) => _write([
    _entries[id]!.copyWith(tags: [..._entries[id]!.tags.where((other) => other != tag)]),
  ]);

  String addProject(String name) {
    final id = _projectOf(name)!;
    _changedPlaces();
    return id;
  }

  void renameTag(String id, String name) => _rename(tags, id, name);
  void renameProject(String id, String name) => _rename(projects, id, name);

  void _rename(Map<String, String> names, String id, String name) {
    names[id] = name.trim();
    _changedPlaces();
  }

  void setColor(String projectId, ProjectColor color) {
    colors[projectId] = color;
    _changedPlaces();
  }

  /// A change of a project or tag has no Undo, and an older one would take back something else.
  void _changedPlaces() {
    _undo = null;
    _changed();
  }

  /// Off every item, those in Trash too. The screen asks first (TSK-006).
  void deleteTag(String id) {
    _undo = null;
    tags.remove(id);
    _entries.updateAll(
      (_, entry) =>
          entry.tags.contains(id) ? entry.copyWith(tags: [...entry.tags.where((other) => other != id)]) : entry,
    );
    _changed();
  }

  /// With its items to Trash, or leaves them in the Inbox. The screen asks first (TSK-005).
  void deleteProject(String id, {required bool deleteItems}) {
    final at = now;
    final items = [
      for (final item in _tree.deleteProject(id, at, deleteItems: deleteItems))
        if (deleteItems)
          _closed(_entries[item.id]!, RunEnd.changed).copyWith(deletedAt: (at,))
        else
          _entries[item.id]!.copyWith(projectId: (null,)),
    ];
    projects.remove(id);
    archived.remove(id);
    colors.remove(id);
    items.isEmpty ? _changed() : _write(items);
    _undo = null;
  }

  void setArchived(String projectId, {required bool value}) {
    value ? archived.add(projectId) : archived.remove(projectId);
    _changedPlaces();
  }

  void edit(String id, {String? title, String? body, int? priority}) {
    final entry = _entries[id]!;
    _write([
      entry.copyWith(
        title: title,
        body: body,
        priority: priority,
        // The time that the list of notes goes by; for a task it is part of the reminder rules (REM-003).
        task: entry.isNote ? entry.task.copyWith(updatedAt: now) : null,
      ),
    ]);
  }

  void setEstimate(String id, int? minutes) => _write([_entries[id]!.copyWith(estimate: (minutes,))]);

  void setLevel(String id, NagLevel level) {
    final entry = _entries[id]!;
    final (task, runs) = _edit(entry).level(level);
    _write([entry.copyWith(task: task, runs: runs)]);
  }

  /// A second task like this one, open, with its open sub-tasks and with reminders of its own (UIX-005).
  void duplicate(String id) {
    final entry = _entries[id]!, copy = _nextId();
    var last = _lastKey;
    Entry copied(Entry entry, String id, String? parentId) => Entry(
      id: id,
      title: entry.title,
      body: entry.body,
      sortKey: last = keyBetween(last, null),
      priority: entry.priority,
      estimate: entry.estimate,
      tags: entry.tags,
      projectId: entry.projectId,
      parentId: parentId,
      task: RemindedTask(
        updatedAt: now,
        dueDate: entry.task.dueDate,
        dueMinute: entry.task.dueMinute,
        dueZone: entry.task.dueZone,
        level: entry.task.level,
        reminders: [for (final reminder in entry.task.reminders) reminder.stamped(now, id: _nextId())],
      ),
    );
    _write([
      copied(entry, copy, _openParent(entry)?.id), // none is made under a closed task (DAT-010)
      for (final sub in subtasks(id))
        if (sub.isOpen) copied(sub, _nextId(), copy),
    ]);
  }

  void setDue(String id, DateTime? date, int? minute) => _write([_withDue(_entries[id]!, date, minute)]);

  Entry _withDue(Entry entry, DateTime? date, int? minute) {
    final (task, runs) = _edit(entry)
        .due(date, minute, automatic: setting(Setting.autoReminderTimed) ? _nextId() : null);
    return entry.copyWith(task: task, runs: runs);
  }

  /// One of the days of Reschedule; the time of day stays (TSK-010).
  void moveToDay(String id, DateTime day) => moveAllToDay([id], day);

  void moveAllToDay(Iterable<String> ids, DateTime day) => _moveAll(ids, (entry) => days.dueDateOn(day, listed(entry)));

  /// The calendar date as it is.
  void moveAllToDate(Iterable<String> ids, DateTime date) => _moveAll(ids, (_) => date);

  /// Those that stand there already are left alone.
  void _moveAll(Iterable<String> ids, DateTime Function(Entry) dateOf) => _write([
    for (final entry in _open(ids, subtasks: false))
      if (dateOf(entry) case final date when date != entry.task.dueDate) _withDue(entry, date, entry.task.dueMinute),
  ]);

  TaskEdit _edit(Entry entry) => TaskEdit(entry.task, entry.runs, zone: zone, now: now);

  void addReminder(String id, int offsetMin) =>
      _setReminders(id, (reminders) => [...reminders, TimedReminder.relative(_nextId(), offsetMin, updatedAt: now)]);

  /// At a date and time of its own, which a new due leaves alone.
  void addReminderAt(String id, DateTime wall) =>
      _setReminders(id, (reminders) => [...reminders, TimedReminder.absolute(_nextId(), wall, updatedAt: now)]);

  void setReminderLevel(String id, String reminder, NagLevel? level) => _setReminders(
    id,
    (reminders) => [for (final other in reminders) other.id == reminder ? other.withLevel(level) : other],
  );

  void removeReminder(String id, String reminder) =>
      _setReminders(id, (reminders) => [...reminders.where((other) => other.id != reminder)]);

  void _setReminders(String id, List<TimedReminder> Function(List<TimedReminder>) change) {
    final entry = _entries[id]!;
    final (task, runs) = _edit(entry).reminders(change(entry.task.reminders));
    _write([entry.copyWith(task: task, runs: runs)]);
  }

  // Time -------------------------------------------------------------------------------------------------------------

  /// Moves the clock of the example ahead. Each reminder on the way comes at its time, one after the other.
  void skip(Duration time) {
    final end = now.add(time);
    for (var steps = 0; steps < 1000; steps++) {
      final next = _next;
      if (next == null || next.isAfter(end)) break;
      if (next.isAfter(now)) ahead += next.difference(now);
      _ring();
    }
    if (end.isAfter(now)) ahead += end.difference(now);
    tick();
  }

  /// Up to the next reminder that has not come yet, if there is one.
  void skipToNext() {
    final next = _next;
    if (next != null) skip(next.isAfter(now) ? next.difference(now) : Duration.zero);
  }

  bool get hasNext => _next != null;

  DateTime? get _next => _entries.values
      .expand((entry) => entry.runs)
      .where((run) => run.isLive && run.posted != true)
      .map((run) => run.start)
      .fold(null, (first, start) => first == null || start.isBefore(first) ? start : first);

  /// Marks the reminders whose time has come, as native code will do when it posts them.
  void _ring() {
    for (final entry in [..._entries.values]) {
      final due = entry.runs.where((run) => run.isLive && run.posted != true && !run.start.isAfter(now)).toSet();
      if (due.isEmpty) continue;
      _rings.add(entry.title);
      _entries[entry.id] = _passed(
        entry.copyWith(runs: [for (final run in entry.runs) due.contains(run) ? run.copyWith(posted: true) : run]),
      );
    }
  }

  /// Called every few seconds, so that the lists follow the time.
  void tick() {
    if (isExample) _ring();
    _passAll();
    _changed();
  }

  /// The titles that would have rung since the last call.
  List<String> takeRings() {
    final rings = [..._rings];
    _rings.clear();
    return rings;
  }

  // Keeping --------------------------------------------------------------------------------------------------------------

  /// What the history learns, and what it forgets, with the next save.
  final _events = <ItemEvent>[];
  final _withdrawn = <String>[];

  bool _refused = false;

  /// Whether the last action changed something and is saved; else there is nothing to report.
  bool get didIt => _didIt;
  bool _didIt = false;

  /// Whether the last action could not be stored, as opposed to having had nothing to do.
  bool get wasRefused => _wasRefused;
  bool _wasRefused = false;

  /// Whether a change could not be stored, once. It was taken back, so that the screen never shows what is not kept.
  bool takeRefused() {
    final refused = _refused;
    _refused = false;
    return refused;
  }

  Saved? _good;

  Saved get _state => Saved(
    entries: [..._entries.values],
    projects: {...projects},
    archived: {...archived},
    colors: {...colors},
    tags: {...tags},
    settings: {..._rows},
    allDayChanged: _allDayChanged,
  );

  /// After every change: keeps it, hands the phone what that changes for it, and shows it.
  void _changed() {
    _didIt = _keep();
    _wasRefused = !_didIt;
    if (_didIt && _phoneText(_planned) != _handed) refresh().ignore();
    notifyListeners();
  }

  bool _keep([List<InboxAction> actions = const []]) {
    final storage = this.storage;
    final events = [..._events], withdrawn = [..._withdrawn];
    _events.clear();
    _withdrawn.clear();
    if (storage == null) return true;
    final state = _state;
    try {
      storage.save(state, now: now, actions: actions, events: events, withdrawn: withdrawn);
      _good = state;
      return true;
    } on StorageFailure {
      final good = _good!;
      _entries
        ..clear()
        ..addEntries([for (final entry in good.entries) MapEntry(entry.id, entry)]);
      projects
        ..clear()
        ..addAll(good.projects);
      archived
        ..clear()
        ..addAll(good.archived);
      colors
        ..clear()
        ..addAll(good.colors);
      tags
        ..clear()
        ..addAll(good.tags);
      _rows
        ..clear()
        ..addAll(good.settings);
      _allDayChanged = good.allDayChanged;
      _undo = null;
      _refused = true;
      return false;
    }
  }

  // The phone ------------------------------------------------------------------------------------------------------------

  /// Whether the phone did not take the reminders, so that they may not ring.
  bool notArmed = false;
  SchedulerHealth? _health;
  String? _opened, _handed;
  Future<void>? _refreshing;
  bool _again = false;

  /// The second line of a notification, in the language of the app.
  String Function(Entry entry, Run run) _describe = (_, _) => '';

  /// The first thing that stands in the way of a reminder (REM-016). The self-test has no screen yet.
  FixIt? get obstacle =>
      _health == null ? null : fixIt(_health!, testedBuild: _health!.build, lastTest: SelfTest.passed);

  /// From the first screen on: the phone tells what happens, and learns what is planned.
  Future<void> start(String Function(Entry entry, Run run) describe) async {
    _describe = describe;
    final phone = this.phone;
    if (phone == null) return;
    phone.listen(
      onChange: () => refresh().ignore(),
      onOpen: (item) {
        _opened = item;
        notifyListeners();
      },
    );
    await refresh();
    _opened ??= await phone.openedItem();
    notifyListeners();
  }

  /// The item that a notification asks for, once, if it can be opened.
  String? takeOpened() {
    final item = _entries[_opened];
    _opened = null;
    return item?.deletedAt == null ? item?.id : null;
  }

  String? titleOfRun(String id) =>
      _entries.values.where((entry) => !entry.isErased && entry.runs.any((run) => run.id == id)).firstOrNull?.title;

  /// Ends when nothing more is on its way to the phone.
  Future<void> get settled async {
    while (_refreshing != null) {
      await _refreshing;
    }
  }

  /// On start, on resume, after a press outside the app and after a change of what rings (REM-007): drains, runs a pass
  /// and hands over the plans. One at a time; what comes meanwhile runs after it.
  Future<void> refresh() {
    if (phone == null) return Future.value();
    _again = true;
    return _refreshing ??= _refreshAll().whenComplete(() => _refreshing = null);
  }

  Future<void> _refreshAll() async {
    try {
      while (_again) {
        _again = false;
        await _refreshOnce(phone!);
      }
      notArmed = false;
    } catch (_) {
      notArmed = true;
      _handed = null;
      rethrow;
    } finally {
      notifyListeners();
    }
  }

  Future<void> _refreshOnce(Phone phone) async {
    zone = await phone.zone();
    _health = await phone.health();
    final states = await phone.runs(), actions = await phone.inbox();
    _drain(states, actions);
    _passAll();
    if (!_keep([
      for (final action in actions)
        if (!_appliedBefore.contains(action.id)) action,
    ])) {
      throw StateError('not stored'); // not shown: ends in notArmed
    }
    await phone.acknowledge([for (final action in actions) action.id]);
    final planned = _planned;
    await phone.sync(planned, _phoneSettings);
    _handed = _phoneText(planned);
  }

  var _appliedBefore = <String>{};

  void _drain(List<PhoneRun> states, List<InboxAction> actions) {
    _appliedBefore = storage?.applied([for (final action in actions) action.id]) ?? {};
    var drain = Drain(
      {
        for (final entry in _entries.values)
          if (!entry.isNote) entry.id: DrainedItem(task: entry.task, runs: entry.runs, completedAt: entry.completedAt),
      },
      zone: zone,
      settings: _runSettings,
      applied: _appliedBefore,
    ).adopt([for (final state in states) state.run]);
    final pressed = <String>{};
    for (final action in actions) {
      final DrainEffect effect;
      (drain, effect) = drain.apply(action);
      if (effect == DrainEffect.completed) {
        _tell(action.item!, action.at, const [(kind: EventKind.completed, from: null, to: null)]);
        pressed.add(action.item!);
      } else if (effect == DrainEffect.snoozed) {
        final item = drain.items.entries.firstWhere((item) => item.value.runs.any((run) => run.id == action.run));
        _tell(item.key, action.at, const [snoozedOutside]);
        pressed.add(item.key);
      }
    }
    // That came later than what Undo would take back on the same item.
    if (pressed.any((id) => _undo?.before.containsKey(id) ?? false)) _undo = null;
    final posted = {for (final state in states) state.run.id: state.posted};
    for (final MapEntry(key: id, value: item) in drain.items.entries) {
      _entries[id] = _entries[id]!.copyWith(
        task: item.task,
        completedAt: (item.completedAt,),
        runs: [for (final run in item.runs) run.isLive ? run.copyWith(posted: posted[run.id]) : run],
      );
    }
  }

  List<PlannedRun> get _planned => [
    for (final entry in _entries.values)
      if (entry.isOpen)
        for (final run in entry.runs)
          if (run.isLive)
            PlannedRun(
              id: run.id!,
              item: entry.id,
              title: entry.title,
              detail: _describe(entry, run),
              level: run.level,
              plan: _chain(entry, run),
              snoozeCount: run.snoozeCount,
            ),
  ];

  PhoneSettings get _phoneSettings => (
    language: language.name,
    quietStart: Setting.quietStart.write(setting(Setting.quietStart)),
    quietEnd: Setting.quietEnd.write(setting(Setting.quietEnd)),
  );

  String _phoneText(List<PlannedRun> planned) => [_phoneSettings, for (final run in planned) run.signature].join('\n');

  void clear() {
    _entries.clear();
    projects.clear();
    archived.clear();
    colors.clear();
    tags.clear();
    _rings.clear();
    _undo = null;
    ahead = Duration.zero;
    notifyListeners();
  }
}

typedef _Undo = ({
  Map<String, Entry?> before,
  Map<String, RemindedTask> after,
  List<String> created,
  Set<String> unarchived,
  List<String> events,
});
