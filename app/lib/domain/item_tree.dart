/// Why an action on parents and sub-tasks was refused (DAT-010, invariant 1).
enum TreeError { unknown, itself, notATask, deleted, parentClosed, parentIsSubtask, hasSubtasks }

class TreeException implements Exception {
  const TreeException(this.error);

  final TreeError error;

  @override
  String toString() => 'TreeException: ${error.name}';
}

/// What the rules below need to know of an item.
class TreeItem {
  const TreeItem({
    required this.id,
    this.parentId,
    this.projectId,
    required this.isOpen,
    required this.isNote,
    this.deletedAt,
  });

  final String id;
  final String? parentId;

  /// Null means the Inbox.
  final String? projectId;
  final bool isOpen, isNote;
  final DateTime? deletedAt;

  TreeItem copyWith({bool? isOpen}) => TreeItem(
    id: id,
    parentId: parentId,
    projectId: projectId,
    isOpen: isOpen ?? this.isOpen,
    isNote: isNote,
    deletedAt: deletedAt,
  );

  TreeItem _under(String? parentId, {required String? projectId}) =>
      TreeItem(id: id, parentId: parentId, projectId: projectId, isOpen: isOpen, isNote: isNote, deletedAt: deletedAt);

  TreeItem _deleted(DateTime? deletedAt) =>
      TreeItem(id: id, parentId: parentId, projectId: projectId, isOpen: isOpen, isNote: isNote, deletedAt: deletedAt);
}

/// Tasks with their sub-tasks, one level deep (TSK-004), in projects (TSK-005). Each action returns the items it changes,
/// to be written in one transaction and undone together.
class ItemTree {
  ItemTree(Iterable<TreeItem> items) : _items = {for (final item in items) item.id: item};

  final Map<String, TreeItem> _items;

  Iterable<TreeItem> get items => _items.values;

  TreeItem operator [](String id) => _items[id] ?? (throw const TreeException(TreeError.unknown));

  /// The tree once [changed] is written.
  ItemTree after(Iterable<TreeItem> changed) => ItemTree([...items, ...changed]);

  Iterable<TreeItem> _subtasks(String id) => items.where((item) => item.parentId == id);

  /// The sub-tasks that completing or dropping the task asks about.
  List<TreeItem> openSubtasks(String id) => [
    for (final sub in _subtasks(id))
      if (sub.isOpen && sub.deletedAt == null) sub,
  ];

  /// To Trash, with all sub-tasks that are not there yet. The same [now] marks what belongs together.
  List<TreeItem> delete(String id, DateTime now) => [
    for (final item in [this[id], ..._subtasks(id)])
      if (item.deletedAt == null) item._deleted(now),
  ];

  /// Out of Trash, with the sub-tasks deleted with it; into the Inbox when the project is gone (TSK-014).
  List<TreeItem> restore(String id, {Set<String> deletedProjects = const {}}) {
    final item = this[id], at = item.deletedAt;
    if (at == null) return const [];
    final parent = item.parentId == null ? null : this[item.parentId!];
    final under = parent == null || parent.deletedAt != null ? null : parent;
    final project = under == null ? item.projectId : under.projectId;
    final home = deletedProjects.contains(project) ? null : project;
    return [
      item._under(under?.id, projectId: home)._deleted(null),
      for (final sub in _subtasks(id))
        if (sub.deletedAt == at) sub._under(id, projectId: home)._deleted(null),
    ];
  }

  /// Into another project, or the Inbox when [projectId] is null. A sub-task moved alone leaves its parent.
  List<TreeItem> moveTo(String id, String? projectId) => moveAllTo([id], projectId);

  /// The same for several selected items (TSK-010). A sub-task selected with its parent stays under it.
  List<TreeItem> moveAllTo(Iterable<String> ids, String? projectId) {
    final selected = ids.toSet();
    return [
      for (final id in selected)
        if (this[id].projectId != projectId && !selected.contains(this[id].parentId)) ...[
          this[id]._under(null, projectId: projectId),
          for (final sub in _subtasks(id)) sub._under(id, projectId: projectId),
        ],
    ];
  }

  /// Makes [id] a sub-task of [parentId]. Sub-tasks that [id] still has in Trash let go of it.
  List<TreeItem> attach(String id, String parentId) {
    final item = this[id], parent = this[parentId];
    final error = switch (null) {
      _ when id == parentId => TreeError.itself,
      _ when item.isNote || parent.isNote => TreeError.notATask,
      _ when item.deletedAt != null || parent.deletedAt != null => TreeError.deleted,
      _ when !parent.isOpen => TreeError.parentClosed,
      _ when parent.parentId != null => TreeError.parentIsSubtask,
      _ when _subtasks(id).any((sub) => sub.deletedAt == null) => TreeError.hasSubtasks,
      _ => null,
    };
    if (error != null) throw TreeException(error);
    if (item.parentId == parentId) return const [];
    return [
      item._under(parentId, projectId: parent.projectId),
      for (final sub in _subtasks(id)) sub._under(null, projectId: sub.projectId),
    ];
  }

  /// Makes a sub-task a task of its own, in the same project.
  List<TreeItem> detach(String id) => [
    if (this[id].parentId != null) this[id]._under(null, projectId: this[id].projectId),
  ];

  /// The items of a project that is being deleted: with it to Trash, or to the Inbox.
  List<TreeItem> deleteProject(String projectId, DateTime now, {required bool deleteItems}) => [
    for (final item in items.where((item) => item.projectId == projectId))
      if (!deleteItems) item._under(item.parentId, projectId: null) else if (item.deletedAt == null) item._deleted(now),
  ];
}

/// The days left, the running one included, before the purge removes an item (TSK-014, DAT-005). The purge asks this too: at 0 it may go.
int daysLeftInTrash(DateTime deletedAt, DateTime now) {
  final left = deletedAt.add(const Duration(days: 30)).difference(now);
  return (left.inMilliseconds / Duration.millisecondsPerDay).ceil().clamp(0, 30);
}

/// Whether Trash lists an item and offers Restore for it.
bool isInTrash(DateTime? deletedAt, DateTime now) => deletedAt != null && daysLeftInTrash(deletedAt, now) > 0;
