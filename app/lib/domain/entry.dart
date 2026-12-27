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
