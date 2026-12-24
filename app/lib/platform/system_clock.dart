import '../domain/clock.dart';

/// The only place that reads the time of the device.
class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now().toUtc();
}
