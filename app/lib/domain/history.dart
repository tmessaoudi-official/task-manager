import 'entry.dart';

/// What the history of an item tells (`item_events.kind`).
enum EventKind { created, completed, reopened, dropped, rescheduled, skipped, snoozed, converted, restored }

/// What one action did to an item, with the old and the new value where the kind has them.
typedef Change = ({EventKind kind, String? from, String? to});

/// A row of `item_events`.
class ItemEvent {
  const ItemEvent(this.id, {required this.item, required this.at, required this.change});

  final String id, item;
  final DateTime at;
  final Change change;
}

/// A press of the snooze button of a notification (ADP-010).
const Change snoozedOutside = (kind: EventKind.snoozed, from: 'notification', to: '10m');

/// What one action of the user on one item says for its history (TSK-002, TSK-007, TSK-014). Not for an Undo, which
/// takes events back, and not for a pass, which the user does not see.
List<Change> changesOf(Entry? before, Entry after) {
  Change change(EventKind kind, [String? from, String? to]) => (kind: kind, from: from, to: to);
  if (before == null) return [change(EventKind.created)];
  if (after.deletedAt != null) return const [];
  if (before.deletedAt != null) return [change(EventKind.restored)];
  final was = _due(before), due = _due(after);
  return [
    if (was != due) change(EventKind.rescheduled, was, due),
    if (before.isOpen && after.completedAt != null) change(EventKind.completed),
    if (before.isOpen && after.isDropped) change(EventKind.dropped),
    if (!before.isOpen && after.isOpen) change(EventKind.reopened),
  ];
}

/// The due in the clock time of the task; null for none.
String? _due(Entry entry) {
  final date = entry.task.dueDate, minute = entry.task.dueMinute;
  if (date == null) return null;
  final text = date.add(Duration(minutes: minute ?? 0)).toIso8601String();
  return text.substring(0, minute == null ? 10 : 16);
}
