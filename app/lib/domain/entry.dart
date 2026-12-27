import 'runs.dart';

/// A task or a note, with what became of its reminders.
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
    this.isDropped = false,
  });

  final String id, title, sortKey, body;
  final bool isNote;

  /// Closed without being done; it stays in the history (TSK-003).
  final bool isDropped;
  final int priority;
  final int? estimate;

  /// The ids of its tags.
  final List<String> tags;
  final String? projectId, parentId;
  final RemindedTask task;
  final List<Run> runs;
  final DateTime? completedAt, deletedAt;

  bool get isOpen => completedAt == null && deletedAt == null && !isDropped;

  /// Only a row for the scores is left of it (DAT-005).
  bool get isErased => deletedAt?.millisecondsSinceEpoch == 0;

  Entry copyWith({
    String? title,
    String? body,
    String? sortKey,
    int? priority,
    RemindedTask? task,
    List<Run>? runs,
    (DateTime?,)? completedAt,
    (DateTime?,)? deletedAt,
    (String?,)? projectId,
    (String?,)? parentId,
    List<String>? tags,
    (int?,)? estimate,
    bool? isDropped,
  }) => Entry(
    id: id,
    sortKey: sortKey ?? this.sortKey,
    isNote: isNote,
    estimate: estimate == null ? this.estimate : estimate.$1,
    tags: tags ?? this.tags,
    isDropped: isDropped ?? this.isDropped,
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
