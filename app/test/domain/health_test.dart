import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/health.dart';

final _planned = DateTime.utc(2026, 12, 2, 8);

SchedulerHealth phone({
  bool notifications = true,
  bool channels = true,
  bool exact = true,
  bool restricted = false,
  bool bucket = false,
  String build = 'b2',
}) => SchedulerHealth(
  notificationsOn: notifications,
  channelsOpen: channels,
  exactAlarms: exact,
  batteryRestricted: restricted,
  restrictedBucket: bucket,
  build: build,
);

void main() {
  FixIt? banner(SchedulerHealth health, {String? tested = 'b2', SelfTest? result = SelfTest.passed}) =>
      fixIt(health, testedBuild: tested, lastTest: result);

  test('REM-016: each condition has its banner, and a healthy phone has none', () {
    expect(banner(phone()), isNull);
    expect(banner(phone(notifications: false)), FixIt.notificationsOff);
    expect(banner(phone(channels: false)), FixIt.channelBlocked);
    expect(banner(phone(exact: false)), FixIt.noExactAlarms);
    expect(banner(phone(restricted: true)), FixIt.heldBack);
    expect(banner(phone(bucket: true)), FixIt.heldBack);
    expect(banner(phone(), result: SelfTest.late), FixIt.testFailed);
    expect(banner(phone(), result: SelfTest.missing), FixIt.testFailed);
    expect(banner(phone(), result: SelfTest.notPermitted), FixIt.testFailed);
    expect(banner(phone(), tested: null, result: null), FixIt.notTested);
    expect(banner(phone(build: 'b3')), FixIt.notTested);
  });

  test('REM-016: the first of several is shown', () {
    final all = phone(notifications: false, channels: false, exact: false, restricted: true, bucket: true, build: 'b3');
    expect(banner(all, result: SelfTest.late), FixIt.notificationsOff);
    expect(banner(phone(channels: false, exact: false, bucket: true)), FixIt.channelBlocked);
    expect(banner(phone(exact: false, bucket: true)), FixIt.noExactAlarms);
    expect(banner(phone(bucket: true, build: 'b3'), result: SelfTest.late), FixIt.heldBack);
    expect(banner(phone(build: 'b3'), result: SelfTest.late), FixIt.testFailed);
  });

  test('REM-016: a test that is still running raises no banner', () {
    expect(banner(phone(), result: SelfTest.running), isNull);
    expect(banner(phone(build: 'b3'), result: SelfTest.running), isNull);
    expect(banner(phone(exact: false), result: SelfTest.running), FixIt.noExactAlarms);
  });

  test('REM-015: the test passes at 5,000 ms or less, and fails without a row after a minute', () {
    SelfTest judge(int? lateMs, int seconds, {bool exact = true}) => judgeSelfTest(
      planned: _planned,
      now: _planned.add(Duration(seconds: seconds)),
      lateMs: lateMs,
      exactAlarms: exact,
    );
    expect(judge(null, -120), SelfTest.running);
    expect(judge(null, 59), SelfTest.running);
    expect(judge(null, 60), SelfTest.missing);
    expect(judge(5000, 6), SelfTest.passed);
    expect(judge(5001, 6), SelfTest.late);
    expect(judge(5000, 600), SelfTest.passed);
    expect(judge(100, 1, exact: false), SelfTest.notPermitted);
    expect(judge(null, -120, exact: false), SelfTest.notPermitted);
  });
}
