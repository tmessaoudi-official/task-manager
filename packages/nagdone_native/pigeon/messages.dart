// The whole contract between Dart and native code (AND-005). Regenerate with:
//   dart run pigeon --input pigeon/messages.dart
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut: 'android/src/main/kotlin/app/nagdone/nagdone_native/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'app.nagdone.nagdone_native'),
    dartPackageName: 'nagdone_native',
  ),
)
enum SystemScreen { notifications, exactAlarms, battery, app }

enum PressKind { done, snooze }

/// The offsets of the phone's zone: each holds from its instant to the next one.
class ZoneRules {
  late List<int> fromMs;
  late List<int> offsetsSec;
}

class PhoneHealth {
  late bool notificationsOn;
  late bool channelsOpen;
  late bool exactAlarms;
  late bool batteryRestricted;
  late bool restrictedBucket;
  late String build;
}

class PlannedStep {
  late int atMs;
  late String channel;
}

/// A live run, for `run_state`.
class PlannedChain {
  late String id;
  late String itemId;
  late String title;
  late String detail;
  late String level;
  late List<PlannedStep> steps;
  late int snoozeCount;
}

class RunState {
  late String id;
  late int firstAtMs;
  late int nextStep;
  late int snoozeCount;
}

/// A row of `action_inbox`.
class Press {
  late String id;
  late int atMs;
  late PressKind kind;
  late String runId;
  late String itemId;
  int? untilMs;
  int? step0Ms;
}

class Fired {
  late String runId;
  late int plannedMs;
  late int firedMs;
  late bool catchUp;
}

@HostApi()
abstract class NativeApi {
  /// The private folder for the app database.
  String databaseFolder();
  ZoneRules zoneRules();
  PhoneHealth schedulerHealth();
  void askForNotifications();

  /// Opens a page of the phone's settings that belongs to this app.
  void openSystemScreen(SystemScreen which);

  List<RunState> readRunStates();
  List<Press> readInbox();
  void ackInbox(List<String> ids);
  void setNativeMeta(Map<String, String> entries);

  /// Replaces all live runs, posts what was missed and arms the rest (REM-005, REM-018).
  void syncRuns(List<PlannedChain> runs);
  List<Fired> readDeliveries(int sinceMs);

  /// The item whose notification started the app, once.
  String? takeLaunchRoute();
}

@FlutterApi()
abstract class NativeEvents {
  @asyncCallback
  void onInboxChanged();

  @asyncCallback
  void onOpenRoute(String itemId);
}
