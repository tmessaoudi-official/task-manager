import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:nagdone/domain/drain.dart';
import 'package:nagdone/domain/history.dart';
import 'package:nagdone/domain/ports.dart';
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
}
