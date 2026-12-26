# 13. Milestones

Phase 1 is delivered in a Phase 0 of experiments followed by six milestones. Each milestone ends with something the author uses daily. The requirements of a milestone are those tagged with it; list them with:

```
python3 tools/check-spec.py --list M1
```

Effort figures are rough planning numbers for one developer. [Speculative: derived from the report's 540-hour Phase 1 estimate, re-cut for the new scope; not measured] The adaptive rules of chapter 16 account for about 125 of these hours: 5 in M2, 40 in M3 and 80 in M6.

| Milestone | Outcome | Effort |
|---|---|---|
| P0 | The eight riskiest assumptions are tested on the reference phone | 60 h |
| M1 | Capture and remind: a usable daily app with reliable one-shot reminders | 200 h |
| M2 | Nag engine: recurring tasks and reminders that insist until decided | 155 h |
| M3 | Capture everywhere and full notes | 165 h |
| M4 | Moments and automatic backup | 75 h |
| M5 | Honest mirror | 120 h |
| M6 | Adaptive rules: the app adjusts to its user | 80 h |

Order matters: M1 before everything; M2 before M5 (the ledger needs chains); M3 and M4 can swap, except that NTE-011 needs the reminders on notes of M3 (NTE-010); M6 comes last (its rules read the history that M2 to M5 record).

## P0 — Experiments

Each experiment answers one question with a throwaway prototype and a short written result: question, method, measurements, verdict, consequence for the spec. An experiment that fails changes the spec before M1 starts; its fallback is stated here so that a failure is a decision already prepared, not a surprise.

**SPK-001** · P0 · android — Exact-alarm chain. Question: does a seven-fire chain armed one alarm at a time with `setAlarmClock` fire on time on the reference phone with the screen off, in forced Doze, across a reboot, with the app swiped from recents, and with the app held back in the background? The last condition is two: the user's battery setting on Restricted, and the Restricted standby bucket, which `adb` sets; Android keeps them apart, so each is tested and read by itself. Also record what a restart does while the battery setting is Restricted (REM-007), what a force stop from system settings does, what happens to a reminder that comes due after a restart while the phone is still locked (REM-007), and what happens to armed reminders when the exact-alarm permission is withdrawn (REM-006); for the last, try one extra inexact alarm kept a few minutes behind the earliest exact one, and record whether it closes the gap.
- Accept: every fire in the first four conditions is at most 5,000 ms late; the Restricted and force-stop results are recorded with their lateness or loss. Fallback if Restricted delays or drops fires: the fix-it banner and exemption request of REM-016 and AND-011 become mandatory steps of onboarding, and PRD-004's wording names the limit.
- iPhone: the matching question (pre-scheduled chain within the 64 budget) is LTR-003. [Inferred: chapter 10]

**SPK-002** · P0 · android — Two stores and the headless path. Question: can a notification button be handled entirely in Kotlin against the native store, then start a headless Flutter engine that reaches the plugin's channel API, drains into the app database and exits, with both stores intact under stress? Also confirm that the headless engine runs in the same process as the app, which `beginPass()` relies on (REM-005).
- Accept: receiver run time under 500 ms at the 95th percentile over 200 presses; headless drain completes within 10 seconds of the press in 95% of cases with the app not running; the stress test of REM-013 ends with `integrity_check` `ok` on both files. Fallback if the headless engine cannot be started reliably: drains happen only on app start and resume; chains are still stopped or snoozed natively at once, recurring tasks rely on the safety fire of REM-012, and UIX-014 keeps the display honest.
- iPhone: the matching question is LTR-002 and LTR-003. [Inferred: chapter 10]

**SPK-003** · P0 · android — Bluetooth wake. Question: is a manifest-registered receiver for `ACTION_ACL_CONNECTED` and `ACTION_ACL_DISCONNECTED` delivered to the app when it is not running, with `BLUETOOTH_CONNECT` granted, on the reference phone?
- Accept: ten connect and ten disconnect events with the app not running each produce a log line within 2 seconds. Fallback if not delivered: the companion-device path of MOM-010 is tested the same way; if that fails too, Moments move out of Phase 1 and the author is asked to confirm.
- iPhone: the matching question is LTR-005. [Verified: `BLUETOOTH_CONNECT` is required for these broadcasts from API 31, https://developer.android.com/develop/connectivity/bluetooth/bt-permissions, fetched 2026-11-29; delivery to a stopped app is the open part]

**SPK-004** · P0 · both — Toolchain. Question: does an empty app with the full Phase 1 package set of chapter 15 build in release mode on the pinned Flutter version for API 31 to the target API, and start on the CI emulators of QLT-001? Record the merged manifest's permissions (AND-002) and check that the save dialog of `file_picker` writes the bytes it is given.
- Accept: `flutter build apk --release` succeeds and the app starts on each of these emulators with every plugin initialised. Fallback if a package blocks the build: pin the previous Flutter line named in chapter 15, or replace the package; either change is recorded in chapter 15.

**SPK-005** · P0 · both — Recurrence. Question: does the `rrule` package produce the occurrences this spec requires for the subset of REC-002, including month ends, leap days and clock changes?
- Accept: a conformance corpus of at least 60 cases is written as a file in `corpus/` and passes behind the interface of REC-008. Fallback if cases fail: the subset is implemented directly in the domain layer (it has four frequencies and three modifiers) and the package is dropped.

**SPK-006** · P0 · both — Sync adoption. Question: can the Phase 1 app database later be handed to the sync engine as raw tables without rewriting it, and do rows written before sync was switched on reach the server?
- Accept: a prototype registers three tables of `schema.sql` (`items`, `reminders`, `item_tags`) as raw tables against a local test server, and rows inserted before registration appear on the server. Fallback if earlier rows are not uploaded: Phase 2 starts with a one-time step that queues every existing row for upload, in the same transaction that switches sync on, specified in LTR-007; nothing in Phase 1 changes.
- Basis: raw tables need the developer to install triggers that record local writes, and the documentation does not say what happens to rows that existed before. [Verified: https://docs.powersync.com/client-sdks/advanced/raw-tables.md, fetched 2026-11-29]

**SPK-007** · P0 · android — Background backup. Question: can a background worker, with the app never opened since a reboot, write a file into a folder granted through the system folder picker?
- Accept: on the reference phone a file appears in the chosen folder from a worker run after a reboot without opening the app, on three consecutive days. Fallback if the grant or the background write does not hold: automatic backup runs when the app is opened and when it goes to the background, and SAF-003's wording changes from "daily" to "each day the app is used".
- iPhone: the matching question is LTR-006. [Inferred: chapter 10]

**SPK-008** · P0 · android — Widget. Question: can a Glance widget inside the plugin package render rows from the native store, handle a checkbox tap without starting the Flutter engine, and turn the page at the start of the logical day?
- Accept: a prototype widget passes the two acceptance checks of AND-009. Fallback if Glance cannot be hosted in the plugin package: the widget moves to the app module and reads the same store, or the `home_widget` package is used with a preferences snapshot instead of `widget_rows`.
- iPhone: the matching question is LTR-002. [Verified: Glance 1.2.0 supports checkboxes and actions and no text input, exploration report §4.1]

**Exit of P0:** eight written results; every failed experiment has its fallback applied to this spec; the reference targets of QLT-001 are recorded; the repository skeleton builds in CI with the static checks of QLT-006.

## M1 — Capture and remind

Scope in one sentence: tasks, projects and tags; plain-text notes with their list; quick-add in English and French without recurrence; one-shot exact reminders with Done and Snooze from the notification, and the outcome of each run; Today, Inbox, Upcoming, Trash; settings; onboarding with the self-test; manual encrypted export and restore.

Built in this order: (1) app database, repositories, clock, ids, sort keys, the settings accessor; (2) the reminder domain: step 0, run creation and outcomes (REM-002, REM-003, REM-004, REM-020, NAG-013, NAG-018) and `planChain` in Dart; (3) parser and quick-add; (4) task screens and lists, the note screen and its list; (5) the plugin package: native store, `syncRuns()`, alarms, notifications, buttons, boot and zone handling, `planChain` in Kotlin; (6) drain, headless job, passes; (7) self-test, fix-it banner, delivery and diagnostic logs; (8) export and restore; (9) onboarding, settings screens, both languages.

In M1 every nag level behaves as a single fire (NAG-001): silent for `whisper`, on the `gentle` channel for the others. The snooze button offers 10 minutes only, and an unanswered reminder stays live until it is answered (NAG-013), except an early one, which ends when the due comes (NAG-018). `planChain` is nevertheless complete and tested in M1 (QLT-004); its two callers cut the plan to step 0 until M2 (REM-005).

**Exit of M1:** all M1 requirements done (QLT-012); the soak test of QLT-008 passes; the author has used the app as their only task list for 7 consecutive days with no missed reminder in the delivery log; an export made on the phone restores on an emulator.

## M2 — Nag engine

Scope: recurrence, its quick-add forms and the rings of an ignored task; the four levels and their chains; quiet hours; the snooze sheet; the decision sheet after two snoozes; Not today with slip reasons; the Decide card; future-self message; the full-screen alarm tier; the manufacturer guide; catch-up after downtime is already in M1 and is re-tested with chains. From chapter 16: recording the snooze choice (ADP-010) and the content of the group summary (ADP-015).

**Exit of M2:** all M2 requirements done; the soak test passes with `nag`-level chains; 14 days of daily use. Decision R7 is confirmed or adjusted by the author from that use (quiet hours, number of steps, gaps), and any change is made in `tools/nag_plan.py`, `corpus/nag-plan.tsv` and NAG-003 together.

## M3 — Capture everywhere and full notes

Scope: widget, Quick Settings tile, share target, app shortcuts; notes gain Markdown, links, pins and reminders; turning a line into a task; commitment detection; search; readable export. From chapter 16: the shared rules (ADP-001 to ADP-007), the duplicate hint, the project and tag hint, the repeat proposal, the linked note in a reminder and the notes for today, each with its switch.

**Exit of M3:** all M3 requirements done; 7 days of daily use including notes; the commitment corpus passes and the author's dismiss rate over that week is recorded as the first real measure of the detector.

## M4 — Moments and backup

Scope: Moments on Bluetooth connect and disconnect, the `&label` token, notes pinned to a Moment; automatic daily backup with retention and warnings. The path chosen by SPK-003 (manifest receiver or companion device) is recorded here before work starts.

**Exit of M4:** all M4 requirements done; 7 days of daily use with at least one car or headset Moment; a restore drill from an automatic backup onto an emulator.

## M5 — Honest mirror

Scope: time tracking; the ledger and kept rate; slip reasons; estimate ratio and hints; capacity meter with optional calendar busy time; slip forecast; zombies; reliability report; shutdown review.

**Exit of M5:** all M5 requirements done; 30 consecutive days of daily use with every reminder accounted for in the delivery log; every figure on the Mirror tab traced by hand once to its rows (PRD-007).

## M6 — Adaptive rules

Scope: the rules of chapter 16 that read history or capacity: the snooze order, the "At a Moment" snooze, the two level proposals, the day that fits, the blocker follow-up, the Inbox sort and the forgotten lists. M6 comes last on purpose: by then the app holds the weeks of snoozes, outcomes and estimates these rules need, recorded since M2.

**Exit of M6 and of Phase 1:** all Phase 1 requirements done; 14 days of daily use with every rule switched on; for each rule, the number of times it spoke and the author's accept and dismiss counts are recorded, and a rule dismissed more than half the time either has its thresholds changed in `tools/adapt_rules.py`, `corpus/adaptive.tsv` and chapter 16 together, or is removed; the Phase 1 exit report written, including the SAF-012 checklist and the list of what the author would change before Phase 2.
