/// What the phone allows (`schedulerHealth()`), as far as a reminder can suffer from it.
class SchedulerHealth {
  const SchedulerHealth({
    required this.notificationsOn,
    required this.channelsOpen,
    required this.exactAlarms,
    required this.batteryRestricted,
    required this.restrictedBucket,
    required this.build,
  });

  final bool notificationsOn, channelsOpen, exactAlarms;

  /// The user's battery setting and the standby bucket: Android keeps the two apart.
  final bool batteryRestricted, restrictedBucket;

  /// The fingerprint of the installed system.
  final String build;
}

/// The conditions of the banner on Today, the most important first (REM-016).
enum FixIt { notificationsOff, channelBlocked, noExactAlarms, heldBack, testFailed, notTested }

/// How the reliability self-test stands (REM-015). The last three are failures.
enum SelfTest { running, passed, late, missing, notPermitted }

/// The banner to show, or null when nothing stands in the way of a reminder. [testedBuild] is the system that the last
/// self-test ran on.
FixIt? fixIt(SchedulerHealth health, {required String? testedBuild, required SelfTest? lastTest}) {
  if (!health.notificationsOn) return FixIt.notificationsOff;
  if (!health.channelsOpen) return FixIt.channelBlocked;
  if (!health.exactAlarms) return FixIt.noExactAlarms;
  if (health.batteryRestricted || health.restrictedBucket) return FixIt.heldBack;
  return switch (lastTest) {
    SelfTest.late || SelfTest.missing || SelfTest.notPermitted => FixIt.testFailed,
    SelfTest.running => null,
    _ => testedBuild == health.build ? null : FixIt.notTested,
  };
}

/// [lateMs] is how late the test alarm came, or null when it has left no row.
SelfTest judgeSelfTest({
  required DateTime planned,
  required DateTime now,
  required int? lateMs,
  required bool exactAlarms,
}) {
  if (!exactAlarms) return SelfTest.notPermitted;
  if (lateMs != null) return lateMs <= 5000 ? SelfTest.passed : SelfTest.late;
  return now.isBefore(planned.add(const Duration(seconds: 60))) ? SelfTest.running : SelfTest.missing;
}
