import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show NavigationBar;
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/platform/system_clock.dart';
import 'package:nagdone/ui/app.dart';
import 'package:nagdone/ui/session.dart';
import 'package:timezone/timezone.dart' show UTC;

/// Past the first start.
Session started() => Session(clock: const SystemClock(), zone: UTC)..set(Setting.onboardingDone, true);

void main() {
  // The font of the tests draws every letter as a square, so a width means nothing without the real one.
  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final bytes = File('$fonts/Roboto-Medium.ttf').readAsBytesSync();
    await (FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });

  for (final language in ['en', 'fr']) {
    testWidgets('UIX-001: every tab label fits on one line at 360 dp ($language)', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.localesTestValue = [Locale(language)];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpWidget(NagdoneApp(session: started()));
      await tester.pumpAndSettle();
      final labels = find.descendant(of: find.byType(NavigationBar), matching: find.byType(Text));
      expect(labels, findsNWidgets(4));
      final heights = {for (final label in labels.evaluate()) label.size!.height};
      expect(heights, hasLength(1), reason: 'a label on two lines is higher than the others');
    });
  }

  for (final (language, today, inbox) in [
    ('en', 'Nothing due today', 'Inbox'),
    ('fr', "Rien de prévu aujourd'hui", 'Réception'),
    ('de', 'Nothing due today', 'Inbox'),
  ]) {
    testWidgets('UIX-001, PRD-006: opens on Today in the language of the phone ($language)', (tester) async {
      tester.platformDispatcher.localesTestValue = [Locale(language)];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpWidget(NagdoneApp(session: started()));
      await tester.pumpAndSettle();
      expect(find.text(today), findsOneWidget);
      await tester.tap(find.text(inbox));
      await tester.pumpAndSettle();
      expect(find.text(inbox), findsNWidgets(2), reason: 'the tab and the title');
      expect(find.text(today), findsNothing);
    });
  }
}
