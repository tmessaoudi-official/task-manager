import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../domain/settings.dart';
import '../l10n/strings.g.dart';
import 'session.dart';
import 'shell.dart';

class NagdoneApp extends StatefulWidget {
  const NagdoneApp({super.key, required this.session});

  final Session session;

  @override
  State<NagdoneApp> createState() => _NagdoneAppState();
}

class _NagdoneAppState extends State<NagdoneApp> {
  static const _seed = Color(0xFF3B5BDB);

  late final Timer _ticks;

  @override
  void initState() {
    super.initState();
    _ticks = Timer.periodic(const Duration(seconds: 10), (_) => widget.session.tick());
  }

  @override
  void dispose() {
    _ticks.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final session = widget.session;
      final language = session.setting(Setting.language);
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: Strings.localizationsDelegates,
        supportedLocales: Strings.supportedLocales,
        locale: language == null ? null : Locale(language.name),
        theme: ThemeData(colorSchemeSeed: _seed),
        darkTheme: ThemeData(colorSchemeSeed: _seed, brightness: Brightness.dark),
        themeMode: ThemeMode.values.byName(session.setting(Setting.theme).name),
        home: Shell(session: session),
      );
    },
  );
}
