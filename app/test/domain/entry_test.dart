import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/entry.dart';
import 'package:nagdone/domain/runs.dart';

void main() {
  final now = DateTime.utc(2026, 12, 2, 10);

  test('TSK-001: an entry is open until it is completed or in the trash, and can be opened again', () {
    final entry = Entry(
      id: 'a',
      title: 'a',
      sortKey: 'V',
      task: RemindedTask(updatedAt: now),
    );
    final done = entry.copyWith(completedAt: (now,)), gone = entry.copyWith(deletedAt: (now,));
    expect([entry.isOpen, done.isOpen, gone.isOpen], [true, false, false]);
    expect(done.copyWith(completedAt: (null,)).isOpen, isTrue);
    expect(gone.copyWith(title: 'b').isOpen, isFalse);
    final dropped = entry.copyWith(isDropped: true);
    expect(
      [dropped.isOpen, dropped.copyWith(title: 'b').isOpen, dropped.copyWith(isDropped: false).isOpen],
      [false, false, true],
    );
  });
}
