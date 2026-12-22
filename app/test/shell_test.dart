import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/ui/app.dart';

void main() {
  for (final (language, today, inbox) in [
    ('en', 'Nothing due today', 'Inbox'),
    ('fr', "Rien de prévu aujourd'hui", 'Boîte de réception'),
    ('de', 'Nothing due today', 'Inbox'),
  ]) {
    testWidgets('UIX-001, PRD-006: opens on Today in the language of the phone ($language)', (tester) async {
      tester.platformDispatcher.localesTestValue = [Locale(language)];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpWidget(const NagdoneApp());
      await tester.pumpAndSettle();
      expect(find.text(today), findsOneWidget);
      await tester.tap(find.text(inbox));
      await tester.pumpAndSettle();
      expect(find.text(inbox), findsNWidgets(2), reason: 'the tab and the title');
      expect(find.text(today), findsNothing);
    });
  }
}
