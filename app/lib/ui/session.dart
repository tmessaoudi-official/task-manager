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
  List<Entry> get inbox => [
    ..._sorted((entry) => entry.projectId == null && entry.isOpen && !_isUnderOpen(entry)).reversed,
  ];

  bool _isUnderOpen(Entry entry) => _entries[entry.parentId]?.isOpen ?? false;
  List<Entry> get notes => _sorted((entry) => entry.isNote);
  List<Entry> get done =>
      _sorted((entry) => entry.completedAt != null)..sort((a, b) => b.completedAt!.compareTo(a.completedAt!));
  List<Entry> get dropped =>
      _sorted((entry) => entry.isDropped)..sort((a, b) => b.task.updatedAt.compareTo(a.task.updatedAt));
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

  String _nextId() => isExample ? '${++_ids}'.padLeft(6, '0') : newId(now);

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
    final told = _events.length;
    for (final entry in changed) {
      _tell(entry.id, now, changesOf(_entries[entry.id], entry));
    }
    _undo = (
      events: [for (final event in _events.skip(told)) event.id],
      before: {for (final entry in changed) entry.id: _entries[entry.id]},
      after: {for (final entry in changed) entry.id: entry.task},
      projects: projects ?? {...this.projects},
    );
    for (final entry in changed) {
      _entries[entry.id] = _passed(entry);
    }
    _changed();
  }

  void _tell(String item, DateTime at, Iterable<Change> changes) =>
      _events.addAll([for (final change in changes) ItemEvent(_nextId(), item: item, at: at, change: change)]);

  bool get canUndo => _undo != null;

  void undo() {
    final undo = _undo;
    if (undo == null) return;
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
    projects.removeWhere((id, _) => !undo.projects.containsKey(id));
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
    _purge([
      for (final entry in _entries.values)
        if (isPurgeDue(entry, now)) entry.id,
    ]);
    _entries.updateAll((_, entry) => entry.deletedAt == null ? _passed(entry) : entry);
  }

  Entry? _leftOf(String id) => leftOf(_entries[id]!, now: now, zone: zone, dayStart: setting(Setting.dayStart));

  /// Whether reminders of the item stay for the scores when it is deleted for good.
  bool stillCounts(String id) => _leftOf(id) != null;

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
    _undo = null;
    _purge([id]);
    _changed();
  }

  Entry _closed(Entry entry, RunEnd end) => entry.copyWith(
    task: entry.task.copyWith(open: false, updatedAt: now),
    runs: _rules(entry).end(entry.runs, end),
  );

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

  int openSubtasks(String id) => _tree.openSubtasks(id).length;

  /// Completes the task and, when [all] is set, its open sub-tasks with it (TSK-004).
  void complete(String id, {bool all = false}) => _write([
    for (final entry in _withSubtasks(id, all: all)) _closed(entry, RunEnd.done).copyWith(completedAt: (now,)),
  ]);

  /// Closes the task without its being done, with its open sub-tasks when [all] is set (TSK-003, TSK-004).
  void drop(String id, {bool all = false}) =>
      _write([for (final entry in _withSubtasks(id, all: all)) _closed(entry, RunEnd.drop).copyWith(isDropped: true)]);

  Iterable<Entry> _withSubtasks(String id, {required bool all}) => [
    _entries[id]!,
    if (all)
      for (final item in _tree.openSubtasks(id)) _entries[item.id]!,
  ];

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

  void delete(String id) => _write([
    for (final item in _tree.delete(id, now)) _closed(_entries[item.id]!, RunEnd.changed).copyWith(deletedAt: (now,)),
  ]);

  void restore(String id) => _write([
    for (final item in _tree.restore(id))
      _entries[item.id]!.copyWith(
        deletedAt: (null,),
        projectId: (item.projectId,),
        parentId: (item.parentId,),
        task: _entries[item.id]!.task.copyWith(open: item.isOpen, updatedAt: now),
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
    _changed();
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
    settings: {..._rows},
    allDayChanged: _allDayChanged,
  );

  /// After every change: keeps it, hands the phone what that changes for it, and shows it.
  void _changed() {
    if (_keep() && _phoneText(_planned) != _handed) refresh().ignore();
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
    // What was pressed outside came later than what Undo would take back.
    if (actions.any((action) => !_appliedBefore.contains(action.id))) _undo = null;
    for (final action in actions) {
      final DrainEffect effect;
      (drain, effect) = drain.apply(action);
      if (effect == DrainEffect.completed) {
        _tell(action.item!, action.at, const [(kind: EventKind.completed, from: null, to: null)]);
      } else if (effect == DrainEffect.snoozed) {
        final item = drain.items.entries.firstWhere((item) => item.value.runs.any((run) => run.id == action.run));
        _tell(item.key, action.at, const [snoozedOutside]);
      }
    }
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
    _rings.clear();
    _undo = null;
    ahead = Duration.zero;
    notifyListeners();
  }
}

typedef _Undo = ({
  Map<String, Entry?> before,
  Map<String, RemindedTask> after,
  Map<String, String> projects,
  List<String> events,
});
