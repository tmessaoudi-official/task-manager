import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lab_native/lab_native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import 'checks.dart';
import 'lab.dart';
import 'store.dart';
import 'verdicts.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: LabApp()));
}

/// Started by the native worker with no screen (AND-012).
@pragma('vm:entry-point')
void headlessMain() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(headlessDrain());
}

final _router = GoRouter(
  routes: [GoRoute(path: '/', builder: (_, _) => const LabPage())],
);

class LabApp extends StatelessWidget {
  const LabApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Nagdone Lab',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF3B5BDB)),
    darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF3B5BDB), brightness: Brightness.dark),
    routerConfig: _router,
  );
}

/// A chain of fires the user starts and then leaves alone.
class ChainTest {
  const ChainTest(
    this.id,
    this.title,
    this.steps,
    this.offsets, {
    this.control = true,
    this.backstop = false,
    this.recordOnly = false,
  });
  final String id, title, steps;
  final List<int> offsets;

  /// [recordOnly]: the spec asks what happens, not that it goes well.
  final bool control, backstop, recordOnly;
}

const _everyMinute = [60, 120, 180, 240, 300, 360, 420];

/// Leaves four minutes for the restart; ordinary alarms do not survive one, so there is no comparison.
const _afterRestart = [240, 300, 360, 420, 480, 540, 600];

/// Wait an hour for the phone to fall asleep, then the seven steps of a nag chain (NAG-003).
const _night = [3600, 3900, 4500, 5400, 7200, 10800, 18000];

const chainTests = [
  ChainTest('screen_off', 'Screen off', 'Start, then turn the screen off for 8 minutes.', _everyMinute),
  ChainTest('swiped', 'App closed', 'Start, then swipe the app away and wait 8 minutes.', _everyMinute),
  ChainTest(
    'restart',
    'Restart',
    'Start, restart the phone at once and unlock it. Do not open the app. Wait 11 minutes.',
    _afterRestart,
    control: false,
  ),
  ChainTest(
    'restart_locked',
    'Restart, left locked',
    'Start, restart the phone and leave it locked for 6 minutes. Then unlock it, without opening the app, and wait 6 more.',
    _afterRestart,
    control: false,
    recordOnly: true,
  ),
  ChainTest(
    'night',
    'Night',
    'Start at bedtime, unplugged, phone lying still. It ends 5 hours later and makes no sound.',
    _night,
  ),
  ChainTest(
    'restricted',
    'Restricted battery use',
    'First set battery use of this app to "Restricted" in the phone\'s settings. Then start, close the app, wait 8 minutes.',
    _everyMinute,
    recordOnly: true,
  ),
  ChainTest(
    'force_stop',
    'Force stop',
    'Start, then press "Force stop" on the app\'s settings page. After 8 minutes open the app again.',
    _everyMinute,
    recordOnly: true,
    control: false,
  ),
  ChainTest(
    'withdrawn',
    'Permission withdrawn',
    'Start, then switch off "Alarms & reminders" for this app. After 12 minutes open the app and switch it on again.',
    _everyMinute,
    recordOnly: true,
    control: false,
    backstop: true,
  ),
  ChainTest(
    'three_days',
    'Three days alone',
    'Start together with the backup test. 18 silent fires, one every 4 hours. Do not open the app.',
    [
      14400,
      28800,
      43200,
      57600,
      72000,
      86400,
      100800,
      115200,
      129600,
      144000,
      158400,
      172800,
      187200,
      201600,
      216000,
      230400,
      244800,
      259200,
    ],
  ),
];

class LabPage extends StatefulWidget {
  const LabPage({super.key});

  @override
  State<LabPage> createState() => _LabPageState();
}

class _LabPageState extends State<LabPage> with WidgetsBindingObserver implements LabEvents {
  AppDb? _db;
  Json? _report;
  Map<String, String>? _checks;
  String? _busy;
  String? _message;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    LabEvents.setUp(this);
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
    unawaited(_start());
  }

  Future<void> _start() async {
    final db = _db = await openAppDb();
    await onInboxChanged();
    // Once per installation, so that a release build shows without a tap that every package answers (SPK-004).
    final events = (_report!['events']! as List).cast<Json>();
    if (!events.any((e) => e['kind'] == 'package_checks')) await _run('Packages', (_) => _checkPackages(db));
  }

  @override
  void dispose() {
    _timer?.cancel();
    LabEvents.setUp(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(onInboxChanged());
  }

  @override
  Future<void> onInboxChanged() async {
    final db = _db;
    if (db != null) await drain(db, NativeInbox());
    await _refresh();
  }

  /// From a computer, over ADB: the same work as the buttons.
  @override
  Future<void> onCommand(String name) async {
    final test = chainTests.where((t) => t.id == name).firstOrNull;
    await _run(name, (db) async {
      if (test != null) return _startChain(test);
      switch (name) {
        case 'burst':
          await startPresses(db, 'burst', 200, 100, cold: false);
        case 'cold':
          await startPresses(db, 'cold', 40, 45000, cold: true);
        case 'cold_short':
          await startPresses(db, 'cold_short', 6, 30000, cold: true);
        case 'stress':
          await stressTest(db);
        case 'widget':
          await _fillWidget();
        case 'pin':
          await api.pinWidget();
        case 'folder':
          await api.pickBackupFolder();
        case 'backup':
          await api.startBackup();
        default:
          throw ArgumentError(name);
      }
      return null;
    });
  }

  Future<void> _refresh() async {
    final report = await readReport();
    if (mounted) setState(() => _report = report);
  }

  Future<void> _run(String name, Future<String?> Function(AppDb db) work) async {
    final db = _db;
    if (db == null || _busy != null) return;
    setState(() {
      _busy = name;
      _message = null;
    });
    String? message;
    try {
      message = await work(db);
    } catch (e) {
      message = '$name failed: $e';
    }
    if (mounted) {
      setState(() {
        _busy = null;
        _message = message;
      });
    }
    await _refresh();
  }

  Future<String?> _checkPackages(AppDb db) async {
    final results = await runChecks(db);
    await api.logEvent('package_checks', jsonEncode(results));
    setState(() => _checks = results);
    return null;
  }

  Future<String?> _startChain(ChainTest test) async {
    await api.startChain(test.id, test.offsets, test.id != 'screen_off', test.control, test.backstop);
    return '${test.title} started.';
  }

  Future<String?> _fillWidget() async {
    await api.setWidgetRows([
      for (var i = 1; i <= 5; i++) WidgetRow(id: 'w-today-$i', day: 0, position: i, title: 'Today, row $i'),
      for (var i = 1; i <= 5; i++) WidgetRow(id: 'w-next-$i', day: 1, position: i, title: 'Next day, row $i'),
    ], 180);
    return 'The widget changes to "Next day" in 3 to 4 minutes. Close the app now.';
  }

  /// SPK-004: the save dialog must write exactly the bytes it was given.
  Future<String?> _saveReport() async {
    final bytes = Uint8List.fromList(utf8.encode(await api.report()));
    final uri = await FilePicker.saveFile(fileName: _reportName(), bytes: bytes, mimeType: 'application/json');
    if (uri == null) return 'Not saved.';
    await api.logEvent('report_saved', jsonEncode({'bytes': bytes.length, 'scheme': uri.scheme}));
    return 'Saved, ${bytes.length} bytes.';
  }

  Future<String?> _shareReport() async {
    final dir = await getTemporaryDirectory();
    final file = await File('${dir.path}/${_reportName()}').writeAsString(await api.report(), flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/json')]));
    return null;
  }

  String _reportName() => 'nagdone-lab-${DateTime.now().toIso8601String().substring(0, 16).replaceAll(':', '')}.json';

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final condition = report?['condition'] as Json?;
    return Scaffold(
      appBar: AppBar(title: const Text('Nagdone Lab')),
      body: report == null || condition == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              key: const Key('page'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              children: [
                const MarkdownBody(
                  data: 'Follow the **test guide** from top to bottom. Results appear here by themselves.',
                ),
                if (_busy != null) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
                if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!)),
                _Section('1. Prepare', [
                  _Step(
                    'Notifications',
                    Verdict(condition['notifications_allowed'] == true, _onOff(condition['notifications_allowed'])),
                    'Allow',
                    () => _run('Permission', (_) async {
                      await Permission.notification.request();
                      return null;
                    }),
                  ),
                  _Step(
                    'Alarms & reminders',
                    Verdict(condition['exact_allowed'] == true, _onOff(condition['exact_allowed'])),
                    'Allow',
                    () => api.openSettings('exact'),
                  ),
                  _Step(
                    'Nearby devices (Bluetooth)',
                    null,
                    'Allow',
                    () => _run('Permission', (_) async {
                      final status = await Permission.bluetoothConnect.request();
                      return 'Nearby devices: ${status.name}.';
                    }),
                  ),
                  _Step(
                    'Packages',
                    _checks == null
                        ? null
                        : Verdict(
                            !_checks!.values.any((v) => v.startsWith('FAILED')),
                            _checks!.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
                          ),
                    'Check',
                    () => _run('Packages', _checkPackages),
                  ),
                ]),
                _Section('2. Reminders', [
                  for (final test in chainTests)
                    _Step(
                      test.title,
                      chain(report, test.id, recordOnly: test.recordOnly),
                      'Start',
                      () => _run(test.title, (_) => _startChain(test)),
                      hint: test.steps,
                    ),
                ]),
                _Section('3. Done on a notification', [
                  _Step(
                    '200 presses in a row',
                    receiver(report, 'burst', 200),
                    'Start',
                    () => _run('Presses', (db) async {
                      await startPresses(db, 'burst', 200, 100, cold: false);
                      return 'Runs for about 20 seconds.';
                    }),
                  ),
                  _Step(
                    'Both databases under load',
                    stress(report),
                    'Start',
                    () => _run('Load', (db) async {
                      await stressTest(db);
                      return null;
                    }),
                    hint: 'Takes one to three minutes. Keep the app open.',
                  ),
                  _Step(
                    'App closed',
                    coldDrain(report, 'cold', 40),
                    'Start',
                    () => _run('Presses', (db) async {
                      await startPresses(db, 'cold', 40, 45000, cold: true);
                      return 'Started.';
                    }),
                    hint: 'Start, then swipe the app away. Leave it closed for 35 minutes.',
                  ),
                  _Step('One process', oneProcess(report), null, null),
                ]),
                _Section('4. Bluetooth', [
                  _Step(
                    'Connect and disconnect',
                    bluetooth(report),
                    null,
                    null,
                    hint: 'With the app closed, switch a paired device on and off, ten times. A silent notification appears each time.',
                  ),
                ]),
                _Section('5. Widget', [
                  _Step(
                    'Put the widget on the home screen',
                    null,
                    'Add',
                    () => _run('Widget', (_) async {
                      await api.pinWidget();
                      return null;
                    }),
                  ),
                  _Step(
                    'Tick and page turn',
                    widget_(report),
                    'Start',
                    () => _run('Widget', (_) => _fillWidget()),
                    hint: 'Start, close the app, tick two rows on the widget, then wait until it shows the next day.',
                  ),
                ]),
                _Section('6. Backup', [
                  _Step(
                    'Folder',
                    Verdict(
                      condition['folder_chosen'] == true ? true : null,
                      condition['folder_chosen'] == true ? 'chosen' : 'none yet',
                    ),
                    'Choose',
                    () => _run(
                      'Folder',
                      (_) async => await api.pickBackupFolder() ? 'Folder chosen.' : 'No folder chosen.',
                    ),
                  ),
                  _Step(
                    'A file every day',
                    backup(report),
                    'Start',
                    () => _run('Backup', (_) async {
                      await api.startBackup();
                      return 'Started. Now restart the phone and leave the app closed for three days.';
                    }),
                    hint: 'Start, restart the phone, do not open the app for three days.',
                  ),
                ]),
                _Section('7. Report', [
                  _Step('Save as a file', null, 'Save', () => _run('Save', (_) => _saveReport())),
                  _Step('Send it', null, 'Share', () => _run('Share', (_) => _shareReport())),
                  _Step('Phone', Verdict(null, _phone(condition)), null, null),
                ]),
              ],
            ),
    );
  }

  static String _onOff(Object? value) => value == true ? 'on' : 'off';

  static String _phone(Json c) =>
      '${c['manufacturer']} ${c['model']}, Android ${c['android']} (API ${c['api']}), ${c['build']}, '
      'standby bucket ${c['bucket']}, battery ${c['background_restricted'] == true
          ? 'restricted'
          : c['unrestricted_battery'] == true
          ? 'unrestricted'
          : 'optimised'}';
}

/// The name `widget` belongs to State.
Verdict widget_(Json report) => widget(report);

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        ...children,
      ],
    ),
  );
}

class _Step extends StatelessWidget {
  const _Step(this.title, this.verdict, this.action, this.onPressed, {this.hint});
  final String title;
  final Verdict? verdict;
  final String? action;
  final VoidCallback? onPressed;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (icon, color) = switch (verdict?.ok) {
      true => (Icons.check_circle, theme.colorScheme.primary),
      false => (Icons.error, theme.colorScheme.error),
      null => (Icons.circle_outlined, theme.colorScheme.outline),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(title),
      subtitle: hint == null && verdict == null ? null : Text([?hint, if (verdict != null) verdict!.text].join('\n')),
      trailing: action == null ? null : FilledButton.tonal(onPressed: onPressed, child: Text(action!)),
    );
  }
}
