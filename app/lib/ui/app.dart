import 'package:material_ui/material_ui.dart';

import '../l10n/strings.g.dart';
import 'shell.dart';

class NagdoneApp extends StatelessWidget {
  const NagdoneApp({super.key});

  static const _seed = Color(0xFF3B5BDB);

  @override
  Widget build(BuildContext context) => MaterialApp(
    localizationsDelegates: Strings.localizationsDelegates,
    supportedLocales: Strings.supportedLocales,
    theme: ThemeData(colorSchemeSeed: _seed),
    darkTheme: ThemeData(colorSchemeSeed: _seed, brightness: Brightness.dark),
    home: const Shell(),
  );
}
