import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/ports.dart';

void main() {
  final now = DateTime.utc(2026, 12, 2, 10);

  test('REM-005: every part of a planned run that the phone shows or arms is a change for it', () {
    PlannedRun planned({
      String id = 'r',
      String title = 'call mum',
      String detail = '15:00',
      NagLevel level = NagLevel.nudge,
      int minute = 0,
    }) => PlannedRun(
      id: id,
      item: 'i',
      title: title,
      detail: detail,
      level: level,
      plan: [(step: 0, at: now.add(Duration(minutes: minute)), channel: Channel.gentle)],
      snoozeCount: 0,
    );
    final all = [
      planned(),
      planned(id: 's'),
      planned(title: 'call dad'),
      planned(detail: '16:00'),
      planned(level: NagLevel.alarm),
      planned(minute: 1),
    ];
    expect({for (final run in all) run.signature}, hasLength(all.length));
    expect(planned().signature, planned().signature);
  });
}
