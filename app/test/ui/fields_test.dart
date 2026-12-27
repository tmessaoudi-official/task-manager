import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/names.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/ui/places.dart';
import 'package:nagdone/ui/session.dart';
import 'package:timezone/timezone.dart';

import 'fake_phone.dart';
import 'walk.dart';

void main() {
  setUpAll(loadFonts);

  for (final (language, theme, scale) in walks) {
    testWidgets(
      'UIX-005, UIX-008, UIX-011: every field, projects, tags and notes ($language, $theme, text at $scale)',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final clock = MovingClock();
        final session = Session(clock: clock, zone: UTC)..set(Setting.onboardingDone, true);
        final walk = Walk(tester, session, language: language, theme: theme, scale: scale);
        final Walk(:say, :look, :tap, :type, :back, :menu) = walk;
        await walk.open();
        session
          ..capture([session.parse('paint the wall #Garden @Weekend')])
          ..capture([session.parse('// ideas #Garden')])
          ..capture([session.parse('call mum')]);
        Entry mum() => session.inbox.firstWhere((entry) => entry.title == 'call mum');
        String save() => say('Save', 'Enregistrer');

        await tap(find.text(say('Inbox', 'Réception')).last);
        await tap(find.text('call mum'));

        // Reminders: one at a time of its own needs no due, and has a level of its own.
        await tap(find.text(say('Add a reminder', 'Ajouter un rappel')));
        await tap(find.text(say('At a date and time…', 'À une date et une heure…')));
        await tap(find.text('OK'));
        await tap(find.text('OK'));
        expect(mum().task.reminders.single.wall, DateTime.utc(2026, 12, 2, 9));
        session.removeReminder(mum().id, mum().task.reminders.single.id);
        session.setDue(mum().id, DateTime.utc(2026, 12, 4), 15 * 60);
        await tester.pumpAndSettle();
        await tap(find.text(say('Add a reminder', 'Ajouter un rappel')));
        await look('41-reminders');
        await tap(find.text(say('Another time before…', 'Une autre durée avant…')));
        await type('29');
        await tap(find.text(say('days', 'jours')));
        expect(find.text(say('At most 28 days before', '28 jours avant au plus')), findsOneWidget);
        await look('42-too-long', contrast: false);
        await type('2');
        await tap(find.text(save()));
        expect([for (final reminder in mum().task.reminders) reminder.offsetMin], [0, -2880]);
        await tap(find.text(say('2 days before', '2 jours avant')));
        await look('43-level-of-a-reminder');
        await tap(find.text(say('whisper', 'murmure')).last);
        expect(mum().task.reminders.last.level, NagLevel.whisper);
        await tap(find.text(say('Level', 'Insistance')));
        await tap(find.text(say('alarm', 'alarme')));
        expect(mum().task.level, NagLevel.alarm);
        await look('44-task', contrast: false);

        // Project, tags and estimate.
        await tap(find.text(say('Project', 'Projet')));
        await look('45-project');
        await tap(find.text(say('New project', 'Nouveau projet')));
        await type('garden');
        expect(find.text(say('This name is in use', 'Ce nom est déjà pris')), findsOneWidget);
        await look('46-name-taken', contrast: false);
        await type(say('Family', 'Famille'));
        await tap(find.text(save()));
        final id = session.projects.keys.last;
        expect([session.projects.length, session.ofProject(id).single.title], [2, 'call mum']);
        Entry task() => session.ofProject(id).first;
        await tap(find.text(say('Add a tag', 'Étiquette')));
        await type('week end');
        expect(find.text(say('A tag is a single word', 'Une étiquette est un seul mot')), findsOneWidget);
        await type('WEEK');
        await look('47-tag', contrast: false);
        await tap(find.text('Weekend'));
        expect(
          [session.tags.length, session.tagNames(task())],
          [
            1,
            ['Weekend'],
          ],
        );
        await tap(find.text(say('Estimate', 'Durée estimée')));
        await tap(find.text(say('Other…', 'Autre…')));
        await type('90');
        await tap(find.text(save()));
        expect(task().estimate, 90);
        await tester.pumpAndSettle();
        await look('48-fields', contrast: false);

        await menu(say('Duplicate', 'Dupliquer'));
        expect(session.ofProject(id), hasLength(2));
        await look('49-duplicated', contrast: false);
        await tap(find.text(say('Undo', 'Annuler')));
        expect(session.ofProject(id), hasLength(1));
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 3000));
        await tester.pumpAndSettle();

        // Too long a title is refused whole (NTE-003).
        await tester.enterText(find.byType(TextField).first, 'x' * 501);
        await tester.pumpAndSettle();
        expect(
          find.text(say('A title has at most 500 characters', 'Un titre compte au plus 500 caractères')),
          findsOne,
        );
        expect([task().title, find.text('call mum')], ['call mum', findsOneWidget]);
        await look('50-title-too-long', contrast: false);
        await tester.enterText(find.byType(TextField).first, 'call dad');
        await tester.pumpAndSettle();
        expect(task().title, 'call dad');
        await back();

        // Projects.
        await tap(find.text(say('Browse', 'Parcourir')).last);
        await tap(find.text(say('Projects', 'Projets')));
        await look('51-projects');
        await tap(find.text('Garden'));
        expect([find.text('paint the wall'), find.text('ideas')], [findsOneWidget, findsOneWidget]);
        await look('52-project');
        await menu(say('Colour', 'Couleur'));
        await look('53-colours');
        await tap(find.text(say('Green', 'Vert')));
        expect(session.colors.values, [ProjectColor.green]);
        await menu(say('Rename', 'Renommer'));
        await type('Terrace');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        await look('53b-renamed', contrast: false);
        expect(find.text('Terrace'), findsOneWidget);
        await menu(say('Archive', 'Archiver'));
        await back();
        expect(find.text('Terrace'), findsNothing);
        await back();
        await tap(find.text(say('Archived projects', 'Projets archivés')));
        await tap(find.text('Terrace'));
        await look('54-archived');
        await menu(say('Delete', 'Supprimer'));
        await look('55-delete-project');
        await tap(find.text(say('Move to the Inbox', 'Vers la Réception')));
        expect([session.projects.length, session.inbox.length], [1, 2]);
        await back();

        // Tags.
        await tap(find.text(say('Tags', 'Étiquettes')));
        await look('56-tags');
        await tap(find.text('Weekend'));
        await look('57-tag', contrast: false);
        await menu(say('Delete', 'Supprimer'));
        await look('58-delete-tag');
        await tap(find.text(say('Delete', 'Supprimer')));
        expect(session.tags, isEmpty);
        await back();

        // A note has its own Undo and Redo, and none of the fields of a task (NTE-001, UIX-008).
        await tap(find.text('Notes'));
        await tap(find.text('ideas'));
        for (final text in [say('Due', 'Échéance'), say('Priority', 'Priorité'), say('Estimate', 'Durée estimée')]) {
          expect(find.text(text), findsNothing);
        }
        clock.at = clock.at.add(const Duration(minutes: 1));
        await tap(find.byType(TextField).last);
        await tester.pump(const Duration(seconds: 1));
        await type('\n**bold** plan\nmore');
        await tester.pump(const Duration(seconds: 1));
        await look('59-note', contrast: false);
        expect(session.notes.single.body, '\n**bold** plan\nmore');
        await tap(find.byTooltip(say('Undo', 'Annuler')));
        expect(session.notes.single.body, isEmpty);
        await tap(find.byTooltip(say('Redo', 'Rétablir')));
        expect(session.notes.single.body, '\n**bold** plan\nmore');
        await type('x' * 100001);
        expect(session.notes.single.body, hasLength(19));
        await look('60-note-too-long', contrast: false);
        await back();
        expect(find.text('**bold** plan'), findsOneWidget);
        await look('61-notes');
        semantics.dispose();
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  test('UIX-015: each colour of a project stands out 3 to 1 against both kinds of page', () {
    double contrast(Color a, Color b) {
      final [high, low] = [a.computeLuminance(), b.computeLuminance()]..sort((a, b) => b.compareTo(a));
      return (high + 0.05) / (low + 0.05);
    }

    for (final brightness in Brightness.values) {
      final page = ThemeData(colorSchemeSeed: const Color(0xFF3B5BDB), brightness: brightness).colorScheme.surface;
      for (final color in ProjectColor.values) {
        expect(contrast(projectColor(brightness, color), page), greaterThanOrEqualTo(3), reason: '$brightness $color');
      }
    }
  });
}
