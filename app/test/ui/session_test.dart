import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/clock.dart';
import 'package:nagdone/domain/day_lists.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/ui/session.dart';
import 'package:timezone/timezone.dart';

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
    expect(session.openSubtasks(id), 1);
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
}
