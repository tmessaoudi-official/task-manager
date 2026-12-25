# 6. Moments

A Moment is a cue from the real world that the phone can observe. Phase 1 has one family of cues: a Bluetooth device connecting or disconnecting. "When I get in the car" is the car's hands-free kit connecting; "when I leave my desk" is the headset disconnecting. A reminder tied to a Moment fires when the cue happens, not at a clock time.

Why this exists: a reminder tied to a concrete situation is acted on far more often than one tied to a time, which usually arrives when the user cannot act. [Verified: implementation-intention literature summarised in `docs/research/raw/innovation.md`, effect sizes d = .27 to .66 after verifier correction]

**MOM-001** · M4 · both — A Moment has a label (one word, unique, at most 30 characters), a kind (`bt_connect` or `bt_disconnect`), one Bluetooth device chosen from the phone's paired devices, a cooldown in minutes (default 10) and an on/off switch. One device can back several Moments (one per kind).
- Accept: creating "car" on connect and "car-out" on disconnect for the same device succeeds; a second Moment labelled "Car" is refused.

**MOM-002** · M4 · differs — Creating the first Moment asks for the nearby-devices permission (`BLUETOOTH_CONNECT`) with a one-screen explanation of what it is used for: seeing which paired device connects, nothing else. The app never scans, never reads device contents, and never turns Bluetooth on or off. If the permission is refused or later revoked, Moments are shown as paused with a button to grant it.
- Accept: revoking the permission in system settings shows every Moment as "Paused: permission needed" and no Moment fires.
- iPhone: mechanism: the app cannot observe ordinary Bluetooth connections itself. The user creates a personal automation in the Shortcuts app ("When my car's Bluetooth connects → run Nagdone: Moment happened"), which the system can run without asking. Limit: one manual setup per Moment, guided step by step with screenshots. Fallback: none; a Moment without its automation is shown as "Needs setup". [Verified: Bluetooth and CarPlay triggers run automatically, https://support.apple.com/guide/shortcuts/apdfbdbd7123/ios, fetched 2026-11-29. Unverified: an app-provided action running in the background from such an automation, and separate connect and disconnect triggers; Phase 2 spike LTR-005]

**MOM-003** · M4 · differs — A native receiver registered in the manifest listens for `ACTION_ACL_CONNECTED` and `ACTION_ACL_DISCONNECTED`. On each event it looks up `moment_index` in the native store for enabled Moments with that device address and kind. For each match it inserts an `action_inbox` row with action `moment_fired`, carrying the Moment id and the instant, and requests a drain. It writes nothing else; the cooldown is applied by Dart during the drain (MOM-005), so duplicate events are harmless.
- Accept: with the app not running, connecting the paired test device produces a `moment_fired` action within 2 seconds and the notifications of MOM-004 within 10 seconds.
- iPhone: mechanism: the app action invoked by the Shortcuts automation performs the same insert-and-drain in Dart. [Unverified: Phase 2 spike LTR-005]

**MOM-004** · M4 · both — When a `moment_fired` action is drained, Dart sets `moments.last_fired_at`, and for every enabled `moment` reminder of an open item tied to that Moment that may fire on that day (MOM-008) and has no live run (MOM-006 covers the other case) it creates a run whose `reminder_runs.occurrence_key` is `m:` followed by the firing instant in milliseconds and whose `reminder_runs.scheduled_at` is that instant, then plans and arms it like any other run. Step 0 fires immediately, also during quiet hours (NAG-004); later steps respect them.
- Accept: two tasks tied to "car" both notify on one connection; the second connection inside the cooldown notifies neither.

**MOM-005** · M4 · both — The cooldown suppresses repeat firing: a Moment that fired less than `moments.cooldown_min` minutes ago does not fire again. This absorbs Bluetooth links that drop and reconnect.
- Accept: three connect events within 5 minutes with the default cooldown produce one firing.

**MOM-006** · M4 · both — A task tied to a Moment keeps being offered at each firing until it is done or dropped. If the previous run for that reminder is still live when the Moment fires again, no second run is created: the live run's chain restarts at step 0 from the new firing (its `reminder_runs.chain_start_at` is set to that instant) and its snooze count is kept. The level of a Moment run is `nudge` unless the reminder sets its own (NAG-002).
- Accept: a nag-level task tied to "car" fires three times on one connection, not seven; with the default quiet hours, a task at its default level whose Moment fires at 22:30 and is not answered still has a live run at 07:45, so a connection then restarts the three fires and leaves one run; fired at 18:00 instead, its run was closed when the next logical day began (NAG-013), and the connection at 07:45 makes a new one.

**MOM-007** · M4 · both — Ledger rule for Moment runs: the promise is made when the Moment fires, not before. A Moment run is `kept` if the task is completed within 60 minutes of the firing, and otherwise follows NAG-013. A task that waits for a Moment that never happens makes no promise and is never `broken`.
- Accept: a task tied to "car" that waits two weeks without a connection has no run and does not appear in the ledger.

**MOM-008** · M4 · both — A task or note can combine a Moment reminder with a due date. The Moment reminder then fires only on firings that occur on or after the due date's logical day; before that day it stays silent. From M6, a Moment reminder added by the "At a Moment" snooze (ADP-012) follows the same rule and is removed when that occurrence of the task ends.
- Accept: "return parcel friday &car" does not notify on Thursday's drive and notifies on Friday's.

**MOM-009** · M4 · both — Settings → Moments lists each Moment with its device, kind, last firing time and the number of items waiting on it, and offers "Test now", which posts what a firing would post, each notification marked as a test. A test creates no run and leaves `moments.last_fired_at` alone, so it makes no promise and does not start the cooldown.
- Accept: "Test now" on "car" shows the same titles as a real connection, labelled as a test there and in the delivery log; the ledger is unchanged, and a real connection one minute later still fires.

**MOM-010** · M4 · android — If the SPK-003 spike shows that the manifest receiver is not delivered to a stopped app on the reference phone, Moments fall back to a companion-device association: the user links the device once through the system dialog, and the system wakes the app when it appears or disappears.
- Accept: the chosen path, with the spike's evidence, is recorded in [chapter 13](13-milestones.md) before M4 starts; MOM-003's acceptance test passes on that path.
- iPhone: not applicable; the Shortcuts path of MOM-002 is the only mechanism. [Verified: URL in MOM-002]

**MOM-011** · M4 · both — When a Moment is deleted, its reminders are soft-deleted and each affected item shows "Moment removed" once. When the backing device is unpaired from the phone, the Moment is shown as "Device not paired" and stays until the user fixes or deletes it.
- Accept: deleting "car" leaves its tasks open with no Moment reminder and a one-time notice on each.
