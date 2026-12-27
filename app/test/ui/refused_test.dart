import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nagdone/domain/drain.dart';
import 'package:nagdone/domain/history.dart';
import 'package:nagdone/domain/ports.dart';
import 'package:nagdone/domain/quick_add.dart' show Language;
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/ui/app.dart';
import 'package:nagdone/ui/session.dart';
import 'package:timezone/timezone.dart';

import 'fake_phone.dart';

/// A phone without space.
class FullStorage implements Storage {
  bool full = false;

  @override
  Set<String> applied(Iterable<String> ids) => {};

  @override
  Saved load() => Saved(settings: {Setting.onboardingDone.key: 'true', Setting.language.key: 'en'});

  @override
  void save(
    Saved state, {
    required DateTime now,
    Iterable<InboxAction> actions = const [],
    Iterable<ItemEvent> events = const [],
    Iterable<String> withdrawn = const [],
  }) {
    if (full) throw const StorageFailure('full');
  }
}

void main() {
  testWidgets('DAT-010, UIX-010: what could not be saved is not reported as done', (tester) async {
    final storage = FullStorage();
    final session = Session(clock: MovingClock(), zone: UTC, storage: storage, phone: FakePhone());
    await session.start((entry, run) => '');
    session.capture([session.parse('call mum')]);
    await tester.pumpWidget(NagdoneApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.inbox));
    await tester.pumpAndSettle();
    storage.full = true;
    await tester.tap(find.text('call mum'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drop'));
    await tester.pumpAndSettle();
    expect(session.dropped, isEmpty);
    expect(find.text('Dropped'), findsNothing);
    expect(find.textContaining('could not be saved'), findsOneWidget);
  });

  for (final (page, name) in [('Projects', 'house'), ('Tags', 'home')]) {
    testWidgets('DAT-010, TSK-005, TSK-006: $page stay open when the deletion could not be saved', (tester) async {
      final storage = FullStorage();
      final session = Session(clock: MovingClock(), zone: UTC, storage: storage, phone: FakePhone());
      await session.start((entry, run) => '');
      session.capture([session.parse('paint #house @home')]);
      await tester.pumpWidget(NagdoneApp(session: session));
      Future<void> tap(Finder finder) async {
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Browse').last);
      await tap(find.text(page));
      await tap(find.text(name));
      storage.full = true;
      await tap(find.byIcon(Icons.more_vert));
      await tap(find.text('Delete'));
      await tap(find.text(page == 'Projects' ? 'Move to the Inbox' : 'Delete'));
      expect([session.projects.values.single, session.tags.values.single], ['house', 'home']);
      expect(find.byIcon(Icons.more_vert), findsOneWidget, reason: 'still on the page of it');
      expect(find.textContaining('could not be saved'), findsOneWidget);
    });
  }

  testWidgets('DAT-010, CAP-012: what could not be captured stays in the field', (tester) async {
    final storage = FullStorage();
    final session = Session(clock: MovingClock(), zone: UTC, storage: storage, phone: FakePhone());
    await session.start((entry, run) => '');
    session.capture([session.parse('trip')]);
    await tester.pumpWidget(NagdoneApp(session: session));
    await tester.pumpAndSettle();
    storage.full = true;
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'call mum');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, 'call mum');
    expect(find.text('Saved'), findsNothing);
    expect(
      find.textContaining('could not be saved').hitTestable(),
      findsOneWidget,
      reason: 'on the sheet, not under it',
    );
    storage.full = false;
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect([find.text('Saved').evaluate().length, session.inbox.length], [1, 2]);
    expect(find.textContaining('could not be saved').hitTestable(), findsNothing);
  });

  testWidgets('DAT-010, TSK-004: a sub-task that could not be saved stays in its field', (tester) async {
    final storage = FullStorage();
    final session = Session(clock: MovingClock(), zone: UTC, storage: storage, phone: FakePhone());
    await session.start((entry, run) => '');
    session.capture([session.parse('trip')]);
    await tester.pumpWidget(NagdoneApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.inbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('trip'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Add a sub-task');
    await tester.scrollUntilVisible(field, 200, scrollable: find.byType(Scrollable).first);
    storage.full = true;
    await tester.enterText(field, 'pack');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, 'pack');
  });

  testWidgets('CAP-014: a pasted line or body that is too long is refused before saving', (tester) async {
    final session = Session(clock: MovingClock(), zone: UTC)..set(Setting.onboardingDone, true);
    session.set(Setting.language, Language.en);
    await tester.pumpWidget(NagdoneApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle();
    Future<List<bool>> offered(String text) async {
      await tester.enterText(find.byType(EditableText), text);
      await tester.pumpAndSettle();
      return [
        tester.widget<FilledButton>(find.byType(FilledButton)).enabled,
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'One item, rest as body')).enabled,
      ];
    }

    expect(await offered('trip\npack'), [true, true]);
    expect(await offered('tomorrow\npack'), [true, false]);
    expect(find.textContaining('Add a few words'), findsOneWidget);
    expect(await offered('trip\n${'x' * 501}'), [false, true]);
    expect(find.textContaining('500'), findsOneWidget);
    expect(await offered('trip\n${('y' * 400 + '\n') * 49}'), [true, true]);
    expect(await offered('trip\n${'z' * 100001}'), [false, false]);
  });

  testWidgets('TSK-004, NAG-002: a sub-task typed as a note keeps its date and the usual level', (tester) async {
    final session = Session(clock: MovingClock(), zone: UTC)
      ..set(Setting.onboardingDone, true)
      ..set(Setting.language, Language.en);
    session.capture([session.parse('trip')]);
    final trip = session.inbox.single.id;
    await tester.pumpWidget(NagdoneApp(session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.inbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('trip'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Add a sub-task');
    await tester.scrollUntilVisible(field, 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(field, '// milk tomorrow 15:00');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final milk = session.subtasks(trip).single;
    expect([milk.title, milk.isNote, milk.task.dueMinute, milk.runs.length], ['milk', false, 15 * 60, 1]);
    expect(milk.task.level, session.setting(Setting.defaultLevel));
  });
}
