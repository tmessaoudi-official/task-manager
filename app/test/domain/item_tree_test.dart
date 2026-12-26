import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/item_tree.dart';

final _day1 = DateTime.utc(2026, 12), _day2 = DateTime.utc(2026, 12, 2);

TreeItem item(String id, {String? under, String? project, bool open = true, bool note = false, DateTime? deleted}) =>
    TreeItem(id: id, parentId: under, projectId: project, isOpen: open, isNote: note, deletedAt: deleted);

/// `b<p:garden` is b under p in the project garden; `!` in front means deleted. In the order of the ids.
String show(Iterable<TreeItem> items) => ([
  for (final item in items)
    '${item.deletedAt == null ? '' : '!'}${item.id}'
        '${item.parentId == null ? '' : '<${item.parentId}'}'
        '${item.projectId == null ? '' : ':${item.projectId}'}',
]..sort()).join(' ');

Matcher refuses(TreeError error) => throwsA(isA<TreeException>().having((e) => e.error, 'error', error));

void main() {
  /// Task p in the garden with an open, a done and an earlier deleted sub-task, and a task of its own.
  final family = ItemTree([
    item('p', project: 'garden'),
    item('open', under: 'p', project: 'garden'),
    item('done', under: 'p', project: 'garden', open: false),
    item('gone', under: 'p', project: 'garden', deleted: _day1),
    item('other', project: 'garden'),
  ]);

  group('TSK-004', () {
    test('completing or dropping a parent asks about its open sub-tasks only', () {
      expect(show(family.openSubtasks('p')), 'open<p:garden');
      expect(family.openSubtasks('open'), isEmpty);
    });

    test('deleting a parent takes its sub-tasks along, whatever their status, and leaves earlier deletions alone', () {
      final changed = family.delete('p', _day2);
      expect(show(changed), '!done<p:garden !open<p:garden !p:garden');
      expect(changed.every((item) => item.deletedAt == _day2), isTrue);
    });

    test('restoring a parent brings back those deleted with it, not one deleted before', () {
      final deleted = family.after(family.delete('p', _day2));
      expect(show(deleted.restore('p')), 'done<p:garden open<p:garden p:garden');
    });

    test('moving a parent takes all its sub-tasks along, those in Trash too', () {
      expect(show(family.moveTo('p', 'house')), '!gone<p:house done<p:house open<p:house p:house');
      expect(show(family.moveTo('p', null)), '!gone<p done<p open<p p');
      expect(family.moveTo('p', 'garden'), isEmpty);
    });

    test('moving a sub-task alone to another project detaches it', () {
      expect(show(family.moveTo('open', 'house')), 'open:house');
      expect(family.moveTo('open', 'garden'), isEmpty);
    });

    test('a parent and its sub-task moved together stay together, in whatever order they were selected', () {
      for (final ids in [
        ['p', 'open'],
        ['open', 'p'],
      ]) {
        expect(show(family.moveAllTo(ids, 'house')), '!gone<p:house done<p:house open<p:house p:house', reason: '$ids');
      }
      expect(show(family.moveAllTo(['open', 'other'], 'house')), 'open:house other:house');
      expect(show(family.moveAllTo(['open', 'open'], 'house')), 'open:house');
      expect(family.moveAllTo(['open', 'p'], 'garden'), isEmpty);
    });

    test('restoring a sub-task: detached while its parent is deleted, else back under it', () {
      final deleted = family.after(family.delete('p', _day2));
      expect(show(deleted.restore('open')), 'open:garden');
      expect(show(family.restore('gone')), 'gone<p:garden');
    });

    test('a sub-task is attached into the project of its parent', () {
      final tree = family.after([item('new', project: 'house')]);
      expect(show(tree.attach('new', 'p')), 'new<p:garden');
      expect(show(tree.detach('open')), 'open:garden');
      expect(tree.attach('open', 'p'), isEmpty);
    });

    test('one level only: a task with sub-tasks is refused, one whose sub-tasks are in Trash lets them go', () {
      expect(() => family.attach('p', 'other'), refuses(TreeError.hasSubtasks));
      final alone = ItemTree([item('p'), item('gone', under: 'p', deleted: _day1), item('q')]);
      expect(show(alone.attach('p', 'q')), '!gone p<q');
    });
  });

  test('DAT-010: a parent that is a note, deleted, closed, a sub-task or the task itself is refused', () {
    final tree = family.after([
      item('note', note: true),
      item('trash', deleted: _day1),
      item('closed', open: false),
      item('x'),
    ]);
    for (final (child, parent, error) in [
      ('x', 'note', TreeError.notATask),
      ('note', 'x', TreeError.notATask),
      ('x', 'trash', TreeError.deleted),
      ('trash', 'x', TreeError.deleted),
      ('x', 'closed', TreeError.parentClosed),
      ('x', 'open', TreeError.parentIsSubtask),
      ('x', 'x', TreeError.itself),
      ('x', 'nowhere', TreeError.unknown),
      ('nowhere', 'x', TreeError.unknown),
    ]) {
      expect(() => tree.attach(child, parent), refuses(error), reason: '$child under $parent');
    }
  });

  group('TSK-005, TSK-014', () {
    test('deleting a project moves its items to the Inbox or deletes them with it', () {
      expect(show(family.deleteProject('garden', _day2, deleteItems: false)), '!gone<p done<p open<p other p');
      expect(
        show(family.deleteProject('garden', _day2, deleteItems: true)),
        '!done<p:garden !open<p:garden !other:garden !p:garden',
      );
    });

    test('an item whose project is deleted comes back in the Inbox, with the sub-tasks deleted with it', () {
      final tree = family.after(family.deleteProject('garden', _day2, deleteItems: true));
      expect(show(tree.restore('p', deletedProjects: {'garden'})), 'done<p open<p p');
      expect(show(tree.restore('open', deletedProjects: {'garden'})), 'open');
    });
  });

  test('DAT-005: Trash lists what still has a day left, so neither what the purge may take nor an emptied row', () {
    expect(isInTrash(null, _day2), isFalse);
    expect(isInTrash(_day2, _day2), isTrue);
    expect(isInTrash(_day2, _day2.add(const Duration(days: 30, milliseconds: -1))), isTrue);
    expect(isInTrash(_day2, _day2.add(const Duration(days: 30))), isFalse);
    expect(isInTrash(DateTime.fromMillisecondsSinceEpoch(0, isUtc: true), _day2), isFalse);
  });

  test('TSK-014, DAT-005: thirty days in Trash, then the purge', () {
    int left(Duration since) => daysLeftInTrash(_day2, _day2.add(since));
    expect(left(Duration.zero), 30);
    expect(left(const Duration(minutes: 1)), 30);
    expect(left(const Duration(days: 1)), 29);
    expect(left(const Duration(days: 29, hours: 23)), 1);
    expect(left(const Duration(days: 30)), 0);
    expect(left(const Duration(days: 40)), 0);
    expect(left(const Duration(days: -1)), 30);
  });

  test('restoring what is not deleted, or deleting twice, changes nothing', () {
    expect(family.restore('p'), isEmpty);
    expect(family.delete('gone', _day2), isEmpty);
  });

  test('DAT-010: after any sequence of actions every sub-task hangs under a task without a parent, in its project', () {
    final random = Random(3);
    for (var round = 0; round < 300; round++) {
      var tree = ItemTree([for (var i = 0; i < 6; i++) item('$i', project: random.nextBool() ? 'a' : null)]);
      final deletedProjects = <String>{};
      for (var step = 0; step < 40; step++) {
        if (step == 25) deletedProjects.add('a');
        final id = '${random.nextInt(6)}', at = _day1.add(Duration(minutes: step));
        List<TreeItem> changed;
        try {
          changed = switch (step == 25 ? -1 : random.nextInt(7)) {
            -1 => tree.deleteProject('a', at, deleteItems: random.nextBool()),
            0 || 1 => tree.attach(id, '${random.nextInt(6)}'),
            2 => tree.delete(id, at),
            3 => tree.restore(id, deletedProjects: deletedProjects),
            4 => tree.moveTo(
              id,
              ([null, 'a', 'b']
                    ..removeWhere(deletedProjects.contains)
                    ..shuffle(random))
                  .first,
            ),
            5 => tree.detach(id),
            _ => [tree[id].copyWith(isOpen: !tree[id].isOpen)],
          };
        } on TreeException {
          continue;
        }
        final before = tree;
        tree = tree.after(changed);
        for (final item in changed) {
          final same = show([before[item.id]]) == show([item]) && before[item.id].isOpen == item.isOpen;
          expect(same, isFalse, reason: '${show([item])} is reported as changed');
        }
        for (final item in tree.items) {
          if (item.parentId == null) continue;
          final parent = tree[item.parentId!];
          expect(parent.parentId, isNull, reason: show(tree.items));
          if (item.deletedAt != null) continue;
          expect(parent.deletedAt, isNull, reason: show(tree.items));
          expect(parent.projectId, item.projectId, reason: show(tree.items));
          if (step >= 25) expect(item.projectId, isNot('a'), reason: show(tree.items));
        }
      }
    }
  });
}
