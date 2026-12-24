/// Where the time comes from (QLT-005). Domain and data code receive one of these and never ask the system.
abstract interface class Clock {
  /// This instant, in UTC. What it means as a date or a time of day depends on the zone, see zone.dart.
  DateTime now();
}
