# 12. Quality

A requirement is done when its acceptance line is demonstrated by a test that runs in CI or, where a real phone is needed, by a recorded manual run on the reference phone. "It works on my phone" without a record does not count.

## 12.1 Reference devices

**QLT-001** · P0 · both — Three reference targets are fixed at the start of Phase 0 and written into the Phase 0 report: (a) the reference phone, which is the author's daily Android phone, recorded with its model, manufacturer, Android version and battery settings; (b) a CI emulator at API 31; (c) CI emulators at the target API of chapter 15, one with its first release and one with its newest, and one at the API before it. Every figure in this spec that says "on the reference phone" is measured on (a); every automated device test runs on (b) and (c).
- Accept: the Phase 0 report names the three targets, and the CI configuration starts all these emulators.

## 12.2 Tests

**QLT-002** · M1 · both — Test levels. *Unit* (pure Dart, no device): the parser against `corpus/quick-add.tsv`, commitment detection against `corpus/commitments.tsv`, `planChain` against `corpus/nag-plan.tsv`, promises and outcomes against `corpus/outcomes.tsv`, the adaptive rules against `corpus/adaptive.tsv`, recurrence against `corpus/recurrence.tsv`, insight formulas, sort keys, export format. *Data* (Dart with an in-memory database): repositories, invariants of DAT-010, migrations, drain idempotency. *Native unit* (Kotlin, JVM): `planChain` against the same corpus, native store operations, zone-change shifting. *Widget and golden* (Flutter test): every screen of chapter 8 in two themes and two languages. *Device* (emulator, instrumented): alarms, notifications and their buttons, boot and zone-change handling, widget, tile, share, Moments with a simulated Bluetooth broadcast, backup folder. *Manual on the reference phone*: the checklist of QLT-007.
- Accept: CI runs the first five levels on every pull request; the coverage report shows at least 90% line coverage for the `domain` layer and at least 80% for `data`.

**QLT-003** · M1 · both — The six corpora in `corpus/` are the single source of expected behaviour for parsing, commitment detection, chain planning, promises and outcomes, the adaptive rules and recurrence. Dart, Kotlin and later Swift tests read these files directly; expected values are never copied into test code. A change of behaviour is made by changing the corpus first.
- Accept: deleting one row from a corpus file reduces the number of executed test cases by one in each implementation that reads it.

**QLT-004** · M1 · both — `planChain` exists in Dart and in Kotlin (and later Swift), because native code must re-plan a chain after a snooze with no Dart running (REM-010). The implementations are kept identical in behaviour by the shared corpus and by a property test that compares 10,000 random inputs between the Dart implementation and the reference `tools/nag_plan.py`.
- Accept: both unit suites pass all corpus rows; the property test reports zero differences.

**QLT-005** · M1 · both — Time is injected. Domain and data code never read the system clock or zone directly; they receive a clock object, which gives instants in UTC, and the current zone. Tests run with fixed clocks and with zones Europe/Paris, America/New_York, Australia/Lord_Howe and Europe/Amsterdam, which the package's smaller data set lacks.
- Accept: a check fails the build when the time is read outside the single clock implementation, or when domain or data code builds a time in the zone of the device; the unit suite passes under all four zones.

**QLT-006** · M1 · both — Static checks in CI, each failing the build: Dart analysis with no warnings; formatting; the import rules of AND-003; the manifest permission check of AND-002; the file-ownership check of DAT-006; the channel-code check of AND-005; the user-facing string check of PRD-006; the dependency audit of SAF-011; `python3 tools/check-spec.py`; the reference models of the reminder rules and of recurrence. What the Dart analyser cannot see is checked by `tools/check-code.py`, and `tools/test_check_code.py` proves each of its checks with a planted error. That script also refuses a Python tool that defines a name twice, because the second definition silently replaces the first.
- Accept: a pull request that breaks any one of these checks is reported as failed by CI with the name of the check.

**QLT-007** · M1 · android — Manual reliability checklist on the reference phone, run before each milestone is declared done and after every OS update: self-test; a reminder with the screen off for 30 minutes; a reminder in forced Doze; a reminder across a reboot, once unlocked at once and once left locked past the reminder time, with the time of the unlock noted; a restart with the battery setting of the app on Restricted, where the banner of REM-016 must have been shown before it; a reminder with the app swiped from recents; Done and Snooze from the lock screen; a zone change; for M2 a full `nag` chain left untouched; for M4 a Moment with the app not running. Results are recorded with the delivery-log figures.
- Accept: the milestone report contains the filled checklist with the lateness of each fire.
- iPhone: the same checklist without Doze and reboot rows, plus force-quit and Focus rows, defined in the Phase 2 spec. [Inferred: follows from chapter 10]

**QLT-008** · M1 · android — Soak test. Before a milestone that changes the reminder path is declared done, 100 test reminders are scheduled at random times over 48 hours on the reference phone in normal use. Pass: 100 delivered, at least 99 within 5,000 ms, none more than 60 seconds late.
- Accept: the delivery log export for the soak period shows the three figures.
- iPhone: pass criterion is delivery of all 100; lateness is not measurable (REM-008). [Inferred: follows from pre-scheduling]

## 12.3 Budgets

**QLT-009** · M1 · both — Performance budgets on the reference phone, each with its owning requirement: quick-add ready in 300 ms (CAP-001); parse median 5 ms (CAP-013); cold start 1,500 ms with 2,000 items (UIX-002); from M3, search 100 ms at the 95th percentile with 10,000 items (TSK-012); from M3, duplicate lookup 50 ms at the 95th percentile with 10,000 items (ADP-020); from M5, Mirror first frame 300 ms with 20,000 runs (INS-018); notification button handled in 500 ms (AND-007); export of 2,000 items in 5 seconds (SAF-001). Release package size at most 40 MB.
- Accept: a benchmark job on the reference phone prints each figure next to its budget and fails when one is exceeded by more than 10%.

**QLT-010** · M1 · both — Battery. The app holds no wake lock outside the few hundred milliseconds of an alarm receiver, runs no periodic job more often than once a day, and never polls.
- Accept: after 24 hours of normal use on the reference phone, the system battery screen attributes less than 1% to the app.

## 12.4 Diagnostics and process

**QLT-011** · M1 · both — The app keeps a local diagnostic log of the last 2,000 events: scheduler passes, drains, native re-arms, permission changes, errors. Both sides write to `diag_log` in the native store (section 2.4), Dart through `appendDiagnostics()`, so that native events are recorded with no Dart running and a failing app database can still report itself. It records ids and counts, never titles or bodies; of an error it keeps the type, the code and the stack trace, never the message text, because database messages can repeat the values of a statement. It is visible in Settings → Reliability and included in "Copy details". Nothing is sent anywhere.
- Accept: after a forced error, the log shows the error with a timestamp and the "Copy details" text contains it; after a restart of the phone with no app open, the log shows the native re-arm; a failed write of a seeded task title leaves no trace of that title in the log.

**QLT-012** · M1 · both — Definition of done for a requirement: its acceptance line is covered by an automated test or a recorded manual check; code is reviewed; static checks pass; both languages are complete; the requirement ID appears in the test name or the manual record. An acceptance line that also covers what a later milestone adds is run for the parts that exist, and again in full in the milestone that adds the rest. Definition of done for a milestone: every requirement tagged with it is done, the checklist of QLT-007 is recorded, and the milestone's exit criteria in chapter 13 are met.
- Accept: the milestone report lists every requirement ID of the milestone with a link to its test or record; `python3 tools/check-spec.py --list M1` and the report list the same IDs.

**QLT-013** · M1 · both — Versions are pinned (chapter 15) and the lock file is committed. A dependency is added only with a recorded reason, a check that it is maintained, and a check that it does not request the network permission (`INTERNET`).
- Accept: the lock file is present in the repository; the dependency audit of SAF-011 runs in CI.
