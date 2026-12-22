# 3. Reminders and the nag engine

This is the product core. A reminder that does not fire, or a nag that cannot be ended by a decision, is a defect of the highest severity.

## 3.1 Vocabulary

| Term | Meaning |
|---|---|
| Reminder | A rule attached to an item: fire at an absolute time, relative to the due time, or at a Moment. Table `reminders`. |
| Run | One occurrence of a reminder actually playing out. Table `reminder_runs`. It is also one promise in the ledger. |
| Fire | One notification being posted. |
| Chain | The ordered fires of one run: step 0, then escalation steps 1 to 6 at most. |
| Plan | The chain with a concrete time and channel for each step, produced by `planChain`. Stored in `run_state.plan_json`. |
| Pass | One full recomputation of what should be armed (REM-005). |
| Drain | Applying to the app database what native code recorded while Dart was away (REM-011). |
| Level | How hard a run nags: `whisper`, `nudge`, `nag` or `alarm`. |
| Live | A run whose outcome is not yet decided. |

Division of work: **Dart decides, native delivers.** Dart computes fire times, creates runs and plans, and applies every effect on items in the app database. Native code (Kotlin on Android) keeps its own copy of each live run in the native store, arms alarms, posts notifications, handles the notification buttons while the Flutter engine is not running, and records what happened for Dart to collect. The two sides never open each other's database file (DAT-006).

```
            app database (Dart only)                 native store (native only)
 item saved ─► reminders ─► reminder_runs ──syncRuns()──► run_state ─► AlarmManager
                                 ▲                            │ alarm fires
                                 │                            ▼
                       drain: readInbox()            notification + deliveries
                       apply + applied_actions                │ button pressed
                       ackInbox() ◄──────── action_inbox ◄────┘
```

## 3.2 Computing and scheduling

**REM-001** · M1 · both — A reminder fires with no network connection. Nothing in the path from "task saved" to "notification shown" performs or waits for network input or output.
- Accept: with the phone in airplane mode since boot, a task created with a due time 3 minutes ahead fires on time.

**REM-002** · M1 · both — The instant of step 0 is computed as follows. Absolute: `reminders.at_date` + `reminders.at_time` interpreted in `reminders.at_tz`, or in the phone's current zone when the zone is `NULL`. Relative: the task's due instant plus `reminders.offset_min` minutes, where an all-day due uses the `all_day_reminder_time` setting as its time and the due zone follows the same floating rule. A local time that does not exist (clock moved forward) is shifted forward by the length of the gap; a local time that occurs twice (clock moved back) uses the first occurrence.
- Accept: in Europe/Paris, a reminder at `2027-03-28 02:30` resolves to 03:30 CEST; one at `2027-10-31 02:30` resolves to the first 02:30 (CEST, UTC+2). The same two cases pass for America/New_York and Australia/Lord_Howe using their own transition dates.

**REM-003** · M1 · both — A run exists for every enabled, non-deleted timed reminder of an open item whose step 0 lies within the next 14 days, and for no other timed reminder. Creating runs is idempotent: the pair (`reminder_runs.reminder_id`, `reminder_runs.occurrence_key`) is unique, and the key of a timed run is its scheduled local date-time `YYYY-MM-DDTHH:MM`. A recurring task has a run only for its current occurrence. A reminder whose step 0 is already in the past when it is created or enabled gets no run.
- Accept: calling the materialise function twice in a row creates no second run; a reminder 15 days ahead has no run until the next daily materialisation brings it inside 14 days; adding "1 day before" to a task due in two hours creates no run.

**REM-004** · M1 · both — When a task is saved with a due time and the `auto_reminder_timed` setting is `true`, a `relative` reminder with offset 0 is created unless the task already has a reminder. All-day tasks and notes get no automatic reminder.
- Accept: quick-adding "call Sam tomorrow 15:00" yields one reminder with `reminders.offset_min` = 0; quick-adding "call Sam tomorrow" yields none.

**REM-005** · M1 · differs — A scheduler pass is the only way alarms change. In a pass, Dart drains the action inbox (REM-011), closes ended runs (NAG-013), materialises runs (REM-003), computes the plan of every live run from its chain start (`reminder_runs.chain_start_at`, or `reminder_runs.scheduled_at` when that is empty), and hands the complete set of live runs to native code with `syncRuns()`. Native code then makes the native store match that set: it inserts new rows, deletes and cancels rows no longer in the set, replaces the plan of rows whose plan changed, and keeps `run_state.next_step` and the snooze fields of rows whose plan is unchanged. It replaces the title, the detail and the future-self text of every row it is handed, whether or not the plan changed (from M3 the detail carries the linked note, ADP-040). A row whose `run_state.decided` is set is left unarmed. Finally it arms one exact alarm per row, for that row's next fire, using `AlarmManager.setAlarmClock`, limited to the 40 nearest fires within the next 48 hours. A pass is safe to repeat.
- Accept: with 100 live runs spread over a week, `adb shell dumpsys alarm` shows at most 40 alarms for the package, all within 48 hours; running the pass twice leaves the same alarms and the same `run_state` rows.
- iPhone: mechanism: every remaining fire of a run is scheduled ahead as a local notification, because the app cannot re-arm itself while closed. Limit: 64 pending notifications per app. Fallback: the budget rule in NAG-017. [Verified: https://developer.apple.com/forums/thread/714337 for delivery without the app; 64-limit per exploration report §4.3]

**REM-006** · M1 · differs — If exact alarms are not permitted (`canScheduleExactAlarms()` is false), native code arms inexact alarms with a 10-minute window, sets `run_state.exact` to 0, and the app shows the fix-it banner of REM-016. When the permission is granted, native code re-arms every row exactly.
- Accept: after `adb shell appops set app.nagdone SCHEDULE_EXACT_ALARM deny`, a reminder still fires within 10 minutes and the banner is visible; after granting it again, `readRunStates()` reports every row as exact.
- iPhone: not applicable; scheduled local notifications need only the notification permission. Fallback when that is denied: the same fix-it banner. [Verified: exploration report §4.3]

**REM-007** · M1 · differs — Triggers. Dart runs a pass on every app start and resume, after every write that changes a reminder, a due date, an item status, an item title or the `hide_lock_titles` setting, from M3 also a link between a task and a note (ADP-040), after every inbox drain, and after a restore. Native code, with no Dart running, re-arms every `run_state` row from the native store on device boot (`BOOT_COMPLETED`), app update (`MY_PACKAGE_REPLACED`), clock change (`TIME_SET`), zone change (`TIMEZONE_CHANGED`) and exact-alarm permission grant (`ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED`); on a zone change it first moves the fires of rows with `run_state.floating` = 1 so that they keep their wall-clock time in the new zone, applying the gap and overlap rule of REM-002. After any of these it inserts a `pass_needed` action and starts the headless Dart job (REM-011) so that Dart recomputes exactly.
- Accept: a script reboots the emulator with five pending reminders and none is missed, with no Flutter engine started before the first fire; changing the phone's zone moves a floating 09:00 reminder to 09:00 in the new zone within 5 seconds and leaves a reminder with a fixed zone at its instant.
- iPhone: mechanism: the pass runs on app launch, on each notification action (the app is launched in the background for it), and on background refresh when the system grants it. Limit: no boot or zone-change wake. Fallback: pending notifications use calendar-based triggers, so floating times follow the zone without the app running. [Verified: background launch on action, https://developer.apple.com/documentation/usernotifications/declaring-your-actionable-notification-types.md, fetched 2026-11-29. Unverified: calendar-trigger zone behaviour, from recall; Phase 2 spike LTR-003]

**REM-008** · M1 · differs — When an alarm fires, a native receiver posts the notification for that step from the text stored in `run_state`, inserts a `deliveries` row with planned time, actual time and lateness, advances `run_state.next_step`, and arms the next step of the plan if there is one. If no step remains it clears `run_state.next_fire_at` and inserts a `chain_ended` action. None of this starts the Flutter engine.
- Accept: with the app swiped away from recents, a nudge-level run produces three notifications at the planned times and three `deliveries` rows, and the process shows no Flutter engine start (checked with a log line emitted at engine creation).
- iPhone: mechanism: fires are pre-scheduled, so no code runs at fire time and no `deliveries` row is written then. Limit: lateness cannot be measured per fire. Fallback: delivered notifications are read on next launch and logged with lateness 0. [Unverified: reading delivered notifications not researched; Phase 2 spike LTR-003]

**REM-009** · M1 · both — A reminder notification shows: the item title as title; as text, the due time, the project name and, from M3, the linked-note line of ADP-040 (`run_state.detail`) and, from step 2 onward, the future-self message when one exists. It carries three buttons: **Done**, **Snooze 10 min** (from M2 replaced by **Decide** under NAG-009) and **More**. Tapping the body opens the item; **More** opens the item with the snooze sheet; **Decide** opens the decision sheet. For a note the buttons are **Open** and **Snooze 10 min**. Button labels follow the app language (`native_meta` key `language`). The notification is ongoing for `alarm` level only; other levels can be swiped away.
- Accept: screenshots of step 0 and step 2 notifications for a task with a future-self message match the layout above in English and French.

**REM-010** · M1 · differs — **Done** and **Snooze 10 min** are handled natively, without the Flutter engine. Done: cancel the run's alarm, remove the notification, clear `run_state.next_fire_at`, set `run_state.decided` to `done`, insert a `done` action. Snooze: cancel the run's alarm, remove the notification, increment `run_state.snooze_count`, set `run_state.snoozed_until` to now + 10 minutes, replace `run_state.plan_json` with the output of the native `planChain` starting at that time with the quiet hours from `native_meta`, arm its step 0, insert a `snooze` action. Each of these is one transaction in the native store. Both then request a drain (REM-011). The widget row of the task, if any, is marked done in the same transaction.
- Accept: with the app swiped away from recents, tapping Done removes the notification within 1 second and no further step fires; tapping Snooze produces a new step 0 ten minutes later; killing the process immediately after either tap loses nothing.
- iPhone: mechanism: the action launches the app in the background, where Swift code performs the same store update and removes or re-schedules that run's pending notifications. Limit: background time is short and not documented. Fallback: if the handler does not finish, the next launch completes it from the stored action. [Verified: background launch, URL in REM-007. Unverified: scheduling from the handler; Phase 2 spike LTR-003]

**REM-011** · M1 · differs — Draining. Dart reads pending actions with `readInbox()`, oldest first. Each action is applied in one transaction on the app database that also inserts the action's id into `applied_actions`; an action whose id is already there is skipped. After the transaction commits, Dart confirms with `ackInbox()`. A crash at any point therefore applies each action exactly once. Effects: `done` (from a notification, the widget or the timer notification) completes the task at the `completed_at` instant in its payload, as in TSK-002, and does nothing if the task is no longer open; `snooze` increments `reminder_runs.snooze_count`, sets `reminder_runs.chain_start_at` to `until` and records a `snoozed` event (from M2 with the choice taken, ADP-010); `stop_timer` closes the running time entry at `at`; `moment_fired` (from M4) runs MOM-004; `chain_ended` and `pass_needed` have no effect of their own and exist to cause the pass that follows every drain. A drain runs on app start, on app resume, when native code calls `onInboxChanged()` on a live engine, and otherwise in a headless job: an expedited background worker, written in Kotlin, that starts a Flutter engine on the Dart entry point `headlessMain`, which drains, runs a pass and reports back with `headlessDone()`.
- Accept: a test feeds ten mixed actions, kills the Dart isolate after the fifth commit and before its acknowledgement, restarts the drain, and the final database state equals that of an uninterrupted drain; a `done` for a task already done changes nothing.
- iPhone: mechanism: the same Dart drain, run in the background launch that the notification action causes, or on next launch. Limit: no guaranteed headless start. Fallback: effects on items wait until the app is next opened, while the run itself was already stopped or snoozed natively. [Unverified: Phase 2 spike LTR-003]

**REM-012** · M2 · differs — For a recurring task in `fixed` mode, Dart includes in the run handed to `syncRuns()` the instant of step 0 of the following occurrence, stored as `run_state.safety_fire_at`. If Done was handled natively and no pass has replaced the row by that instant, native code posts a plain step 0 notification for the item at that instant and requests a drain. In `after_completion` mode the following occurrence depends on the completion time, which only the drain applies; there is no safety fire.
- Accept: with the headless job disabled by a test flag, a daily task marked Done from the notification still notifies the next day at its time.
- iPhone: mechanism: the next occurrence's step 0 is pre-scheduled as an ordinary pending notification whenever a run is planned. Limit: counts against the 64 budget. Fallback: none needed. [Inferred: follows from pre-scheduling]

**REM-013** · M1 · differs — Concurrency. All access to the app database goes through one drift isolate per engine; the UI engine and a headless engine may both be alive, and both use the same bundled SQLite build in WAL mode with a 5,000 ms busy timeout. All access to the native store goes through one Kotlin object holding one connection, serialised on one thread. After a drain or a pass run by the UI engine, and on every resume, the UI marks all tables as changed so that visible lists refresh, because another engine may have written.
- Accept: a stress test performs 200 notification-button actions while the UI performs 200 item updates and a headless drain runs; no write fails with "database is locked", `PRAGMA integrity_check` returns `ok` on both files, and the open Today screen shows the final state without manual refresh.
- iPhone: the native store is shared by the app and its widget extension through a file coordinator or a single-writer rule decided in the spike. [Unverified: Phase 2 spike LTR-002]

**REM-014** · M1 · both — Lateness of a fire is actual post time minus planned time. A fire is on time when lateness is at most 5,000 ms. `deliveries` rows are kept for 90 days. Dart reads them with `readDeliveries()`.
- Accept: the delivery log screen lists each fire with its lateness and marks those above 5,000 ms; rows older than 90 days are absent after the daily maintenance job.

**REM-015** · M1 · differs — The reliability self-test schedules a test alarm 2 minutes ahead through the same path as real reminders, asks the user to lock the phone, and on fire shows the measured lateness and records it (`deliveries.self_test` = 1, settings `last_self_test_at` and `last_self_test_late_ms`). It passes at 5,000 ms or less. It is offered in onboarding and in Settings.
- Accept: on the reference phone the self-test passes; with exact alarms denied it fails and links to the fix-it steps.
- iPhone: mechanism: a pending notification 2 minutes ahead; the pass criterion is that it was delivered, read on return to the app. Limit: no lateness figure. [Unverified: Phase 2 spike LTR-003]

**REM-016** · M1 · differs — A fix-it banner is shown at the top of Today whenever one of these is true, with one button that opens the exact system screen: notifications are off for the app; a reminder channel is blocked; exact alarms are not permitted; the app is in the Restricted standby bucket; the last self-test failed; the last self-test is older than the phone's last OS update.
- Accept: each condition, forced with `adb`, shows its own banner text and the button lands on the matching settings screen.
- iPhone: conditions: notifications off, time-sensitive notifications off. Button opens the app's page in Settings. [Unverified: which conditions the app can detect; Phase 2 spike LTR-003]

**REM-017** · M2 · android — For phones from manufacturers known to stop background apps (Xiaomi, Huawei, OnePlus, Samsung, Oppo, Vivo), onboarding and Settings show a step-by-step guide for that manufacturer with a button to the relevant settings screen, and re-run the self-test afterwards.
- Accept: on a device whose `Build.MANUFACTURER` is in the list the guide is shown; on others it is absent.
- iPhone: not applicable; the system does not let users or manufacturers restrict scheduled notifications per app in this way. [Inferred: no equivalent in the research]

**REM-018** · M1 · both — Catch-up. Whenever native code arms a row and finds fires of its plan that are in the past and were never posted (the phone was off, the process was killed by the system, the store was rebuilt), it posts one notification for the run immediately, using the channel of the latest missed step and the text "missed at HH:MM" with the time of the earliest missed step, logs it in `deliveries` with `deliveries.catch_up` = 1, and continues the chain from the first step still in the future. A step 0 less than 60 seconds late is posted as a normal step 0.
- Accept: powering the emulator off across a reminder time and booting it shows exactly one catch-up notification per affected run and a `deliveries` row whose lateness equals the downtime.

**REM-019** · M1 · both — Swiping a notification away is not a decision. The chain continues.
- Accept: dismissing step 0 of a nudge-level run is followed by step 1 at the planned time.

**REM-020** · M1 · both — Completing, dropping or deleting an item, deleting or disabling a reminder, or changing its time ends that reminder's live run in the same transaction, with the outcome given by NAG-013; the pass that follows the write removes its `run_state` row, cancels its alarm and removes its notification.
- Accept: completing a task in the app while its step 1 is pending results in no further fire and no remaining notification within 1 second.

## 3.3 The nag engine

**NAG-001** · M2 · both — There are four levels. `whisper`: one silent notification, no escalation, makes no promise. `nudge` (default): three fires. `nag`: seven fires over four hours. `alarm`: seven fires over thirty minutes, ignores quiet hours, and may take the whole screen. Until milestone M2 ships, every level behaves as a single fire.
- Accept: the level picker shows the four levels with these one-line descriptions; a run at each level produces the number of fires given in NAG-003.

**NAG-002** · M2 · both — A run's level is the reminder's own `reminders.nag_level` when set. Otherwise: for a timed reminder on a task, the item's `items.nag_level`; for a Moment reminder on a task, `nudge`, so that a car journey is not filled with alerts unless the user asks for more; for any reminder on a note, `whisper`. New tasks take the `default_nag_level` setting.
- Accept: a task at `nag` with a timed reminder, a second timed reminder overridden to `whisper` and a Moment reminder produces runs of seven fires, one fire and three fires.

**NAG-003** · M2 · both — The plan of a run is produced by the pure function `planChain(level, t0, quietStart, quietEnd)`. Minutes after step 0 at which each step fires, when quiet hours do not intervene: `whisper` 0; `nudge` 0, 10, 30; `nag` 0, 5, 15, 30, 60, 120, 240; `alarm` 0, 2, 5, 10, 15, 20, 30. The reference implementation is `tools/nag_plan.py` and the test vectors are `corpus/nag-plan.tsv`.
- Accept: the Dart and the Kotlin implementations each pass all rows of `corpus/nag-plan.tsv` in their unit tests.

**NAG-004** · M2 · both — Quiet hours run from the `quiet_start` setting to the `quiet_end` setting in local time; equal values disable them. Step 0 always fires at its time: the user either chose that time or, for a Moment, is performing the cue at that instant. Each later step is one gap after the previous actual fire; a step that would land inside quiet hours is held until quiet hours end, and the chain continues from there with its normal gaps.
- Accept: vectors NP05, NP06, NP08, NP09, NP11 and NP12 pass.

**NAG-005** · M2 · both — The `alarm` level ignores quiet hours.
- Accept: vector NP07 passes.

**NAG-006** · M2 · differs — Consecutive fires of a chain change sound and vibration so the alert does not become background noise. Each fire uses the channel named in its plan: `quiet`, `gentle`, `firm`, `insistent`, `urgent` or `alarm`. The channels and their fixed sounds are defined in AND-006. When several runs fire in the same minute, one of them alerts and the others update silently.
- Accept: a recording of a nag-level chain contains four distinct sounds in the order gentle, firm, insistent, urgent; ten runs firing in the same minute produce one sound.
- iPhone: mechanism: each pending notification names its own bundled sound file. Limit: sound length capped by the system. Fallback: default sound. [Unverified: per-notification sound from recall, not on the pages fetched 2026-11-29; Phase 2 spike LTR-003]

**NAG-007** · M2 · both — A chain is stopped only by a decision: Done, Snooze, Not today, Move, Drop, from M6 At a Moment (ADP-012), or the item being edited so the reminder no longer applies (REM-020). After the last fire a run stays live, silent, until it is decided or closed by NAG-013.
- Accept: a nag-level run left untouched fires seven times and then no more; its outcome is still `live` one minute after the last fire.

**NAG-008** · M2 · both — Snooze offers: 10 minutes, 1 hour, this evening (the `daypart_evening` setting; hidden once that time has passed), and tomorrow morning (the `daypart_morning` setting). A snooze that ends before the next start of a logical day keeps the run live, increments `reminder_runs.snooze_count`, sets `reminder_runs.chain_start_at` to the snooze time, records a `snoozed` event, and restarts the chain at step 0 at that time. A snooze that ends on a later logical day is a Move (NAG-010). From M6 the order of the first three choices follows ADP-011, and the sheet also offers "At a Moment…" (ADP-012).
- Accept: snoozing a 21:00 nag-level run by 1 hour restarts the chain at 22:00 with step 0 firing at 22:00 and step 1 held to the end of quiet hours; choosing "tomorrow morning" ends the run as `moved` and creates a new run at tomorrow's morning time.

**NAG-009** · M2 · both — After two snoozes of the same run, snooze is no longer offered. The notification's second button becomes **Decide**, and the in-app snooze control opens the decision sheet. The sheet offers exactly three choices: **Make it smaller**, **Move it**, **Drop it**.
- Accept: on a run with `reminder_runs.snooze_count` = 2, the notification shows Done, Decide and More, and no control anywhere in the app snoozes that run.

**NAG-010** · M2 · both — Decisions have these effects. *Move it*: the user picks a new date or time; the task's due changes, a `rescheduled` event is recorded, the run ends as `moved`, and a new run is created for the new time. *Drop it*: the task's status becomes `dropped`, a `dropped` event is recorded, the run ends as `released`. *Make it smaller*: the user types the first concrete step. It becomes a new task carrying the original due and copies of the original reminders; the original task's reminders are disabled and its run ends as `moved`. The new task is a sub-task of the original when the original has no parent, and a sibling placed just before it when the original is itself a sub-task (DAT-010 allows one level only).
- Accept: each choice produces exactly the rows described, verified by a domain test per choice.

**NAG-011** · M2 · both — A task may carry a future-self message of at most 280 characters, written by the user when creating or editing it. It is shown in the notification text from step 2 onward, at the top of the decision sheet, and in the confirmation shown before Drop and Not today, introduced by "You wrote:".
- Accept: a task with the message "You promised Sam" shows it in the step 2 notification and on the decision sheet, and not in step 0 or step 1.

**NAG-012** · M2 · both — **Not today**, reached from More, asks one question, "What got in the way?", with four one-tap answers: no time, blocked by something, don't want to, forgot. It then moves the task's due to the same time on the next day, records the answer in `reminder_runs.slip_reason`, and ends the run as `moved`. From M6, when the answer is "blocked by something", the confirmation that follows offers the blocker follow-up of ADP-031; it adds no step to this sheet.
- Accept: choosing "blocked by something" on a task due today 15:00 results in a due of tomorrow 15:00 and a run with outcome `moved` and reason `blocked`.

**NAG-013** · M1 · both — Every run ends with exactly one outcome, recorded from M1 even though the ledger that shows it ships in M5. The rules are tested in this order and the first that matches applies; a decision that a later milestone adds joins its rule when it ships.
  1. `kept`: the task was completed no later than 60 minutes after `reminder_runs.scheduled_at`. This includes completing it before step 0 fired.
  2. `late`: the task was completed later than that, while the run was live.
  3. `cancelled`: step 0 had not fired yet and the run stopped applying for any reason other than completion: the due or the reminder was changed, disabled or deleted, or the item was dropped or deleted.
  4. `released`: the user dropped the task after step 0 fired.
  5. `moved`: after step 0 fired, the user rescheduled (Move it, Make it smaller, Not today, a snooze to a later logical day, from M6 At a Moment (ADP-012), Skip this one, or an edit of the due or reminder), or deleted the item or reminder.
  6. `broken`: the run was closed with no decision. A run is closed at the later of two instants: the first start of a logical day after `reminder_runs.scheduled_at`, and 60 minutes after the last planned fire of its current chain.
  - "Step 0 fired" means `reminder_runs.scheduled_at` is in the past. Closing is evaluated by Dart in every pass and before any ledger query; no alarm is used for it. Runs with `reminder_runs.in_ledger` = 0 get outcomes too but are excluded from every score.
- Accept: a table-driven test covers each of the six outcomes, the two closing instants, completion one minute before step 0 (kept), dropping one minute before step 0 (cancelled) and, from M4, a Moment run, which is measured from the instant the Moment fired.

**NAG-014** · M2 · both — A `broken` run whose `reminder_runs.decided_at` is empty appears on the Decide card at the top of Today from the next logical day, with three buttons: **Did it**, **Move it**, **Drop it**. *Did it* completes the task and changes the outcome to `late`. The other two act as in NAG-010 without changing the outcome. Any of the three sets `decided_at`. The card cannot be dismissed without a choice per run.
- Accept: a broken run shows on the card the next morning; after "Did it" the task is done, the run reads `late`, and the card no longer lists it.

**NAG-015** · M2 · differs — When the `fullscreen_alarm` setting is `true` and the system permission is granted, an `alarm`-level fire takes the whole screen, including over the lock screen, with large Done, Snooze and Decide controls. Without the permission the fire is a heads-up notification on the `alarm` channel.
- Accept: with the permission granted and the phone locked, an alarm-level fire shows the full-screen view; with it revoked, a heads-up notification appears and the setting shows a "permission needed" row.
- iPhone: mechanism: AlarmKit alarm with a stop button and a secondary button bound to an app action, overriding Focus and silent mode. Limit: iOS 26 or later; one-time authorisation. Fallback below iOS 26: a time-sensitive notification. [Verified: https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit.md, fetched 2026-11-29]

**NAG-016** · M2 · both — A live run survives the app being updated, the phone restarting and the clock changing: alarms are rebuilt from `run_state`, which records how far each chain has got, and a chain is never restarted from step 0 except by a snooze.
- Accept: rebooting between step 2 and step 3 of a nag-level run results in step 3 firing at its planned time, not step 0.

**NAG-017** · P2 · differs — Where the platform caps pending notifications, the scheduler fills the budget in this order: (1) step 0 of every run due in the next 24 hours, soonest first; (2) the remaining steps of those runs, in time order; (3) step 0 of later runs, soonest first; and it reserves the final slot for a "open Nagdone to refresh reminders" notification placed just after the last scheduled fire whenever something did not fit.
- Accept: a unit test with 30 nag-level runs and a budget of 64 yields 30 step 0 fires first, 33 further steps in time order, and one refresh notice.
- iPhone: this requirement exists for iPhone. Limit: 64 pending notifications per app. Fallback: the refresh notice. Android has no such cap and does not use this rule. [Verified: 64-limit per exploration report §4.3]
