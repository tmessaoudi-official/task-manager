import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/entry.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/purge.dart';
import 'package:nagdone/domain/runs.dart';
import 'package:timezone/timezone.dart' show UTC;

void main() {
  final now = DateTime.utc(2026, 12, 27, 10);
  Run run(String id, {int daysAgo = 1, RunOutcome? outcome = RunOutcome.kept, bool promise = true}) => Run(
    id: id,
    reminder: 'r$id',
    key: id,
    scheduledAt: now.subtract(Duration(days: daysAgo)),
    level: NagLevel.nudge,
    promise: promise,
    outcome: outcome,
  );
  Entry deleted(List<Run> runs, {int daysAgo = 40}) => Entry(
    id: 'i',
    title: 'call mum',
    body: 'her number',
    sortKey: 'V',
    tags: const ['family'],
    projectId: 'p',
    parentId: 'parent',
    runs: runs,
    task: RemindedTask(
      updatedAt: now,
      dueDate: DateTime.utc(2026, 12, 20),
      open: false,
      reminders: [
        for (final id in ['ra', 'rb', 'other']) TimedReminder.relative(id, 0, updatedAt: now),
      ],
    ),
    deletedAt: now.subtract(Duration(days: daysAgo)),
  );
  Entry? left(Entry entry) => leftOf(entry, now: now, zone: UTC, dayStart: 0);

  test('DAT-005: an item without a reminder that counts goes as a whole', () {
    expect(left(deleted([])), isNull);
    expect(left(deleted([run('a', outcome: RunOutcome.cancelled)])), isNull);
    expect(left(deleted([run('a', promise: false)])), isNull);
    expect(left(deleted([run('a', outcome: null)])), isNull);
  });

  test('DAT-005: what the scores read stays, without a word of the text', () {
    final rest = left(deleted([run('a'), run('b', outcome: RunOutcome.cancelled)]))!;
    expect([rest.title, rest.body, rest.tags, rest.projectId, rest.parentId], ['-', '', isEmpty, null, null]);
    expect([for (final run in rest.runs) run.id], ['a']);
    expect([for (final reminder in rest.task.reminders) reminder.id], ['ra']);
    expect([rest.isErased, rest.isOpen, rest.task.open], [true, false, false]);
    expect(left(rest)!.runs, hasLength(1), reason: 'and stays the same when it is asked again');
  });

  test('DAT-005: 90 logical days, today included, and then the last trace goes', () {
    expect(left(deleted([run('a', daysAgo: 89)])), isNotNull);
    expect(left(deleted([run('a', daysAgo: 90)])), isNull);
    final early = Run(
      id: 'a',
      reminder: 'ra',
      key: 'a',
      scheduledAt: DateTime.utc(2026, 9, 29, 3),
      level: NagLevel.nudge,
      promise: true,
      outcome: RunOutcome.kept,
    );
    expect(left(deleted([early])), isNotNull);
    expect(
      leftOf(deleted([early]), now: now, zone: UTC, dayStart: 4 * 60),
      isNull,
      reason: 'still the 28th',
    );
  });

  test('DAT-005: only what has no day left in Trash is due', () {
    expect(isPurgeDue(deleted([], daysAgo: 29), now), isFalse);
    expect(isPurgeDue(deleted([], daysAgo: 30), now), isTrue);
    expect(isPurgeDue(deleted([]).copyWith(deletedAt: (null,)), now), isFalse);
    expect(isPurgeDue(left(deleted([run('a')]))!, now), isTrue);
  });
}
