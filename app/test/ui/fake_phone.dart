import 'package:nagdone/domain/clock.dart';
import 'package:nagdone/domain/drain.dart';
import 'package:nagdone/domain/health.dart';
import 'package:nagdone/domain/ports.dart';
import 'package:timezone/timezone.dart';

class MovingClock implements Clock {
  DateTime at = DateTime.utc(2026, 12, 2, 10);

  /// How much passes between two looks at the clock.
  Duration step = Duration.zero;

  @override
  DateTime now() => at = at.add(step);
}

/// Keeps what it is told, as native code does.
class FakePhone implements Phone {
  Location place = UTC;
  List<PlannedRun> armed = [];
  final states = <String, PhoneRun>{};
  final waiting = <InboxAction>[];
  var syncs = 0;
  PhoneSettings? settings;
  void Function()? change;
  void Function(String)? open;
  var asked = 0;
  final opened = <PhoneScreen>[];
  List<Delivery> came = [];
  var state = const SchedulerHealth(
    notificationsOn: true,
    channelsOpen: true,
    exactAlarms: false,
    batteryRestricted: false,
    restrictedBucket: false,
    build: 'b',
  );

  @override
  Future<Location> zone() async => place;

  @override
  Future<SchedulerHealth> health() async => state;

  @override
  Future<List<PhoneRun>> runs() async => [...states.values];

  @override
  Future<List<InboxAction>> inbox() async => [...waiting];

  @override
  Future<void> acknowledge(List<String> ids) async => waiting.removeWhere((action) => ids.contains(action.id));

  @override
  Future<void> sync(List<PlannedRun> runs, PhoneSettings settings) async {
    syncs++;
    armed = runs;
    this.settings = settings;
  }

  @override
  void listen({required void Function() onChange, required void Function(String item) onOpen}) {
    change = onChange;
    open = onOpen;
  }

  @override
  Future<String?> openedItem() async => null;

  @override
  Future<List<Delivery>> deliveries() async => came;

  @override
  Future<void> askForNotifications() async => asked++;

  @override
  Future<void> openScreen(PhoneScreen screen) async => opened.add(screen);
}
