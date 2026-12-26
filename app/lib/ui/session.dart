import 'package:flutter/foundation.dart';
import 'package:timezone/timezone.dart';

import '../domain/clock.dart';
import '../domain/day_lists.dart';
import '../domain/item_tree.dart';
import '../domain/names.dart';
import '../domain/nag_plan.dart';
import '../domain/quick_add.dart';
import '../domain/runs.dart';
import '../domain/settings.dart';
import '../domain/sort_key.dart';
import '../domain/task_edit.dart';
import '../domain/undo.dart';
import '../domain/zone.dart';

/// A task or a note of the example app, with what became of its reminders.
class Entry {
  const Entry({
    required this.id,
    required this.title,
    required this.sortKey,
    required this.task,
    this.isNote = false,
    this.body = '',
    this.priority = 4,
    this.estimate,
    this.tags = const [],
    this.projectId,
    this.parentId,
    this.runs = const [],
    this.completedAt,
    this.deletedAt,
  });

  final String id, title, sortKey, body;
  final bool isNote;
  final int priority;
  final int? estimate;
  final List<String> tags;
  final String? projectId, parentId;
  final RemindedTask task;
  final List<Run> runs;
  final DateTime? completedAt, deletedAt;

  bool get isOpen => completedAt == null && deletedAt == null;

  Entry copyWith({
    String? title,
    String? body,
    int? priority,
    RemindedTask? task,
    List<Run>? runs,
    (DateTime?,)? completedAt,
    (DateTime?,)? deletedAt,
    (String?,)? projectId,
    (String?,)? parentId,
  }) => Entry(
    id: id,
    sortKey: sortKey,
    isNote: isNote,
    estimate: estimate,
    tags: tags,
    title: title ?? this.title,
    body: body ?? this.body,
    priority: priority ?? this.priority,
    task: task ?? this.task,
    runs: runs ?? this.runs,
    completedAt: completedAt == null ? this.completedAt : completedAt.$1,
    deletedAt: deletedAt == null ? this.deletedAt : deletedAt.$1,
    projectId: projectId == null ? this.projectId : projectId.$1,
    parentId: parentId == null ? this.parentId : parentId.$1,
  );
}

/// What the example app knows, in memory only: it ends with the app, and no reminder ever rings (user ruling of
/// 2026-12-23). The rules are those of `domain`; the database and the alarms of M1 take the place of this class.
class Session extends ChangeNotifier {
  Session({required this.clock, required this.zone});

  final Clock clock;
  final Location zone;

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
    notifyListeners();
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

  Iterable<ListedTask> get _tasks => _present.where((entry) => !entry.isNote).map(listed);
  Map<TodayGroup, List<ListedTask>> get today => days.today(_tasks);
  List<UpcomingGroup> get upcoming => days.upcoming(_tasks);

  List<Entry> _sorted(bool Function(Entry) test) =>
      _present.where(test).toList()
        ..sort((a, b) => a.sortKey == b.sortKey ? a.id.compareTo(b.id) : a.sortKey.compareTo(b.sortKey));

  /// Newest first (TSK-009). A sub-task whose parent is closed is listed as an ordinary row (TSK-004).
  List<Entry> get inbox => [
    ..._sorted((entry) => entry.projectId == null && entry.isOpen && !_isUnderOpen(entry)).reversed,
  ];

  bool _isUnderOpen(Entry entry) => _entries[entry.parentId]?.isOpen ?? false;
  List<Entry> get notes => _sorted((entry) => entry.isNote);
  List<Entry> get done =>
      _sorted((entry) => entry.completedAt != null)..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));
  List<Entry> ofProject(String id) => _sorted((entry) => entry.projectId == id && entry.isOpen && !_isUnderOpen(entry));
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

  /// When the next reminder of the task comes, and the times at which it comes back until it is answered (NAG-003).
  List<DateTime> fires(Entry entry) {
    final run = entry.runs
        .where((run) => run.isLive)
        .fold<Run?>(null, (first, run) => first == null || run.start.isBefore(first.start) ? run : first);
    if (run == null) return const [];
    return [
      for (final fire in planChain(
        run.level,
        run.start,
        quietStart: setting(Setting.quietStart),
        quietEnd: setting(Setting.quietEnd),
        zone: zone,
      ))
        toWall(fire.at, zone),
    ];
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

  String _nextId() => '${++_ids}'.padLeft(6, '0');

  void capture(List<Draft> drafts, {String body = '', String? parentId}) {
    final before = {...projects};
    final next = <Entry>[];
    var last = _entries.values.fold<String?>(
      null,
      (last, entry) => last == null || entry.sortKey.compareTo(last) > 0 ? entry.sortKey : last,
    );
    for (final draft in drafts) {
      last = keyBetween(last, null);
      next.add(
        Entry(
          id: _nextId(),
          title: draft.title,
          sortKey: last,
          task: _taskOf(draft),
          isNote: draft.isNote,
          body: body,
          priority: draft.priority,
          estimate: draft.estimate,
          tags: draft.tags,
          parentId: parentId,
          projectId: parentId == null ? _projectOf(draft.project) : _entries[parentId]!.projectId,
        ),
      );
    }
    _write(next, projects: before);
  }

  String? _projectOf(String? name) {
    if (name == null) return null;
    final id = idOfName(projects, name) ?? _nextId();
    projects.putIfAbsent(id, () => name);
    return id;
  }

  /// Writes the entries as one action, which [undo] takes back, and runs a pass over them.
  void _write(Iterable<Entry> changed, {Map<String, String>? projects}) {
    if (changed.isEmpty) return;
    _undo = (
      before: {for (final entry in changed) entry.id: _entries[entry.id]},
      after: {for (final entry in changed) entry.id: entry.task},
      projects: projects ?? {...this.projects},
    );
    for (final entry in changed) {
      _entries[entry.id] = _passed(entry);
    }
    notifyListeners();
  }

  bool get canUndo => _undo != null;

  void undo() {
    final undo = _undo;
    if (undo == null) return;
    _undo = null;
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
    projects.removeWhere((id, _) => !undo.projects.containsKey(id));
    notifyListeners();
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

  void _passAll() => _entries.updateAll((_, entry) => entry.deletedAt == null ? _passed(entry) : entry);

  Entry _closed(Entry entry, RunEnd end, {bool deleted = false}) => entry.copyWith(
    task: entry.task.copyWith(open: false, updatedAt: now),
    runs: _rules(entry).end(entry.runs, end),
    completedAt: deleted ? null : (now,),
    deletedAt: deleted ? (now,) : null,
  );

  ItemTree get _tree => ItemTree([
    for (final entry in _entries.values)
      TreeItem(
        id: entry.id,
        parentId: entry.parentId,
        projectId: entry.projectId,
        isOpen: entry.completedAt == null,
        isNote: entry.isNote,
        deletedAt: entry.deletedAt,
      ),
  ]);

  int openSubtasks(String id) => _tree.openSubtasks(id).length;

  /// Completes the task and, when [all] is set, its open sub-tasks with it (TSK-004).
  void complete(String id, {bool all = false}) => _write([
    _closed(_entries[id]!, RunEnd.done),
    if (all)
      for (final item in _tree.openSubtasks(id)) _closed(_entries[item.id]!, RunEnd.done),
  ]);

  void reopen(String id) {
    final entry = _entries[id]!;
    _write([
      entry.copyWith(
        completedAt: (null,),
        task: entry.task.copyWith(open: true, updatedAt: now),
      ),
    ]);
  }

  void delete(String id) =>
      _write([for (final item in _tree.delete(id, now)) _closed(_entries[item.id]!, RunEnd.drop, deleted: true)]);

  void restore(String id) => _write([
    for (final item in _tree.restore(id))
      _entries[item.id]!.copyWith(
        deletedAt: (null,),
        projectId: (item.projectId,),
        parentId: (item.parentId,),
        task: _entries[item.id]!.task.copyWith(open: _entries[item.id]!.completedAt == null, updatedAt: now),
      ),
  ]);

  void moveTo(String id, String? projectId) => _write([
    for (final item in _tree.moveTo(id, projectId))
      _entries[item.id]!.copyWith(projectId: (item.projectId,), parentId: (item.parentId,)),
  ]);

  void detach(String id) =>
      _write([for (final item in _tree.detach(id)) _entries[item.id]!.copyWith(parentId: (item.parentId,))]);

  void setArchived(String projectId, {required bool value}) {
    value ? archived.add(projectId) : archived.remove(projectId);
    notifyListeners();
  }

  void edit(String id, {String? title, String? body, int? priority}) =>
      _write([_entries[id]!.copyWith(title: title, body: body, priority: priority)]);

  void setDue(String id, DateTime? date, int? minute) {
    final entry = _entries[id]!;
    final (task, runs) = _edit(entry)
        .due(date, minute, automatic: setting(Setting.autoReminderTimed) ? _nextId() : null);
    _write([entry.copyWith(task: task, runs: runs)]);
  }

  /// One of the days of Reschedule; the time of day stays (TSK-010).
  void moveToDay(String id, DateTime day) {
    final entry = _entries[id]!;
    setDue(id, days.dueDateOn(day, listed(entry)), entry.task.dueMinute);
  }

  TaskEdit _edit(Entry entry) => TaskEdit(entry.task, entry.runs, zone: zone, now: now);

  void addReminder(String id, int offsetMin) =>
      _setReminders(id, (reminders) => [...reminders, TimedReminder.relative(_nextId(), offsetMin, updatedAt: now)]);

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
    _ring();
    _passAll();
    notifyListeners();
  }

  /// The titles that would have rung since the last call.
  List<String> takeRings() {
    final rings = [..._rings];
    _rings.clear();
    return rings;
  }

  void clear() {
    _entries.clear();
    projects.clear();
    archived.clear();
    _rings.clear();
    _undo = null;
    ahead = Duration.zero;
    notifyListeners();
  }
}

typedef _Undo = ({Map<String, Entry?> before, Map<String, RemindedTask> after, Map<String, String> projects});
