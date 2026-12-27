import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nagdone/data/app_database.dart';
import 'package:nagdone/domain/health.dart';
import 'package:nagdone/domain/ports.dart';
import 'package:nagdone/l10n/strings.g.dart';
import 'package:nagdone/ui/app.dart';
import 'package:nagdone/ui/session.dart';
import 'package:timezone/timezone.dart' show UTC;

import 'fake_phone.dart';

void main() {
  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final bytes = File('$fonts/Roboto-Regular.ttf').readAsBytesSync();
    await (FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  });

  for (final (language, scale) in [('en', 1.0), ('fr', 1.0), ('en', 2.0), ('fr', 2.0)]) {
    testWidgets('the app that keeps and rings ($language, text at $scale)', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher
        ..localesTestValue = [Locale(language)]
        ..textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final strings = await Strings.delegate.load(Locale(language));
      final folder = Directory.systemTemp.createTempSync('nagdone'), clock = MovingClock(), phone = FakePhone();
      final database = AppDatabase.open(
        '${folder.path}/app.db',
        schema: File('assets/schema_1.sql').readAsStringSync(),
        newId: () => newId(clock.now()),
      );
      addTearDown(() {
        database.close();
        folder.deleteSync(recursive: true);
      });
      final session = Session(clock: clock, zone: UTC, storage: database, phone: phone);
      await tester.pumpWidget(NagdoneApp(session: session));
      await tester.pumpAndSettle();

      // UIX-013, REM-016: the question of the first start, then the permission; no test clock, no example.
      expect(find.text(strings.exampleNote), findsNothing);
      expect(phone.asked, 0);
      await tester.tap(find.text(strings.start));
      await tester.pumpAndSettle();
      expect(phone.asked, 1);
      expect(find.byTooltip(strings.clockTitle), findsNothing);

      // REM-016: what stands in the way is said with its remedy, and goes once it is mended.
      expect(find.text(strings.fixExact), findsOneWidget);
      await tester.tap(find.text(strings.openSettings));
      expect(phone.opened, [PhoneScreen.exactAlarms]);
      phone.state = const SchedulerHealth(
        notificationsOn: true,
        channelsOpen: true,
        exactAlarms: true,
        batteryRestricted: false,
        restrictedBucket: false,
        build: 'b',
      );
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(strings.fixExact), findsNothing);

      // REM-009: the second line names the time and the project.
      session.capture([session.parse('call mum 15:00 #family')]);
      await tester.pumpAndSettle();
      final run = phone.armed.single;
      expect(run.detail, allOf(contains('00'), endsWith('family')));

      // AND-007: a tapped notification opens its item.
      phone.open!(run.item);
      await tester.pumpAndSettle();
      expect(find.text('call mum'), findsWidgets);
      expect(find.byType(BackButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      // REM-014: when each reminder came.
      final due = run.plan.first.at;
      phone.came = [
        (run: run.id, planned: due, fired: due.add(const Duration(seconds: 90)), catchUp: true),
        (run: run.id, planned: due, fired: due.add(const Duration(seconds: 1)), catchUp: false),
        (run: 'gone', planned: due, fired: due.add(const Duration(seconds: 20)), catchUp: false),
      ];
      await tester.tap(find.text(strings.tabBrowse));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.log));
      await tester.pumpAndSettle();
      expect(find.textContaining(strings.logOnTime), findsOneWidget);
      expect(find.textContaining(strings.logLate(strings.seconds(20))), findsOneWidget);
      expect(find.text(strings.logGone), findsOneWidget);
      expect(tester.takeException(), isNull);

      // DAT-010: a change that is not kept is said, on any page.
      session.edit(run.item, body: 'x' * 100001);
      await tester.pump();
      expect(find.text(strings.notSaved), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 7));
    });
  }

  testWidgets('DAT-013: a database that cannot be opened is said', (tester) async {
    await tester.pumpWidget(const ClosedApp());
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing was changed'), findsOneWidget);
  });
}
