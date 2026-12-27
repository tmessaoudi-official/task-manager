# 8. Screens and interaction

This chapter fixes structure, content and behaviour of each screen. Visual styling follows Material 3 defaults with the nine project colours; pixel-level design is left to implementation.

## 8.1 Map

```
Bottom bar:  Today | Inbox | Browse | Mirror          (+) add button on every tab

Today   → Decide card, fix-it banner, adaptive card, capacity meter, first step, task groups, notes for today
Inbox   → unsorted tasks and notes
Browse  → Upcoming, Projects → Project, Notes, Tags → Tag, Search,
          Done, Dropped, Archived projects, Trash, Settings
Mirror  → kept rate, ledger, slip reasons, zombies, estimates, forgotten lists

Sheets  → Quick-add, Reschedule, Snooze, Decision, Not today, Level picker
Full    → Task, Note, Shutdown review, Onboarding, Alarm (full-screen)
```

**UIX-001** · M1 · both — The app has four tabs in a bottom bar: Today, Inbox, Browse, Mirror. The add button is present on all four. The app opens on Today. Until milestone M5 ships, the Mirror tab shows the delivery log and a short "more coming" text.
- Accept: a cold start lands on Today; each tab keeps its scroll position when the user switches away and back.

**UIX-002** · M1 · both — Cold start to an interactive Today takes at most 1,500 ms on the reference phone with 2,000 items; lists scroll without dropped frames at 60 Hz with 10,000 items.
- Accept: the benchmark run of QLT-009 on the reference phone reports the start-up and the scrolling within those limits.

## 8.2 Today

**UIX-003** · M1 · both — Today shows, top to bottom: the fix-it banner when a condition of REM-016 holds; the Decide card when NAG-014 applies (from M2); at most one adaptive card (ADP-007, from M6); the capacity meter (from M5); the first-step task (from M5); then the task groups of TSK-008; then the notes for today (ADP-041, from M3). When there is nothing to show, an empty state reads "Nothing due today" with the add button.
- Accept: golden screenshots exist for: empty, one group, every element shipped so far present, in light and dark themes and both languages.

**UIX-004** · M1 · both — A task row shows: a checkbox coloured by priority, the title (two lines at most), then one line of metadata with the priority (`P1` to `P3`, nothing for none), due time, project, a repeat mark, a bell when a reminder has fired and waits for an answer (TSK-008), a note mark when the body is not empty, and the nag level when it is not the default. Tapping the row opens the task; tapping the checkbox completes it, and on a completed task reopens it (TSK-002).
- Accept: a row for a priority 1 task with a live run that has fired shows a red checkbox, `P1` and the bell, and one whose reminder is still ahead shows no bell; from M2 a recurring task shows the repeat mark.

## 8.3 Task and note screens

**UIX-005** · M1 · both — The task screen shows, in order: title, due with repeat, reminders, nag level, project, tags, priority, estimate and time spent, future-self message, body, sub-tasks, and "Mentioned in". From M3 linked notes appear as chips under the title (ADP-040), and from M6 a blocked task shows what it waits on (ADP-031). Each field is edited in place or through a small sheet. Changes save immediately; there is no save button. The length limits of NTE-003 apply to the title and the body of a task too. The overflow menu offers Drop, Delete, Duplicate and, for recurring tasks, Skip this one and Complete and stop repeating. Duplicate makes an open task with the same fields and its own copies of the reminders and of the open sub-tasks, at the end of its list.
- Accept: every field of TSK-001 can be set and cleared from this screen; editing the title and leaving the screen without any other action persists the change.

**UIX-006** · M1 · both — The reminder editor lists a task's reminders and adds one of: at the due time, before the due time (5, 15, 30 minutes, 1 hour, 1 day, or custom), at a specific date and time, or at a Moment (from M4). Each reminder can override the nag level. A task with a due date and no reminder, all-day or timed, shows "No reminder: this task will stay silent"; one with no live run whose reminders all lie in the past, or are over for that time because the task was completed after they rang (REM-003, rule 2), shows "This time has passed: no reminder will come". A custom reminder can be at most 28 days before.
- Accept: adding "1 day before" to a task due 10 December 09:00 creates a reminder with `reminders.offset_min` = -1440 and a run scheduled 9 December 09:00.

**UIX-007** · M2 · both — The level picker presents the four nag levels as a vertical list, each with its name, a one-line description and a small timeline drawing of its fires. A "Preview sound" button plays the level's sounds in order.
- Accept: the timeline for `nag` shows seven marks at 0, 5, 15, 30, 60, 120 and 240 minutes.

**UIX-008** · M1 · both — The note screen shows the title, the project, the tags and the body, each edited in place; its top bar has Undo and Redo for the body (NTE-003), and its overflow menu offers Delete, on an archived note from M6 also Unarchive (NTE-004). In M1 the body is one plain-text field, with no toolbar and no read view. From M3 the screen opens in read view when the note has content and in edit view when it is empty, and a single button switches views. Commitment suggestions appear in read view as a small "Make it a task" button at the end of the line, with a dismiss control.
- Accept: a note captured as "// idea #garden" opens from the project screen; text typed in its body, `**bold**` included, is there unchanged after leaving and reopening it. From M3 an empty note opens with the keyboard up and an existing one opens rendered.

## 8.4 Sheets

**UIX-009** · M2 · both — The snooze sheet lists the choices of NAG-008 with the resulting clock time beside each ("1 hour · 16:20"). On a ring of a repeating task that has been open since an earlier day, the sheet ends with **Drop it**, which ends the series after the usual Undo (REC-010). From M6 the order of the snooze choices and the extra choice follow ADP-011 and ADP-012. The decision sheet of NAG-009 shows the future-self message at the top when there is one, then the three choices as large buttons with one line of explanation each, and no way to dismiss other than choosing or going back to the task.
- Accept: on a run with two snoozes, opening snooze shows the decision sheet instead; the back gesture returns to the task with the run still live.

**UIX-010** · M1 · both — Every destructive or bulk action shows an Undo for 5 seconds instead of asking for confirmation beforehand. While a screen reader or switch access is on, it stays until the user dismisses it or leaves the screen (WCAG 2.2, 2.2.1). Undo puts back everything the action wrote (items, events, runs, reminders, and the projects and tags a capture created) as if it had not happened. In the same transaction, every run of these items is put back too, because a pass, a snooze or a Done may have changed it since: a run that did not exist before and is live ends as `cancelled`; one that had ended before gets its old outcome back; one that was live before is live again and keeps the snooze it got since and the new hour that it gave (NAG-013), with the level and the `reminder_runs.in_ledger` it had. An item the user completed in between, from a notification, stays completed, and none of its runs is put back as live. Then a pass runs. Rows the action had created are removed together with the runs and events added for them since, not moved to Trash: with the purge of DAT-005 this is the only case in which a row is removed. Exceptions that confirm first: Delete forever, deleting a project or tag, restoring a backup, completing or dropping a parent with open sub-tasks (TSK-004), and Drop when the task has a future-self message (from M2).
- Accept: deleting a task shows no dialog and an Undo, which is gone after 6 seconds, and with accessible navigation on is still there; "Delete forever" shows a dialog; undoing a capture that created a project leaves neither the task nor the project, and nothing in Trash; moving a task whose reminder has fired to tomorrow and undoing it leaves one live run, that of today; moving a task whose due time had passed before it was captured, and undoing that, leaves none; moving the due time of a task with a reminder of its own that makes its promise, letting that reminder fire, and undoing the move leaves its run in the ledger; moving the due time of a task into the past while a reminder of its own waits for an answer, and undoing that, leaves that reminder waiting.

## 8.5 Browse, search and settings

**UIX-011** · M1 · both — Browse is a list of destinations: Upcoming, Projects, Notes, Tags, Search (from M3), Done, Dropped, Archived projects, Trash, Settings. Projects and Tags show the count of open tasks, sub-tasks included.
- Accept: each destination opens its screen; counts update after completing a task without leaving and re-entering.

**UIX-012** · M1 · both — Settings is grouped as: General (language, theme, week start, day start), Reminders (default level, automatic reminder, all-day time, quiet hours, day-parts, full-screen alarm), Reliability (self-test, delivery log, fix-it steps, manufacturer guide), Moments (from M4), Mirror (working hours, default estimate, shutdown review, calendar, commitment detection), Smart behaviour (from M3: one switch per adaptive rule, ADP-006), Data (export, restore, automatic backup), About (version, licence, source link shown as text). Each setting maps to one key of the settings table in chapter 2.
- Accept: every key of that table that a milestone already shipped has introduced, and whose scope is `user` or which is a `device` key the user can change, is reachable in Settings.

## 8.6 Onboarding

**UIX-013** · M1 · differs — Onboarding is at most five screens, each skippable: (1) what makes the app different, in three lines, and the question when the user's day begins, with midnight filled in and one line that says what follows from it (DAT-008); (2) notification permission with the reason; (3) exact-alarm permission with the reason; (4) the reliability self-test, which runs in the background while the user goes on, its result appearing as a line on Today (REM-015); (5) a first capture in quick-add with a suggested example. From M2 a manufacturer guide is inserted after (3) on affected phones; from M4 nothing about Moments is asked until the user creates one. A permission that is already granted is shown as granted. Skipped permissions, and a skipped self-test, surface later through the fix-it banner.
- Accept: a fresh install reaches a first saved task in under 90 seconds following the default path; skipping every screen still lands on a usable Today with a fix-it banner.
- iPhone: screens (2) and (4) apply; (3) is replaced by enabling time-sensitive notifications. From iOS 26 the alarm authorisation is asked when the user first picks the `alarm` level. [Verified: AlarmKit authorisation, URL in NAG-015]

## 8.7 Cross-cutting behaviour

**UIX-014** · M1 · both — The user never sees a task they just completed from a notification or the widget as still open. On start and on resume the app drains the action inbox before it draws any list; the widget marks its own row done at once (`widget_rows.done`) without waiting for Dart.
- Accept: with the headless job disabled by a test flag, completing a task from its notification and opening the app shows the task as done in the first frame that contains the list.

**UIX-015** · M1 · both — Accessibility: every control has a text label for screen readers; touch targets are at least 48 by 48 dp; text scales to 200% without clipping in lists and sheets; colour is never the only carrier of meaning (priority also has a label); contrast meets WCAG 2.2 level AA, 3:1 for controls and marks included; whatever can be dragged can also be moved with single taps.
- Accept: the automated accessibility scan in the widget tests reports no missing label, no small target and no contrast failure on every screen of this chapter; every screen and sheet is drawn at 360 dp with 200% text in both languages with nothing cut off; a test measures 3:1 for the project colours, the priority colours and the capacity bar in both themes.

**UIX-016** · M1 · both — Dates and times are shown in the app language and the phone's 12 or 24 hour preference; relative words are used for today, tomorrow and yesterday, counted from the logical day as in CAP-006; a time zone is shown only when an item has a fixed zone different from the phone's.
- Accept: a task due tomorrow 15:00 reads "Tomorrow, 15:00" or "Tomorrow, 3:00 PM" according to the phone setting, and "Demain, 15:00" in French.

**UIX-017** · M1 · both — Light and dark themes follow the system by default and can be forced in Settings.
- Accept: toggling the system theme while the app is open switches it without restart.

**UIX-018** · M1 · both — Every error the user can meet has a message that says what happened and what to do, in both languages. Unexpected errors show "Something went wrong" with a "Copy details" button that copies a text report to the clipboard; nothing is sent anywhere.
- Accept: forcing a database write failure in a test build shows the generic message and the copied report contains the error type and app version, and no item content.
