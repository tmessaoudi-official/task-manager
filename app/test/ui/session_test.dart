import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/clock.dart';
import 'package:nagdone/domain/day_lists.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/names.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/ui/session.dart';
import 'package:timezone/timezone.dart';

import 'fake_phone.dart' show MovingClock;

class FixedClock implements Clock {
  @override
  DateTime now() => DateTime.utc(2026, 12, 2, 10);
}

void main() {
  late Session session;
  setUp(() => session = Session(clock: FixedClock(), zone: UTC));

  void capture(String text) => session.capture([session.parse(text)]);
  Entry entry(String title) =>
      [...session.inbox, ...session.done, ...session.trash].firstWhere((entry) => entry.title == title);
  List<String> titles(TodayGroup group) => [
    for (final task in session.today[group] ?? const <ListedTask>[]) session[task.id]!.title,
  ];

  test('TSK-008, UIX-010: a captured task is in Today, is ticked, and comes back with Undo', () {
    capture('call mum 15:00');
    expect(titles(TodayGroup.timed), ['call mum']);
    session.complete(entry('call mum').id);
    expect(
      [titles(TodayGroup.timed), titles(TodayGroup.done)],
      [
        <String>[],
        ['call mum'],
      ],
    );
    expect(session.hasNext, isFalse);
    session.undo();
    expect(titles(TodayGroup.timed), ['call mum']);
    expect(session.fires(entry('call mum')).first, DateTime.utc(2026, 12, 2, 15));
    session.undo();
    expect(titles(TodayGroup.timed), ['call mum'], reason: 'one action, one Undo');
  });

  test('UIX-010: Undo of a capture takes the task and the project away', () {
    capture('buy paint #house');
    expect(session.projects.values, ['house']);
    expect(session.ofProject(session.projects.keys.single).single.title, 'buy paint');
    session.undo();
    expect(session.projects, isEmpty);
    expect(session.inbox, isEmpty);
  });

  test('TSK-010: another day keeps the time, and the reminder moves along', () {
    capture('call mum 15:00');
    final id = entry('call mum').id;
    session.moveToDay(id, session.days.choices[DayChoice.tomorrow]!);
    expect(session.today, isEmpty);
    expect(session.upcoming.single.tasks.single.dueMinute, 15 * 60);
    expect(session.fires(session[id]!).first, DateTime.utc(2026, 12, 3, 15));
    session.undo();
    expect(session.fires(session[id]!).first, DateTime.utc(2026, 12, 2, 15));
  });

  test('DAT-008: a later start of the day keeps the night in Today', () {
    capture('sleep tomorrow 0:30');
    expect(session.today, isEmpty);
    session.set(Setting.dayStart, 4 * 60);
    expect(titles(TodayGroup.timed), ['sleep']);
  });

  test('REM-003, TSK-008: the clock moved ahead lets each reminder come once and leaves the task overdue', () {
    capture('call mum 15:00');
    capture('stretch 16:00');
    session.skipToNext();
    expect([session.wallNow.hour, ...session.takeRings()], [15, 'call mum']);
    expect(session.days.hasBell(session.listed(entry('call mum'))), isTrue);
    session.skip(const Duration(days: 1));
    expect(session.takeRings(), ['stretch']);
    expect(titles(TodayGroup.overdue), ['call mum', 'stretch']);
    session.skip(const Duration(days: 1));
    expect(session.takeRings(), isEmpty);
  });

  test('TSK-004, TSK-014: sub-tasks go to Trash with their parent and come back with it', () {
    capture('trip');
    final id = entry('trip').id;
    session.capture([session.parse('pack 18:00')], parentId: id);
    expect(session.openSubtasksOf([id]), 1);
    session.delete(id);
    expect([session.trash.length, session.today.length], [2, 0]);
    session.restore(id);
    expect([session.trash.length, session.subtasks(id).single.title, ...titles(TodayGroup.timed)], [0, 'pack', 'pack']);
    session.complete(id);
    expect(session.inbox.single.title, 'pack', reason: 'a row of its own once the parent is closed');
    session.undo();
    session.complete(id, all: true);
    expect(session.done, hasLength(2));
  });

  test('CAP-014: several lines are several tasks and one Undo', () {
    session.capture([
      for (final line in ['a', 'b tomorrow', 'c']) session.parse(line, pasted: true),
    ]);
    expect([for (final entry in session.inbox) entry.title], ['c', 'b', 'a']);
    session.undo();
    expect(session.inbox, isEmpty);
  });

  test('TSK-006: a tag is found again whatever its case, renamed everywhere, and deleted off everything', () {
    capture('a @Urgent');
    capture('b @urgent');
    capture('c');
    final [a, b, c] = [for (final title in 'abc'.split('')) entry(title).id];
    expect(session.tags.values, ['Urgent']);
    session.addTag(c, 'URGENT');
    session.addTag(c, 'home');
    final [urgent, home] = [...session.tags.keys];
    expect(session.tagNames(session[c]!), ['Urgent', 'home']);
    session.renameTag(urgent, 'now');
    expect(
      [
        for (final id in [a, b, c]) session.tagNames(session[id]!).first,
      ],
      ['now', 'now', 'now'],
    );
    session.complete(a);
    session.delete(b);
    expect([for (final entry in session.ofTag(urgent)) entry.title], ['c']);
    session.removeTag(c, home);
    expect(
      [session.tagNames(session[c]!), session.ofTag(home)],
      [
        ['now'],
        isEmpty,
      ],
    );
    session.deleteTag(urgent);
    expect(session.canUndo, isFalse);
    expect(
      [session.tags.values, session[b]!.tags, session[c]!.tags],
      [
        ['home'],
        isEmpty,
        isEmpty,
      ],
    );
  });

  test('UIX-010, TSK-006: Undo of a capture takes away the tags it made, not those that were there', () {
    capture('a @old');
    capture('b @old @new');
    session.undo();
    expect(session.tags.values, ['old']);
  });

  test('TSK-005, TSK-014: a deleted project leaves its items in the Inbox or takes them to Trash', () {
    for (final deleteItems in [false, true]) {
      session = Session(clock: FixedClock(), zone: UTC);
      capture('paint 15:00 #house');
      capture('// colours #house');
      capture('old #house');
      final id = session.projects.keys.single;
      session.delete(entry0(session, 'old'));
      expect(session.itemsOf(id), 2);
      session.deleteProject(id, deleteItems: deleteItems);
      expect([session.projects, session.canUndo, session.didIt], [isEmpty, false, true]);
      expect([session.inbox.length, session.trash.length], deleteItems ? [0, 3] : [2, 1]);
      for (final entry in session.trash) {
        session.restore(entry.id);
        expect(session[entry.id]!.projectId, isNull);
      }
      expect(session.inbox, hasLength(3));
    }
  });

  test('TSK-005: a capture takes its project out of the archive, and Undo puts it back', () {
    capture('buy paint #Garden');
    final id = session.projects.keys.single;
    session.setArchived(id, value: true);
    expect(
      [session.unarchives('garden'), session.unarchives('house'), session.unarchives(null)],
      ['Garden', null, null],
    );
    capture('paint wall #garden');
    expect([session.archived, session.ofProject(id).length], [isEmpty, 2]);
    session.undo();
    expect(
      [session.archived, session.ofProject(id).length],
      [
        {id},
        1,
      ],
    );
  });

  test('NTE-004, TSK-005: notes stand by last edit, and those of an archived project under that project only', () {
    final clock = MovingClock();
    session = Session(clock: clock, zone: UTC);
    capture('// first #house @idea');
    clock.at = clock.at.add(const Duration(minutes: 1));
    capture('// second');
    List<String> notes() => [for (final note in session.notes) note.title];
    expect(notes(), ['second', 'first']);
    final first = session.notes.last.id, house = session.projects.keys.single;
    clock.at = clock.at.add(const Duration(minutes: 1));
    session.edit(first, body: 'more');
    expect(notes(), ['first', 'second']);
    expect([session.ofProject(house), session.notesOf(house).single.title], [isEmpty, 'first']);
    expect(session.notesTagged(session.tags.keys.single).single.title, 'first');
    session.setArchived(house, value: true);
    expect(
      [notes(), session.notesOf(house).length, session.notesTagged(session.tags.keys.single)],
      [
        ['second'],
        1,
        isEmpty,
      ],
    );
  });

  test('UIX-005: a duplicate is a task of its own, open, with its open sub-tasks and its own reminders', () {
    capture('trip 15:00 #family @far !1 ~30m');
    final id = entry0(session, 'trip');
    session.capture([session.parse('pack')], parentId: id);
    session.capture([session.parse('passport')], parentId: id);
    session.complete(session.subtasks(id).last.id);
    session.edit(id, body: 'by train');
    session.duplicate(id);
    final copy = session.ofProject(session.projects.keys.single).last;
    expect(copy.id, isNot(id));
    expect(
      [copy.title, copy.body, copy.priority, copy.estimate, copy.tags],
      ['trip', 'by train', 1, 30, session[id]!.tags],
    );
    expect([for (final sub in session.subtasks(copy.id)) sub.title], ['pack']);
    expect(copy.task.reminders.single.id, isNot(session[id]!.task.reminders.single.id));
    session.setDue(copy.id, DateTime.utc(2026, 12, 9), 60);
    expect(session.fires(session[id]!).first, DateTime.utc(2026, 12, 2, 15));
    session.undo();
    session.duplicate(id);
    session.undo();
    expect(session.ofProject(session.projects.keys.single), hasLength(2), reason: 'the second copy is gone');
  });

  test('UIX-005, UIX-006, NAG-002: estimate, level and reminders can be set and cleared', () {
    capture('call mum 15:00');
    final id = entry('call mum').id;
    session.setEstimate(id, 45);
    expect(session[id]!.estimate, 45);
    session.setEstimate(id, null);
    expect(session[id]!.estimate, isNull);
    session.setLevel(id, NagLevel.nag);
    expect([session[id]!.runs.single.level, session.fires(session[id]!).length], [NagLevel.nag, 7]);
    session.setReminderLevel(id, session[id]!.task.reminders.single.id, NagLevel.whisper);
    expect([session[id]!.runs.single.level, session.fires(session[id]!).length], [NagLevel.whisper, 1]);
    session.setReminderLevel(id, session[id]!.task.reminders.single.id, null);
    expect(session[id]!.runs.single.level, NagLevel.nag);
    session.addReminderAt(id, DateTime.utc(2026, 12, 4, 8));
    session.setDue(id, null, null);
    expect(session.fires(session[id]!).first, DateTime.utc(2026, 12, 4, 8), reason: 'it counts from no due');
  });

  test('TSK-010: five tasks moved to tomorrow are one action with one Undo, and each keeps its time', () {
    for (final time in ['8:00', '9:00', '10:30', '11:00', '']) {
      capture('task $time today');
    }
    List<Entry> all() => [for (final group in session.today.values) ...group].map((task) => session[task.id]!).toList();
    final before = {for (final entry in all()) entry.id: entry.task.dueMinute};
    session.moveAllToDay(before.keys, session.days.choices[DayChoice.tomorrow]!);
    expect([session.today, session.didIt], [isEmpty, true]);
    expect({for (final task in session.upcoming.single.tasks) task.id: task.dueMinute}, before);
    session.undo();
    expect([all().length, session.upcoming], [5, isEmpty]);
    session.moveAllToDate(before.keys, DateTime.utc(2026, 12, 20));
    expect(session.upcoming.single.tasks, hasLength(5));
  });

  test('TSK-010, TSK-004: what is selected with its parent is asked about and changed once', () {
    capture('trip');
    final trip = entry('trip').id;
    for (final title in ['pack', 'passport']) {
      session.capture([session.parse(title)], parentId: trip);
    }
    capture('other');
    final pack = session.subtasks(trip).first.id, other = entry('other').id;
    expect(
      [
        session.openSubtasksOf([trip, pack]),
        session.openSubtasksOf([trip, pack, other]),
      ],
      [1, 1],
    );
    session.completeAll([trip, pack, other], subtasks: true);
    expect(session.done, hasLength(4));
    session.undo();
    expect(session.done, isEmpty);
    session.deleteAll([trip, pack, other]);
    expect(session.trash, hasLength(4));
    session.restore(trip);
    expect([session.subtasks(trip).length, session.trash.length], [2, 1]);
    capture('there #house');
    final house = session.projects.keys.single;
    session.moveAllTo([trip, pack], house);
    expect([session[pack]!.parentId, session.ofProject(house).length], [trip, 2]);
    session.undo();
    expect(session.ofProject(house), hasLength(1));
  });

  test('TSK-010: a task that was closed meanwhile is left out', () {
    capture('a');
    capture('b');
    final a = entry('a').id, b = entry('b').id;
    session.complete(a);
    session.moveAllToDate([a, b], DateTime.utc(2026, 12, 5));
    expect([session[a]!.task.dueDate, session[b]!.task.dueDate], [null, DateTime.utc(2026, 12, 5)]);
  });

  test('TSK-011: moving a row by hand changes only its key', () {
    for (final title in ['a', 'b', 'c']) {
      capture('$title #house');
    }
    final house = session.projects.keys.single;
    List<Entry> rows() => session.ofProject(house);
    final keys = {for (final entry in rows()) entry.id: entry.sortKey};
    session.reorder([for (final entry in rows()) entry.id], 2, 0);
    expect([for (final entry in rows()) entry.title], ['c', 'a', 'b']);
    expect(rows().where((entry) => entry.sortKey != keys[entry.id]).single.title, 'c');
    session.reorder([for (final entry in rows()) entry.id], 0, 1);
    expect([for (final entry in rows()) entry.title], ['a', 'c', 'b']);
    session.reorder([for (final entry in rows()) entry.id], 1, 1);
    expect(session.didIt, isFalse);
  });

  test('UIX-010: an Undo is only for the action it was offered for', () {
    capture('call mum');
    final id = entry('call mum').id;
    for (final other in <void Function()>[
      () => session.addProject('house'),
      () => session.renameProject(session.projects.keys.first, 'home'),
      () => session.setColor(session.projects.keys.first, ProjectColor.red),
      () => session.setArchived(session.projects.keys.first, value: true),
    ]) {
      session.complete(id);
      final offered = session.action;
      other();
      expect(session.canUndo, isFalse);
      session.undo(offered);
      expect(session[id]!.isOpen, isFalse);
      session.reopen(id);
      session.undo(offered);
      expect(session[id]!.isOpen, isTrue, reason: 'the newer action stands');
    }
  });

  test('TSK-010: a task that stands on that day already is not moved', () {
    capture('call mum today');
    capture('call dad');
    final mum = session.today.values.single.single.id, dad = session.inbox.first.id;
    session.moveToDay(mum, session.days.choices[DayChoice.today]!);
    expect([session.didIt, session.wasRefused], [false, false]);
    session.moveAllToDay([mum, dad], session.days.choices[DayChoice.today]!);
    session.undo();
    expect([session[mum]!.task.dueDate, session[dad]!.task.dueDate], [isNotNull, null]);
  });

  test('TSK-006, UIX-011: a sub-task with the tag of its parent stands once, and is counted', () {
    capture('trip #house @away');
    final trip = session.ofProject(session.projects.keys.single).single.id, away = session.tags.keys.single;
    session.capture([session.parse('pack @away'), session.parse('book')], parentId: trip);
    expect([for (final entry in session.ofTag(away)) entry.title], ['trip']);
    expect([session.openWithTag(away), session.openInProject(session.projects.keys.single)], [2, 3]);
    session.removeTag(trip, away);
    expect([for (final entry in session.ofTag(away)) entry.title], ['pack']);
  });

  test('DAT-010: the copy of a sub-task whose parent is closed has no parent', () {
    capture('trip');
    final trip = entry('trip').id;
    session.capture([session.parse('pack')], parentId: trip);
    session.duplicate(session.subtasks(trip).single.id);
    expect(session.subtasks(trip), hasLength(2));
    session.complete(trip);
    session.duplicate(session.subtasks(trip).first.id);
    expect(session.subtasks(trip), hasLength(2));
    expect(session.inbox.where((entry) => entry.parentId == null), hasLength(1));
  });

  test('NTE-004: a note back from Trash stands where its last edit puts it', () {
    session.capture([session.parse('// old')]);
    session.skip(const Duration(minutes: 1));
    session.capture([session.parse('// new')]);
    session.skip(const Duration(minutes: 1));
    final old = session.notes.last.id;
    session.delete(old);
    session.restore(old);
    expect([for (final note in session.notes) note.title], ['new', 'old']);
  });

  test('TSK-009: the Inbox stays newest first when a row is moved by hand elsewhere', () {
    capture('a today');
    capture('b today');
    final ids = [for (final task in session.today.values.single) task.id];
    expect([for (final entry in session.inbox) entry.title], ['b', 'a']);
    session.reorder(ids, 1, 0);
    expect([for (final entry in session.inbox) entry.title], ['b', 'a']);
  });
}

String entry0(Session session, String title) =>
    [for (final project in session.projects.keys) ...session.ofProject(project)]
        .firstWhere((entry) => entry.title == title)
        .id;
