import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nagdone/domain/clock.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/ui/app.dart';
import 'package:nagdone/ui/session.dart';
import 'package:timezone/timezone.dart' show UTC;

class FixedClock implements Clock {
  @override
  DateTime now() => DateTime.utc(2026, 12, 2, 10);
}

/// With PICTURES=folder in the environment each step is also written there as a picture.
final pictures = Platform.environment['PICTURES'];

void main() {
  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(Future.value(ByteData.sublistView(File('$fonts/$file').readAsBytesSync())));
      }
      await loader.load();
    }

    await load('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']);
    await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
  });

  for (final (language, theme, scale) in [
    ('en', 'light', 1.0),
    ('fr', 'dark', 1.0),
    ('en', 'dark', 2.0),
    ('fr', 'light', 2.0),
  ]) {
    testWidgets('the example, from the first start to the settings ($language, $theme, text at $scale)', (
      tester,
    ) async {
      final french = language == 'fr', twelveHours = !french && theme == 'dark';
      String say(String en, String fr) => french ? fr : en;
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher
        ..localesTestValue = [Locale(language)]
        ..textScaleFactorTestValue = scale
        ..alwaysUse24HourFormatTestValue = !twelveHours
        ..platformBrightnessTestValue = theme == 'dark' ? Brightness.dark : Brightness.light;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final semantics = tester.ensureSemantics();
      final session = Session(clock: FixedClock(), zone: UTC);

      Future<void> look(String name, {bool contrast = true}) async {
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
        if (pictures case final folder?) {
          await tester.runAsync(() async {
            final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
            final image = await layer.toImage(const Rect.fromLTWH(0, 0, 360, 780), pixelRatio: 2);
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            File('$folder/$language-$theme-${scale.round()}-$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
          });
        }
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: name);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: name);
        // The guideline takes the two commonest colours. Where words stand out in a field these are two backgrounds, and
        // of one short word it sees the soft edges only; the pictures of those steps were looked at.
        if (contrast) await expectLater(tester, meetsGuideline(textContrastGuideline), reason: name);
      }

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> type(String text) async {
        await tester.enterText(find.byType(TextField).last, text);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(NagdoneApp(session: session));
      await look('01-welcome');
      await tap(find.text(say('Start', 'Commencer')));
      expect(session.setting(Setting.onboardingDone), isTrue);
      await look('02-empty');

      await tap(find.byTooltip(say('Add', 'Ajouter')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await type(say('call mum tomorrow 15:00 #family !1', 'appeler maman demain 15h #famille !1'));
      expect(
        find.textContaining(
          RegExp(
            twelveHours
                ? r'^Tomorrow, 3:00\sPM · family · P1 · nudge$'
                : say(r'^Tomorrow, 15:00 · family · P1 · nudge$', r'^Demain à 15:00 · famille · P1 · coup de coude$'),
          ),
        ),
        findsOneWidget,
      );
      await look('03-preview', contrast: false);
      expect(
        tester.getBottomLeft(find.byTooltip(say('Save', 'Enregistrer'))).dy,
        lessThan(480),
        reason: 'the keyboard',
      );
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(session.projects, hasLength(1));
      await look('04-saved');
      await tap(find.text(say('Undo', 'Annuler')));
      expect(session.projects, isEmpty);

      await type(say('tomorrow 15:00', 'demain 15h'));
      expect(find.textContaining(say('Add a few words', 'Ajoutez quelques mots')), findsOneWidget);
      await type(say('dentist monday 15 december', 'dentiste lundi 15 décembre'));
      expect(find.textContaining(say('15 December is a Tuesday', '15 décembre est un mardi')), findsOneWidget);
      await look('05-weekday', contrast: false);
      await type(say('a\nb tomorrow\nc', 'a\nb demain\nc'));
      await look('06-lines', contrast: false);
      await type(say('stretch 9:30', 'étirements 9h30'));

      for (final text
          in french
              ? [
                  'appeler maman 15h #famille !1',
                  'étirements 12h30',
                  'payer le loyer vendredi',
                  "acheter du pain aujourd'hui !2",
                  '// idée de cadeau',
                  'préparer le voyage',
                ]
              : [
                  'call mum 15:00 #family !1',
                  'stretch 12:30',
                  'pay rent friday',
                  'buy bread today !2',
                  '// gift idea',
                  'plan the trip',
                ]) {
        await type(text);
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
      }
      await tester.tapAt(const Offset(180, 20));
      tester.view.viewInsets = FakeViewPadding.zero;
      await look('07-today');

      final mum = say('call mum', 'appeler maman');
      await tester.drag(find.text(mum), const Offset(-320, 0));
      await look('08-reschedule');
      await tap(find.text(say('Tomorrow', 'Demain')));
      expect(session.upcoming, hasLength(2));
      await look('09-moved');
      await tap(find.text(say('Undo', 'Annuler')));
      expect(session.upcoming, hasLength(1));

      await tester.drag(find.text(mum), const Offset(320, 0));
      await tester.pumpAndSettle();
      expect(session.done, hasLength(1));
      await tap(find.text(say('Undo', 'Annuler')));
      expect(session.done, isEmpty);

      await tap(find.text(mum));
      await look('10-task');
      await tester.scrollUntilVisible(
        find.text(say('Add a sub-task', 'Ajouter une sous-tâche')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await type(say('find her number 14:00', 'trouver son numéro 14h'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await look('11-subtasks');
      expect(session.inbox.where((entry) => entry.parentId != null), isEmpty);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tap(find.byTooltip(say('Move the test clock', "Avancer l'horloge de test")));
      await look('12-clock');
      await tap(find.text(say('To the next reminder', "Jusqu'au prochain rappel")));
      expect(find.textContaining(say('Would ring now: stretch', 'Sonnerait maintenant : étirements')), findsOneWidget);
      await look('13-rings');
      await tap(find.byTooltip(say('Move the test clock', "Avancer l'horloge de test")));
      await tap(find.text(say('1 day', '1 jour')));
      await look('14-next-day');

      await tap(find.text(say('Inbox', 'Réception')).last);
      await look('15-inbox');
      await tap(find.text(say('Browse', 'Parcourir')).last);
      await look('16-browse');
      for (final (index, page)
          in (french
                  ? ['À venir', 'Projets', 'Notes', 'Terminé', 'Abandonné', 'Corbeille', 'Réglages']
                  : ['Upcoming', 'Projects', 'Notes', 'Done', 'Dropped', 'Trash', 'Settings'])
              .indexed) {
        await tap(find.text(page));
        await look('${17 + index}-${['upcoming', 'projects', 'notes', 'done', 'dropped', 'trash', 'settings'][index]}');
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }

      // A parent with an open sub-task asks, goes to Trash with it, and comes back with it.
      await tap(find.text(say('Today', "Aujourd'hui")).last);
      await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(mum), 100, scrollable: find.byType(Scrollable).first);
      await tap(find.text(mum));
      await tap(find.text(say('Complete', 'Terminer')));
      await look('23-subtasks-too');
      await tap(find.text(say('Yes', 'Oui')));
      expect(session.done, hasLength(2));
      await tap(find.text(say('Undo', 'Annuler')));
      expect(session.done, isEmpty);
      await tap(find.byType(PopupMenuButton<void Function()>));
      await look('23b-menu');
      await tap(find.text(say('Drop', 'Abandonner')));
      await look('23c-drop-too');
      await tap(find.text(say('Yes', 'Oui')));
      expect(session.dropped, hasLength(2));
      await look('23d-dropped', contrast: false);
      await tap(find.text(say('Undo', 'Annuler')));
      expect(session.dropped, isEmpty);
      await tap(find.byType(PopupMenuButton<void Function()>));
      await tap(find.text(say('Delete', 'Supprimer')));
      expect(session.trash, hasLength(2));
      await look('24-deleted');
      await tap(find.text(say('Browse', 'Parcourir')).last);
      await tap(find.text(say('Trash', 'Corbeille')));
      await look('25-trash');
      await tap(find.text(say('Restore', 'Restaurer')).first);
      expect(session.trash.length, lessThan(2));
      await look('26-restored', contrast: false);
      await tap(find.text(say('Undo', 'Annuler')));
      expect(session.trash, hasLength(2));
      await tap(find.byTooltip(say('Delete forever', 'Supprimer définitivement')).first);
      await look('26b-delete-forever');
      await tap(find.text(say('Cancel', 'Retour')));
      expect(session.trash, hasLength(2));
      await tap(find.byTooltip(say('Delete forever', 'Supprimer définitivement')).first);
      await tap(find.text(say('Delete forever', 'Supprimer définitivement')));
      expect(session.trash, hasLength(1));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tap(find.text(say('Settings', 'Réglages')));
      await tap(find.text(say('Language', 'Langue')));
      await look('27-language');
      await tap(find.text(french ? 'English' : 'Français'));
      await look('28-other-language');
      expect(find.text(french ? 'Language' : 'Langue'), findsOneWidget);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
    });
  }
}
