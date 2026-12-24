import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartPackageName: 'lab_native',
    dartOut: 'lib/src/messages.g.dart',
    kotlinOut:
        'android/src/main/kotlin/app/nagdone/lab_native/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'app.nagdone.lab_native'),
  ),
)
/// One pending row of `action_inbox`.
class InboxAction {
  InboxAction(this.id, this.at, this.action, this.itemId);
  String id;
  int at;
  String action;
  String? itemId;
}

/// One row of the widget, for one logical day.
class WidgetRow {
  WidgetRow(this.id, this.day, this.position, this.title);
  String id;

  /// 0 for the current logical day, 1 for the next one.
  int day;
  int position;
  String title;
}

/// Results come back as JSON text: the lab only shows and exports them.
@HostApi()
abstract class LabApi {
  /// Model, versions, permissions, standby bucket, Doze state, exit reasons.
  String condition();

  /// SPK-001. Fires at the given seconds from now, one alarm armed at a time. [probesBeforeSec] adds alarms that
  /// long before each fire: they record the state of the phone, above all Doze, which the alarm clock of the fire ends
  /// minutes before it rings. [controlsBeforeSec] adds plain exact alarms that a phone in the state under test should
  /// hold back. [backstop] keeps one inexact alarm three minutes behind the exact one.
  void startChain(
    String test,
    List<int> offsetsSec,
    bool silent,
    List<int> probesBeforeSec,
    List<int> controlsBeforeSec,
    bool backstop,
  );
  void cancelChain(String test);

  /// SPK-002.
  List<InboxAction> readInbox(int limit);
  void ackInbox(List<String> ids);
  void headlessDone(String resultJson);

  /// Presses the Done button of [count] notifications, [gapMs] apart. With [cold] the process ends itself after
  /// each drain, so that the next press finds the app not running; then every press is started by an alarm.
  void startPresses(String test, int count, int gapMs, bool cold);
  void requestDrain();

  /// One notification with a real Done button, for the user to press.
  void postDone(String itemId);

  /// SPK-008.
  void setWidgetRows(List<WidgetRow> rows, int turnInSec);
  void pinWidget();

  /// SPK-007. Returns whether a folder was chosen and the grant persisted.
  @async
  bool pickBackupFolder();

  /// Fails when no folder was chosen.
  void startBackup();
  void stopBackup();

  /// SPK-003. Bluetooth events are recorded only between these two calls.
  void watchBluetooth(bool on);

  /// SPK-004. Whether the file behind [uri] holds exactly [bytes].
  bool holdsBytes(String uri, Uint8List bytes);

  void logEvent(String kind, String dataJson);

  /// Everything recorded so far, as one JSON document without personal data.
  String report();

  /// `ok` when the native store passes `PRAGMA integrity_check`.
  String integrity();
  void clearResults();

  /// One of: exact, notifications, battery, app.
  void openSettings(String which);
}

@FlutterApi()
abstract class LabEvents {
  void onInboxChanged();
  void onCommand(String name);
}
