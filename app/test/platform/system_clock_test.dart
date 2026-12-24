import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/platform/system_clock.dart';

void main() {
  test('the zone of the device keeps its offsets, clock changes included', () {
    final zone = SystemClock.zone();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var hour = 0; hour < 700 * 24; hour++) {
      final at = now + hour * Duration.millisecondsPerHour;
      expect(zone.timeZone(at).offset, DateTime.fromMillisecondsSinceEpoch(at).timeZoneOffset);
    }
  });

  test('the clock of the device gives instants, not local times', () {
    expect(const SystemClock().now().isUtc, isTrue);
  });
}
