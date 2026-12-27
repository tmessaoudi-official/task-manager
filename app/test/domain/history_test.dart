import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/entry.dart';
import 'package:nagdone/domain/history.dart';
import 'package:nagdone/domain/runs.dart';

void main() {
  final now = DateTime.utc(2026, 12, 2, 10);
  Entry entry({
    DateTime? due,
    int? minute,
    DateTime? completed,
    DateTime? deleted,
    bool dropped = false,
    String title = 'call mum',
  }) => Entry(
    id: 'i',
    title: title,
    sortKey: 'V',
    task: RemindedTask(
      updatedAt: now,
      dueDate: due,
      dueMinute: minute,
      open: completed == null && deleted == null && !dropped,
    ),
    completedAt: completed,
    deletedAt: deleted,
    isDropped: dropped,
  );
  final day = DateTime.utc(2026, 12, 28);

  test('TSK-002: what is new, completed and opened again', () {
    expect(changesOf(null, entry()), [(kind: EventKind.created, from: null, to: null)]);
    expect(changesOf(entry(), entry(completed: now)), [(kind: EventKind.completed, from: null, to: null)]);
    expect(changesOf(entry(completed: now), entry()), [(kind: EventKind.reopened, from: null, to: null)]);
    expect(changesOf(entry(), entry(title: 'call dad')), isEmpty);
  });

  test('TSK-003: dropped, opened again, and back from Trash as it was', () {
    expect(changesOf(entry(), entry(dropped: true)), [(kind: EventKind.dropped, from: null, to: null)]);
    expect(changesOf(entry(dropped: true), entry()), [(kind: EventKind.reopened, from: null, to: null)]);
    expect(changesOf(entry(dropped: true, deleted: now), entry(dropped: true)), [
      (kind: EventKind.restored, from: null, to: null),
    ]);
  });

  test('TSK-014: Trash is no event of its own, coming back is one, whatever the state of the task', () {
    expect(changesOf(entry(), entry(deleted: now)), isEmpty);
    expect(changesOf(entry(completed: now), entry(deleted: now)), isEmpty);
    expect(changesOf(entry(deleted: now), entry(deleted: now, title: 'moved with its parent')), isEmpty);
    expect(changesOf(entry(deleted: now), entry()), [(kind: EventKind.restored, from: null, to: null)]);
    expect(changesOf(entry(deleted: now, completed: now), entry(completed: now)), [
      (kind: EventKind.restored, from: null, to: null),
    ]);
  });

  test('TSK-007: another date or time is told with the old and the new one', () {
    Change moved(String? from, String? to) => (kind: EventKind.rescheduled, from: from, to: to);
    expect(changesOf(entry(due: day), entry(due: day, minute: 9 * 60 + 5)), [moved('2026-12-28', '2026-12-28T09:05')]);
    expect(changesOf(entry(due: day), entry(due: DateTime.utc(2027))), [moved('2026-12-28', '2027-01-01')]);
    expect(changesOf(entry(), entry(due: day)), [moved(null, '2026-12-28')]);
    expect(changesOf(entry(due: day, minute: 0), entry()), [moved('2026-12-28T00:00', null)]);
  });
}
