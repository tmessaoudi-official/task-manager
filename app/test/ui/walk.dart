import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nagdone/ui/app.dart';
import 'package:nagdone/ui/session.dart';

/// A folder for a picture of each step, to be looked at.
final pictures = Platform.environment['PICTURES'];

/// The languages, themes and text sizes in which each screen is walked through.
const walks = [('en', 'light', 1.0), ('fr', 'dark', 1.0), ('en', 'dark', 2.0), ('fr', 'light', 2.0)];

/// The real letters: those of the test font are all squares of the same width.
Future<void> loadFonts() async {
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
}

/// Walks through the app on a screen of 360 by 780.
class Walk {
  Walk(this.tester, this.session, {required this.language, required this.theme, required this.scale}) {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher
      ..localesTestValue = [Locale(language)]
      ..textScaleFactorTestValue = scale
      ..alwaysUse24HourFormatTestValue = !twelveHours
      ..platformBrightnessTestValue = theme == 'dark' ? Brightness.dark : Brightness.light;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  final WidgetTester tester;
  final Session session;
  final String language, theme;
  final double scale;

  bool get french => language == 'fr';
  bool get twelveHours => !french && theme == 'dark';
  String say(String en, String fr) => french ? fr : en;

  Future<void> open() => tester.pumpWidget(NagdoneApp(session: session));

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
    // The guideline takes the two commonest colours. Where words stand out in a field these are two backgrounds, of one
    // short word it sees the soft edges only, and a row under the round button it sees with the colours of the button;
    // the pictures of those steps were looked at.
    if (contrast) await expectLater(tester, meetsGuideline(textContrastGuideline), reason: name);
  }

  /// Scrolls the page to what is not on it yet.
  Future<void> reach(Finder finder) async {
    if (finder.evaluate().isNotEmpty) return;
    final page = find.byWidgetPredicate((widget) => widget is ScrollView).last;
    await tester.drag(page, const Offset(0, 5000), warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.descendant(of: page, matching: find.byType(Scrollable)).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(Finder finder) async {
    await reach(finder);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> type(String text) async {
    await tester.enterText(find.byType(TextField).last, text);
    await tester.pumpAndSettle();
  }

  Future<void> back() async {
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
  }

  Future<void> menu(String item) async {
    await tap(find.byIcon(Icons.more_vert));
    await tap(find.text(item));
  }
}
