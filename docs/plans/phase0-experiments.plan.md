# phase0-experiments Plan

Goal: answer the eight Phase 0 questions of `docs/spec/13-milestones.md` (SPK-001 to SPK-008) with measurements, and apply the
prepared fallback of every experiment that fails, so that M1 starts on facts.

## Decisions Log
- [2026-12-22 00:35] AGREED: Start Phase 0; the user is asleep until about 08:00 on 2026-12-22 and asked for no questions and no blockers until then: finish everything that can be done without them.
- [2026-12-22 00:35] ASSUMED (review): One lab app for all phone experiments, exporting one report file — because the user installs once and copies no figures by hand (advisor agreed). Alternatives: one throwaway app per experiment; emulators only.
- [2026-12-22 00:35] ASSUMED (review): Accepting the Android SDK licences on the build machine — because no Android build is possible without them and the user asked for one (advisor agreed). Alternatives: build only in GitHub Actions, whose images have them accepted.
- [2026-12-22 00:35] ASSUMED (review): Build with the versions current on 2026-12-22 (Flutter 3.50.4, newest packages) and re-pin chapter 15 afterwards — because chapter 15 orders a re-read at SPK-004. Alternatives: the pins of 2026-11-29.

## Formal Plan

### Shape

One Android app, **Nagdone Lab** (`spikes/lab`, application id `app.nagdone.lab`), holds every experiment that needs the phone.
It is throwaway code. It guides the user through each test, records its own measurements in a native store, and exports one JSON
report through the share sheet. Two experiments need no phone: recurrence and sync.

| Experiment | Runs where | Prototype | Evidence |
|---|---|---|---|
| SPK-004 Toolchain | this session, then CI emulators at API 31 and 36 | the lab app with the full package set of chapter 15 | release build, merged permission list, start on both emulators, file saved by `file_picker` |
| SPK-005 Recurrence | this session | `spikes/recurrence` (Dart) | `docs/spec/corpus/recurrence.tsv`, at least 60 hand-checked cases, a second engine as cross-check |
| SPK-006 Sync adoption | this session (Docker) | `spikes/sync` | rows written before registration, seen or not on the server |
| SPK-001 Exact-alarm chain | emulator first, then the phone | lab app | lateness of every fire per condition |
| SPK-002 Two stores, headless path | emulator first, then the phone | lab app | receiver time p95, drain time, integrity check, same process id |
| SPK-003 Bluetooth wake | phone only | lab app | connect and disconnect events with the app not running |
| SPK-007 Background backup | emulator first, then the phone | lab app | one file a day for three days after a reboot |
| SPK-008 Widget | emulator first, then the phone | lab app | the two checks of AND-009 |

### Rules that keep the results honest

- Each on-device test records what the system reports beside what it measures: model, Android version and build, standby bucket,
  exact-alarm permission, battery-optimisation state, Doze state, wall clock and time since boot.
- Lateness is measured against the time given to the alarm call, on both clocks, so that a clock correction is not read as lateness.
- A result needs a control: a fire that must be late or lost (a plain inexact alarm beside the exact one) shows that the test
  condition was really active.
- An emulator result shows that the lab works. It is never written as the answer to a question whose acceptance names the reference phone, and no fallback is applied from it.
- The lab core runs on both emulators before the phone sees it. A failure there is a bug in the lab, not a fact about the phone.
- Reports hold no personal data: Bluetooth devices appear as a number, folders as a yes or no, never by name.

### Order

1. Toolchain in the git-ignored `var/`, set up by a committed script with versions and checksums; lab skeleton with every
   package; release build (SPK-004, first half).
2. CI on emulators at API 31 and 36. This machine has no hardware acceleration, so CI is the only place where the lab runs on
   Android before the phone does.
3. SPK-005 and SPK-006 in parallel, since neither needs the lab.
4. SPK-001 in the lab, then SPK-002, 003, 007 and 008, each with tests. The logic that needs no Android (store, lateness, report)
   is plain Kotlin with unit tests.
5. One APK with all the phone tests and a guide; the report file comes back from the user.
6. Results in `docs/spikes/`, fallbacks applied to the spec, chapter 15 re-pinned after the release build passes.

### Rollback

Everything lives in `spikes/`, `docs/spikes/`, one corpus file and one CI workflow; removing them restores the present state.

## Status
<!-- progress-block v1 -->
| # | Step | Size | State | Evidence | Files |
|---|------|------|-------|----------|-------|
| 1 | Toolchain script, lab skeleton, release build with the full package set | M | doing | - | spikes/lab/**, spikes/toolchain.sh |
| 2 | CI: build, permissions, emulator tests at API 31 and 36 | M | todo | - | .github/workflows/** |
| 3 | SPK-005 recurrence corpus and verdict | M | todo | - | spikes/recurrence/**, docs/spec/corpus/recurrence.tsv |
| 4 | SPK-006 sync adoption prototype and verdict | M | todo | - | spikes/sync/** |
| 5 | SPK-001 lab part built and tested (not the answer) | L | todo | - | spikes/lab/** |
| 6 | SPK-002 lab part built and tested (not the answer) | L | todo | - | spikes/lab/** |
| 7 | SPK-003, SPK-007, SPK-008 lab parts built and tested (not the answers) | L | todo | - | spikes/lab/** |
| 8 | APK and test guide handed to the user | S | todo | - | docs/spikes/** |
| 9 | Phone report read, results written, fallbacks applied, pins updated | M | todo | - | docs/spikes/**, docs/spec/** |
<!-- /progress-block -->
### Blocked
### Needs input
- User: run the lab app on the reference phone and send back the report; name the phone (QLT-001).
### Needs research
### Fragile
### Known issues
