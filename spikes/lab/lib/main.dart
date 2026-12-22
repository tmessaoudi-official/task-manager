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
  const ChainTest(this.id, this.title, this.steps, this.offsets, {this.probes = const [], this.backstop = false});
  final String id, title, steps;

  /// Seconds from the start; [probes]: seconds before each fire at which the phone's state is looked at.
  final List<int> offsets, probes;
  final bool backstop;
}

const _everyMinute = [60, 120, 180, 240, 300, 360, 420];

/// Ten minutes for the restart, then one fire a minute.
const _afterRestart = [600, 660, 720, 780, 840, 900, 960];

/// The first steps of a nag chain (NAG-003) after three hours, and again after six: a phone needs about an hour without a
/// near alarm before it sleeps deeply, and leaves that sleep up to an hour before an alarm clock is due. The checks in
/// the hour before that show whether it slept.
const _night = [10800, 11100, 11700, 21600, 21900, 22500, 23400];
const _beforeEachGroup = [5700, 4800, 3900, 1500];

const chainTests = [
  ChainTest('screen_off', 'Screen off', 'Start, then turn the screen off for 8 minutes.', _everyMinute),
  ChainTest(
    'swiped',
    'App closed',
    'Start, then swipe the app away from the recent apps. Wait 8 minutes.',
    _everyMinute,
  ),
  ChainTest(
    'restart',
    'Restart',
    'Start, restart the phone at once and unlock it. Do not open the app. Wait 17 minutes.',
    _afterRestart,
  ),
  ChainTest(
    'restart_locked',
    'Restart, left locked',
    'Start, restart the phone at once and leave it locked for 12 minutes. Then unlock it, without opening the app, and '
        'wait 5 more.',
    _afterRestart,
  ),
  ChainTest(
    'force_stop',
    'Force stop',
    'Start, then press "Force stop" on the app\'s settings page. After 8 minutes open the app again.',
    _everyMinute,
  ),
  ChainTest(
    'withdrawn',
    'Permission withdrawn',
    'Start, open the phone\'s settings yourself and switch off "Alarms & reminders" for this app. Then press Home, not '
        'Back. After 14 minutes open the app and switch it on again.',
    _everyMinute,
    backstop: true,
  ),
  ChainTest(
    'restricted',
    'Restricted battery use',
    'First set battery use of this app to "Restricted" in the phone\'s settings; on newer phones, switch off "Allow '
        'background usage". Then start, swipe the app away from the recent apps and wait 8 minutes. Afterwards set '
        'battery use back as it was.',
    _everyMinute,
  ),
  ChainTest(
    'night',
    'Night',
    'Start at bedtime, unplugged, the phone lying still. It ends 6½ hours later and makes no sound.',
    _night,
    probes: _beforeEachGroup,
  ),
  ChainTest(
    'three_days',
    'Three days alone',
    'Start together with the backup test. 20 silent fires, one every 4 hours. Do not open the app, and keep '
        'the phone switched on and charged.',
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
      273600,
      288000,
    ],
    probes: _beforeEachGroup,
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
    final report = _report!;
    if (hasStarted(report, 'backup_started') && backup(report).ok == null && mounted) {
      setState(
        () => _message =
            'You opened the lab during the backup test. If its three days are not over yet: restart the phone now, and '
            'they count again from there.',
      );
    }
    // Once per installation, so that a release build shows without a tap that every package answers (SPK-004).
    if (packages(report).ok == null) await _run('Packages', (_) => _checkPackages(db));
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
    if (db != null) {
      await drain(db, NativeInbox());
      await _countTicked(db);
    }
    await _refresh();
  }

  /// AND-009: what was ticked on the widget is done in the app once it is opened.
  Future<void> _countTicked(AppDb db) async {
    final (rows, applied) = widgetTicks(await readReport());
    if (rows.isEmpty || applied) return;
    final done = await db.count("status = 'done' AND id IN (${rows.map((r) => "'$r'").join(', ')})");
    await api.logEvent('widget_applied', jsonEncode({'done': done}));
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
          await _fillWidget(db);
        case 'widget_seen':
          await api.logEvent('widget_seen', jsonEncode({'tick': true, 'turn': true}));
        case 'bluetooth':
          await api.watchBluetooth(true);
        case 'real_done':
          await _postDone(db);
        case 'save':
          return _saveReport();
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
    return null;
  }

  Future<String?> _startChain(ChainTest test) async {
    await api.startChain(test.id, test.offsets, test.id != 'screen_off', test.probes, test.backstop);
    return '${test.title} started.';
  }

  /// Starts [id] from its button, unless the phone is not set up for it or another test would be spoiled.
  Future<void> _begin(String id, String title, Future<String?> Function(AppDb db) work) async {
    final now = (await readReport())['condition']! as Json;
    final wrong = now['notifications_allowed'] != true
        ? 'Switch on notifications first, under Prepare.'
        : now['exact_allowed'] != true
        ? 'Switch on "Alarms & reminders" first, under Prepare.'
        : id == 'bluetooth' && now['bluetooth_allowed'] != true
        ? 'Allow "Nearby devices" first, under Prepare.'
        : id != 'restricted' && now['background_restricted'] == true
        ? 'Battery use of this app is still restricted. Set it back as it was first.'
        : null;
    if (wrong != null) return setState(() => _message = wrong);
    if (id == 'restricted' &&
        now['background_restricted'] != true &&
        !await _ask(
          'Battery use is not restricted',
          'The phone does not report it for this app. Set it in the phone\'s settings first, or start anyway if you did.',
          'Start anyway',
        )) {
      return;
    }
    if (id == 'backup' &&
        hasStarted(_report!, 'backup_started') &&
        !await _ask('The backup test has already begun', 'Starting again counts its days from zero.', 'Start again')) {
      return;
    }
    final running = (now['running']! as List).cast<String>();
    if (running.isNotEmpty && id != 'backup') {
      final names = running
          .map((r) => chainTests.where((t) => t.id == r).firstOrNull?.title ?? 'App closed')
          .join(', ');
      if (!await _ask('Still running: $names', 'Starting "$title" ends it, and its result is lost.', 'Start')) return;
      for (final other in running) {
        await api.cancelChain(other);
      }
    }
    await _run(title, work);
  }

  Future<bool> _ask(String title, String text, String yes) async =>
      await _question(title, text, [('Cancel', false), (yes, true)]) ?? false;

  /// Yes, no, or null for "not sure".
  Future<bool?> _askWhatYouSaw(String title, String text) =>
      _question(title, text, const [('Not sure', null), ('No', false), ('Yes', true)]);

  Future<bool?> _question(String title, String text, List<(String, bool?)> answers) => showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        for (final (label, value) in answers)
          TextButton(onPressed: () => Navigator.pop(context, value), child: Text(label)),
      ],
    ),
  );

  Future<String?> _postDone(AppDb db) async {
    await db.addTask('item-by_hand', 'Press Done by hand');
    await api.postDone('item-by_hand');
    return 'Now swipe the app away and tap Done on the notification.';
  }

  Future<String?> _stopBluetooth() async {
    final times = TextEditingController();
    final counted = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('How many times did you switch the device on and off again?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('The lab saw: ${bluetooth(_report!).text}.'),
            TextField(controller: times, autofocus: true, keyboardType: TextInputType.number),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, int.tryParse(times.text.trim())),
            child: const Text('Next'),
          ),
        ],
      ),
    );
    if (counted == null) return 'Please enter a number. The test is still running.';
    final prompt = await _askWhatYouSaw(
      'Did the notifications come in time?',
      'Compare with the phone itself: did each one appear within about two seconds of the phone showing the device as '
          'connected or disconnected? How long the device took does not matter.',
    );
    await api.watchBluetooth(false);
    await api.logEvent('bluetooth_counted', jsonEncode({'times': counted, 'prompt': prompt}));
    return null;
  }

  Future<String?> _askAboutWidget() async {
    final tick = await _askWhatYouSaw(
      'When you ticked a row',
      'Did the line through the text appear within about one second?',
    );
    if (!mounted) return null;
    final turn = await _askWhatYouSaw(
      'The next day',
      'Did the widget show "Next day" before you opened the app again?',
    );
    await api.logEvent('widget_seen', jsonEncode({'tick': tick, 'turn': turn}));
    return null;
  }

  Future<String?> _fillWidget(AppDb db) async {
    for (var i = 1; i <= 5; i++) {
      await db.addTask('w-today-$i', 'Today, row $i');
      await db.addTask('w-next-$i', 'Next day, row $i');
    }
    await api.setWidgetRows([
      for (var i = 1; i <= 5; i++) WidgetRow(id: 'w-today-$i', day: 0, position: i, title: 'Today, row $i'),
      for (var i = 1; i <= 5; i++) WidgetRow(id: 'w-next-$i', day: 1, position: i, title: 'Next day, row $i'),
    ], 180);
    return 'The widget changes to "Next day" in 3 to 4 minutes. Swipe the app away from the recent apps now.';
  }

  /// SPK-004: the save dialog must write exactly the bytes it was given.
  Future<String?> _saveReport() async {
    final bytes = Uint8List.fromList(utf8.encode(await api.report()));
    final uri = await FilePicker.saveFile(fileName: _reportName(), bytes: bytes, mimeType: 'application/json');
    if (uri == null) return 'Not saved.';
    Object? error;
    final same = await api.holdsBytes('$uri', bytes).catchError((Object e) {
      error = e;
      return false;
    });
    await api.logEvent(
      'report_saved',
      jsonEncode({
        'bytes': bytes.length,
        'scheme': uri.scheme,
        // Without the file name: folders of the user stay out of the report.
        'place': RegExp(r'^/document/[a-z]+(?=:|%3A)').stringMatch('$uri') ?? 'other',
        'same': same,
        'error': error?.toString().split('\n').first.replaceAll(RegExp(r'\S*/\S*'), '…'),
      }),
    );
    return null;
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
    final running = (condition?['running'] as List?)?.cast<String>() ?? const <String>[];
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
                    Verdict(condition['bluetooth_allowed'] == true, _onOff(condition['bluetooth_allowed'])),
                    'Allow',
                    () => _run('Permission', (_) async {
                      await Permission.bluetoothConnect.request();
                      return null;
                    }),
                  ),
                  _Step(
                    'Battery use',
                    Verdict(
                      condition['background_restricted'] != true,
                      condition['background_restricted'] == true
                          ? 'Restricted: only for the test of that name'
                          : condition['unrestricted_battery'] == true
                          ? 'Unrestricted'
                          : 'Optimised, as it should be',
                    ),
                    'Settings',
                    () => api.openSettings('app'),
                  ),
                  _Step('Packages', packages(report), 'Check', () => _run('Packages', _checkPackages)),
                ]),
                _Section('2. Reminders', [
                  for (final test in chainTests)
                    _Step(
                      test.title,
                      chain(report, test.id),
                      running.contains(test.id) ? 'Running' : 'Start',
                      () => _begin(test.id, test.title, (_) => _startChain(test)),
                      hint: test.steps,
                    ),
                ]),
                _Section('3. Done on a notification', [
                  _Step(
                    '200 presses in a row',
                    receiver(report, 'burst'),
                    'Start',
                    () => _begin('burst', '200 presses in a row', (db) async {
                      await startPresses(db, 'burst', 200, 100, cold: false);
                      return 'Runs for about 20 seconds.';
                    }),
                  ),
                  _Step(
                    'Both databases under load',
                    stress(report),
                    'Start',
                    () => _begin('stress', 'Both databases under load', (db) async {
                      await stressTest(db);
                      return null;
                    }),
                    hint: 'Takes one to three minutes. Keep the app open.',
                  ),
                  _Step(
                    'App closed',
                    coldDrain(report, 'cold'),
                    running.contains('cold') ? 'Running' : 'Start',
                    () => _begin('cold', 'App closed', (db) async {
                      await startPresses(db, 'cold', 40, 45000, cold: true);
                      return 'Started.';
                    }),
                    hint: 'Start, then swipe the app away. Leave it closed for 35 minutes.',
                  ),
                  _Step(
                    'Press Done yourself',
                    realDone(report),
                    'Start',
                    () => _begin('real_done', 'Press Done yourself', _postDone),
                    hint: 'Start, swipe the app away, then tap Done on the notification.',
                  ),
                  _Step('One process', oneProcess(report), null, null),
                ]),
                _Section('4. Bluetooth', [
                  _Step(
                    'Connect and disconnect',
                    bluetooth(report),
                    condition['bluetooth_watched'] == true ? 'Stop' : 'Start',
                    condition['bluetooth_watched'] == true
                        ? () => _run('Bluetooth', (_) => _stopBluetooth())
                        : () => _begin('bluetooth', 'Bluetooth', (_) async {
                            await api.watchBluetooth(true);
                            return 'Started. Swipe the app away.';
                          }),
                    hint:
                        'Start and swipe the app away. Switch a paired device on and off again, ten times, and count. A '
                        'silent notification appears each time. Then open the app and tap Stop.',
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
                    () => _begin('widget', 'Widget', _fillWidget),
                    hint:
                        'Start, swipe the app away from the recent apps, tick two rows on the widget and watch how fast they '
                        'are struck through. Then wait until it shows the next day.',
                  ),
                  _Step(
                    'What you saw',
                    null,
                    'Answer',
                    hasStarted(report, 'widget_started') ? () => _run('Widget', (_) => _askAboutWidget()) : null,
                    hint: 'Two questions, after the widget has shown the next day.',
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
                    condition['folder_chosen'] == true
                        ? () => _begin('backup', 'Backup', (_) async {
                            await api.startBackup();
                            return 'Started. Now restart the phone and leave the app closed for three days.';
                          })
                        : null,
                    hint: 'Start, restart the phone, do not open the app for three days.',
                  ),
                ]),
                _Section('7. Report', [
                  const Text(
                    'The report holds the phone\'s model, Android version and time zone; the times at which the lab was '
                    'started and ended and at which its alarms and taps happened, each with the state of the phone: '
                    'screen, lock, charging, sleep, power saving; and, during the Bluetooth test, when a device '
                    'connected, by number. No names, no addresses, nothing about other apps.',
                  ),
                  _Step('Save as a file', saved(report), 'Save', () => _run('Save', (_) => _saveReport())),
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
      // A test that only records what happens has no pass mark, but it is done.
      null when verdict?.text.startsWith('recorded') ?? false => (Icons.task_alt, theme.colorScheme.primary),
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
