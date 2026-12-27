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

class _NagdoneAppState extends State<NagdoneApp> with WidgetsBindingObserver {
  static const _seed = Color(0xFF3B5BDB);

  late final Timer _ticks;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticks = Timer.periodic(const Duration(seconds: 10), (_) => widget.session.tick());
  }

  /// What was pressed or allowed outside the app counts as soon as it is back (REM-007).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.session.refresh().ignore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

/// All there is when the database cannot be opened: it is left as it is (DAT-013).
class ClosedApp extends StatelessWidget {
  const ClosedApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    localizationsDelegates: Strings.localizationsDelegates,
    supportedLocales: Strings.supportedLocales,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF3B5BDB)),
    home: Builder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(padding: const EdgeInsets.all(24), child: Text(Strings.of(context).cannotOpen)),
          ),
        ),
      ),
    ),
  );
}
