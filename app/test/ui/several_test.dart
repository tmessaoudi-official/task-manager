import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/ui/session.dart';
import 'package:timezone/timezone.dart';

import 'fake_phone.dart';
import 'walk.dart';

void main() {
  setUpAll(loadFonts);

  for (final (language, theme, scale) in walks) {
    testWidgets('TSK-010, TSK-011: a selection and an order by hand ($language, $theme, text at $scale)', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final session = Session(clock: MovingClock(), zone: UTC)..set(Setting.onboardingDone, true);
      final walk = Walk(tester, session, language: language, theme: theme, scale: scale);
      final Walk(:say, :look, :tap, :back) = walk;
      final today = say('today', "aujourd'hui");
      for (final title in ['one $today', 'two $today', 'three $today', 'first $today !1', '// thought']) {
        session.capture([session.parse(title)]);
      }
      await walk.open();
      await tester.pumpAndSettle();
      List<String> rows() => [
        for (final group in session.today.values) ...group.map((task) => session[task.id]!.title),
      ];
      Finder handle(String title) => find.byTooltip(say('Move “$title”', 'Déplacer « $title »'));

      // Order: by the menu, by dragging, and never across a priority.
      expect(rows(), ['first', 'one', 'two', 'three']);
      expect(handle('first'), findsNothing, reason: 'it has no equal to change places with');
      await tap(handle('three'));
      await look('71-move');
      await tap(find.text(say('Move up', 'Monter')));
      expect(rows(), ['first', 'one', 'three', 'two']);
      final drag = await tester.startGesture(tester.getCenter(handle('two')));
      for (var step = 0; step < 12; step++) {
        await drag.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await look('72-dragged', contrast: false);
      await drag.up();
      await tester.pumpAndSettle();
      expect(rows(), ['first', 'two', 'one', 'three']);
      await look('73-ordered', contrast: false);

      // A selection: begun with a long press, one action, one Undo.
      Future<void> select(String title) async {
        await walk.reach(find.text(title));
        await tester.longPress(find.text(title));
        await tester.pumpAndSettle();
      }

      await select('one');
      await tap(find.text('two'));
      expect(find.byType(FloatingActionButton), findsNothing);
      await look('74-selected');
      await tap(find.byTooltip(say('Reschedule', 'Reporter')));
      await tap(find.text(say('Tomorrow', 'Demain')));
      expect(session.upcoming.single.tasks, hasLength(2));
      expect(find.textContaining(say('2 tasks moved to Tomorrow', '2 tâches reportées : Demain')), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget, reason: 'the selection is over');
      await look('75-moved');
      await tap(find.text(say('Undo', 'Annuler')));
      expect(rows(), hasLength(4));

      await select('three');
      await tap(find.text('three'));
      expect(find.byType(FloatingActionButton), findsOneWidget, reason: 'nothing is selected any more');
      await select('three');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsOneWidget, reason: 'Back ends the selection, not the app');

      await select('one');
      await tap(find.text('three'));
      await tap(find.byTooltip(say('Complete', 'Terminer')).first);
      expect(session.done, hasLength(2));
      await tap(find.text(say('Undo', 'Annuler')));
      expect(session.done, isEmpty);

      // A row that is closed from outside leaves the selection.
      await select('one');
      await tap(find.text('three'));
      session.complete(session.inbox.firstWhere((entry) => entry.title == 'three').id);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(say('1 selected', '1 sélectionné')), findsOneWidget);
      session.undo();
      await tester.pumpAndSettle();
      await tap(find.byTooltip(say('End the selection', 'Quitter la sélection')));

      // With a note only what a note knows is offered (NTE-004).
      session.moveTo(session.notes.single.id, session.addProject('Ideas'));
      session.moveTo(session.today.values.first.last.id, session.projects.keys.single);
      await tester.pumpAndSettle();
      await tap(find.text(say('Browse', 'Parcourir')).last);
      await tap(find.text(say('Projects', 'Projets')));
      await tap(find.text('Ideas'));
      await select('thought');
      await tap(find.text(session.ofProject(session.projects.keys.single).single.title));
      expect(find.byTooltip(say('Reschedule', 'Reporter')), findsNothing);
      await look('76-with-a-note');
      await tap(find.byTooltip(say('Move to a project', 'Vers un projet')));
      await tap(find.text(say('Inbox', 'Réception')).last);
      expect([for (final entry in session.inbox) entry.projectId], everyElement(isNull));
      expect(find.textContaining(say('2 items moved to Inbox', '2 éléments déplacés vers Réception')), findsOneWidget);
      await tap(find.text(say('Undo', 'Annuler')));
      await select('thought');
      await tap(find.byTooltip(say('Delete', 'Supprimer')));
      expect(session.trash, hasLength(1));
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  }
}
