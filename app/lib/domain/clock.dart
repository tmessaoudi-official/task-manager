/// Where the time comes from (QLT-005). Domain and data code receive one of these and never ask the system.
abstract interface class Clock {
  DateTime now();
}
