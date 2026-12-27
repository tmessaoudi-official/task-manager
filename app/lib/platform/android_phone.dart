import 'package:nagdone_native/nagdone_native.dart' as native;
import 'package:timezone/timezone.dart';

import '../domain/clock.dart';
import '../domain/drain.dart';
import '../domain/health.dart';
import '../domain/ports.dart';

/// The phone behind the generated calls of AND-005.
class AndroidPhone implements Phone, native.NativeEvents {
  AndroidPhone(this._clock);

  final Clock _clock;
  final _api = native.NativeApi();
  void Function() _onChange = () {};
  void Function(String) _onOpen = (_) {};

  Future<String> databaseFolder() => _api.databaseFolder();

  /// The offsets come from the phone itself, whose zone rules can be newer than those of the package (REM-002).
  @override
  Future<Location> zone() async {
    final rules = await _api.zoneRules();
    return Location(
      'phone',
      [minTime, ...rules.fromMs.skip(1)],
      [for (final (index, _) in rules.offsetsSec.indexed) index],
      [for (final offset in rules.offsetsSec) TimeZone(Duration(seconds: offset), isDst: false, abbreviation: 'phone')],
    );
  }

  @override
  Future<SchedulerHealth> health() async {
    final health = await _api.schedulerHealth();
    return SchedulerHealth(
      notificationsOn: health.notificationsOn,
      channelsOpen: health.channelsOpen,
      exactAlarms: health.exactAlarms,
      batteryRestricted: health.batteryRestricted,
      restrictedBucket: health.restrictedBucket,
      build: health.build,
    );
  }

  @override
  Future<void> askForNotifications() => _api.askForNotifications();

  @override
  Future<void> openScreen(PhoneScreen screen) => _api.openSystemScreen(native.SystemScreen.values.byName(screen.name));

  @override
  Future<List<PhoneRun>> runs() async => [
    for (final state in await _api.readRunStates())
      (
        run: NativeRun(state.id, step0: _instant(state.firstAtMs), snoozeCount: state.snoozeCount),
        posted: state.nextStep > 0,
      ),
  ];

  @override
  Future<List<InboxAction>> inbox() async => [
    for (final press in await _api.readInbox())
      switch (press.kind) {
        native.PressKind.done => InboxAction.done(
          press.id,
          at: _instant(press.atMs),
          item: press.itemId,
          run: press.runId,
        ),
        native.PressKind.snooze => InboxAction.snooze(
          press.id,
          at: _instant(press.atMs),
          run: press.runId,
          until: _instant(press.untilMs!),
          step0: press.step0Ms == null ? null : _instant(press.step0Ms!),
        ),
      },
  ];

  @override
  Future<void> acknowledge(List<String> ids) => _api.ackInbox(ids);

  @override
  Future<void> sync(List<PlannedRun> runs, PhoneSettings settings) async {
    await _api.setNativeMeta({
      'language': settings.language,
      'quiet_start': settings.quietStart,
      'quiet_end': settings.quietEnd,
    });
    await _api.syncRuns([
      for (final run in runs)
        native.PlannedChain(
          id: run.id,
          itemId: run.item,
          title: run.title,
          detail: run.detail,
          level: run.level.name,
          steps: [
            for (final fire in run.plan)
              native.PlannedStep(atMs: fire.at.millisecondsSinceEpoch, channel: fire.channel.name),
          ],
          snoozeCount: run.snoozeCount,
        ),
    ]);
  }

  @override
  Future<List<Delivery>> deliveries() async => [
    for (final fired in await _api.readDeliveries(
      _clock.now().subtract(const Duration(days: 90)).millisecondsSinceEpoch,
    ))
      (run: fired.runId, planned: _instant(fired.plannedMs), fired: _instant(fired.firedMs), catchUp: fired.catchUp),
  ];

  @override
  Future<String?> openedItem() => _api.takeLaunchRoute();

  @override
  void listen({required void Function() onChange, required void Function(String item) onOpen}) {
    _onChange = onChange;
    _onOpen = onOpen;
    native.NativeEvents.setUp(this);
  }

  @override
  Future<void> onInboxChanged() async => _onChange();

  @override
  Future<void> onOpenRoute(String itemId) async => _onOpen(itemId);

  static DateTime _instant(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
}
