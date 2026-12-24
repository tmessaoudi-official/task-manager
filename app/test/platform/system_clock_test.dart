import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/platform/system_clock.dart';

void main() {
  test('the clock of the device gives instants, not local times', () {
    expect(const SystemClock().now().isUtc, isTrue);
  });
}
