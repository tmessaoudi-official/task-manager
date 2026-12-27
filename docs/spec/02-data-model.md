# 2. Data model

The executable definitions are [`schema.sql`](schema.sql) for the app database and [`schema-native.sql`](schema-native.sql) for the native store. This chapter explains them and states the rules SQL cannot express. Where a chapter and a schema file disagree, the schema file wins and the chapter has a defect.

## 2.1 Engine and rules

**DAT-001** · M1 · both — The app stores all user data in one SQLite database file named `nagdone.db` in the app's private storage, accessed from Dart through drift, on one background isolate. It is opened in WAL mode with `foreign_keys = ON` and a busy timeout of 5,000 ms. Phase 1 does not use the sync engine's client library.
- Accept: on a fresh install the file exists after first launch, `PRAGMA journal_mode` returns `wal`, `PRAGMA foreign_keys` returns `1`, and `PRAGMA user_version` returns `1`.
- Why not the sync engine's local-only mode: switching a local-only table to a synced one deletes its data. [Verified: https://docs.powersync.com/client-sdks/advanced/local-only-usage.md, fetched 2026-11-29]

**DAT-002** · M1 · both — Every table is shaped so it can later be registered as a raw synced table without a rewrite: a single `TEXT` primary key named `id`; no composite keys (join tables carry their own `id`); every foreign key declared `DEFERRABLE INITIALLY DEFERRED`; deletions recorded in `deleted_at`, never by removing the row, for every table that has that column, except for the purge (DAT-005) and an Undo (UIX-010).
- Accept: `python3 tools/check-spec.py` passes its schema checks; a drift migration test asserts the same three properties against the generated schema.
- Basis: raw tables accept foreign keys only when deferrable, and their examples use a single `TEXT` id. [Verified: https://docs.powersync.com/client-sdks/advanced/raw-tables.md, fetched 2026-11-29] Rows written before sync is switched on are not uploaded by themselves; LTR-007 has the one-time step. [Verified: [SPK-006](../spikes/SPK-006.md)]

**DAT-003** · M1 · both — Identifiers are UUID version 7, generated on the device, stored as 36-character lower-case text. Exceptions: `settings.id` and `native_meta.id` are setting keys; `applied_actions.id`, `run_state.id`, `widget_rows.id` and `moment_index.id` repeat the id of the row they stand for.
- Accept: 10,000 ids generated in a loop are unique, match `^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$`, and sort in creation order.

**DAT-004** · M1 · both — Time is stored in three forms and never mixed. An instant is an `INTEGER` of milliseconds since the Unix epoch in UTC (columns ending in `_at`). A calendar date is `TEXT` `YYYY-MM-DD`. A wall-clock time is `TEXT` `HH:MM` in 24-hour form. A time zone is an IANA name, and `NULL` means floating: the same wall-clock time wherever the phone is. A user's intended time ("09:00") is always stored as date + time + zone, never as an instant.
- Accept: a task due `2027-03-28` `09:00` floating, created in Europe/Paris, is still shown and fired at 09:00 after the phone's zone is changed to America/New_York.

**DAT-005** · M1 · both — Deleting a project, tag, item, reminder, Moment or time entry sets `deleted_at`. Deleted rows are hidden everywhere except Trash, where items stay restorable for 30 days, counted as 30 times 24 hours from that instant, for the days left on the screen as for the purge. Deleting an item leaves its reminders, tags and links as they are: they are hidden through the item and come back with it. A daily purge removes items deleted more than 30 days ago, each with everything that hangs on it: its rows in `item_tags`, `item_links` (both directions), `item_events`, `time_entries`, `reminders`, `reminder_runs`, `note_suggestions` (as the note or as the task) and `suggestions`; it empties `items.parent_id` of a surviving sub-task and `reviews.first_step_item_id` where they name it. "Delete forever" does the same at once. What is removed is overwritten in the file: the connection sets `secure_delete`, the full-text index its own `secure-delete`, and after a removal `VACUUM` writes the file anew, the index is rebuilt and the write-ahead log is emptied. Without the second, the index keeps the words readable; without `VACUUM`, a piece of them can stay between the rows. When there is no space for that, the removal stands and the next opening does the rest. The history that the scores read outlives the item: while an ended run of it with `reminder_runs.in_ledger` = 1 and an outcome other than `cancelled` was scheduled within the last 90 logical days, as far back as the scores of chapter 7 look, the item's row, these runs and their reminders stay and everything else goes. That row then has "-" as its title, an empty body and no project, parent, future-self message or first step, and its `items.deleted_at` is 0. Trash lists and restores only what still has a day left, so it shows this row no more, and the daily purge leaves the row alone for as long as such a run is there. A repeating task keeps no rule either. The ledger shows such a run as "Deleted task". A later purge removes the row with the last of these runs. Any other row deleted more than 30 days ago (a project, a tag, a reminder, a Moment, a link, a time entry) is removed only when no remaining row refers to it, so a reminder stays, hidden, as long as a run of a living task belongs to it.
- Accept: a deleted task appears in Trash, can be restored with its tags and reminders, and is physically absent 31 days later when none of its reminders counts in the scores; a task with a run that ended as `broken` 5 days ago, then deleted forever, leaves one row without its text, that run and its reminder, a search for its title finds nothing and no file of the database holds a word of it, the rate stays what it was, and 91 days after the reminder nothing of it is left; a task with a removed reminder that once fired keeps its run and its history; `PRAGMA foreign_key_check` returns no row after the purge.

**DAT-006** · M1 · differs — One owner per database file. `nagdone.db` is opened by Dart only. A second file, `native.db`, the native store, is opened by native code only (Kotlin on Android), with the platform's own SQLite. Neither side ever opens the other's file, not even to read. They exchange data only through the generated channel API of AND-005. The native store holds scheduler state, the delivery log, the action inbox and three small snapshots (section 2.4); it is never exported and never synced.
- Accept: a static check in CI fails when Kotlin source contains the string `nagdone.db` or when Dart source contains `native.db`; the stress test of REM-013 completes with `PRAGMA integrity_check` returning `ok` on both files.
- iPhone: same rule. The native store lives in the App Group container so that the app and its widget extension, both Swift, share it; Dart still reaches it only through the channel. [Unverified: App Group container sharing not researched; Phase 2 spike LTR-002]
- Why: Dart uses the SQLite build bundled by the `sqlite3` package, while Kotlin uses the system's SQLite. [Verified: "a recent version of SQLite is automatically bundled with your Flutter app", https://drift.simonbinder.eu/platforms/, fetched 2026-11-29] Two copies of SQLite in one process opening the same file can corrupt it: "A close() operation on one connection might unknowingly clear the locks on a different database connection, leading to database corruption." [Verified: https://www.sqlite.org/howtocorrupt.html section 2.3, fetched 2026-11-29] Notification receivers and the Flutter engine share one process, so the shared-file design is ruled out. A second benefit: when sync arrives, the app database can be handed to the sync engine whole, with no native writer to account for.

**DAT-007** · M1 · both — Schema changes are numbered migrations. `PRAGMA user_version` holds the current number. Each migration has a test that opens a database at the previous version containing sample rows and verifies the data after migrating. The SQL that creates each released version is kept in the repository, for these tests and for SAF-005. Before migrating, the app writes a copy of the database into its private storage with `VACUUM INTO` and keeps the newest one. A migration that rebuilds `items`, like any `VACUUM` of the live file, can change its row numbers, on which the search index depends; it ends with the index's `rebuild` command. [Verified: rebuilding `items` on `schema.sql` made a search return another task until `rebuild` ran] A database with a version higher than the app understands is opened read-only and the app shows an "update the app" screen.
- Accept: the migration test suite has one test per version step, which ends with a search and with the index's `integrity-check` at rank 1; a migration that fails half-way leaves the old file usable; opening a file with `user_version = 99` shows the update screen and writes nothing.

**DAT-008** · M1 · both — A logical day starts at the `day_start` setting. Its default is midnight; the app asks for it on the first start (UIX-013), because a person who is up after midnight means the evening before by "today". "Today", the shutdown review, the promise ledger and all per-day insight use logical days. A logical day runs from `day_start` on one date to `day_start` on the next, both turned into instants by REM-002; it therefore lasts 23 or 25 hours when the clocks change.
- Accept: with `day_start = 04:00`, a task completed at 01:30 on 3 December counts for 2 December; one completed at 04:00 counts for 3 December; in Europe/Paris, 31 October 2027 at 03:30 still counts for the 30th, and 28 March 2027 at 04:30 for the 28th.

**DAT-009** · M1 · both — Manual order is stored in `sort_key` as a fractional index: a base-62 string such that a key can always be generated strictly between two neighbours without changing them. A new row gets a key after the highest one of its whole table, not of the list on the screen, so that two rows of different lists do not start with the same key. When a row is moved between two rows whose keys are equal, which a restored or synced database can hold, the equal rows after it get new keys in the same transaction. Lists sort by `sort_key`, then by `id`.
- Accept: 1,000 successive insertions at the top of a list never rewrite another row and never produce a key longer than 64 characters; two rows with equal keys keep a stable order, and a third can be moved between them; the first task of one project and the first of another have different keys.

**DAT-010** · M1 · both — The domain layer enforces these invariants in the same transaction as the write that could break them:
  1. `items.parent_id` points to a task that itself has no parent (one level of sub-tasks), is not deleted, and is in the same project. The parent is open at the moment a sub-task is created under it or attached to it; it may be completed or dropped later while sub-tasks stay open (TSK-004).
  2. A note has no `relative` reminder; only `absolute` and `moment` reminders.
  3. A `relative` reminder belongs to a task whose `items.due_kind` is not `none`; removing the due date soft-deletes its relative reminders.
  4. An item that is deleted, or whose status is not `open`, has no run with `reminder_runs.outcome` = `live`.
  5. At most one time entry is running at any moment.
  6. `items.first_step_for` is set on at most one task per day.
  7. A `blocks` link joins two tasks, and no chain of `blocks` links leads from a task back to itself (used from M6, ADP-031).
- Accept: one unit test per invariant attempts the violating write through the domain API and receives a typed error, and the database is unchanged afterwards. Invariants 1 to 4 are tested in M1, 5 and 6 from M5 and 7 from M6, when the writes they guard first exist.

## 2.2 Tables

| Table | Holds | Exported | Written by |
|---|---|---|---|
| `projects` | Flat list of projects. An item with no project is in the Inbox. | yes | Dart |
| `tags` | Tag names, unique without regard to case, no spaces. | yes | Dart |
| `items` | Tasks and notes. | yes | Dart |
| `item_tags` | Which tags an item carries. | yes | Dart |
| `item_links` | Directed links between items: `made_from` (task created from a note line), `related`, and `blocks` (from a blocker to the task it blocks, ADP-031). | yes | Dart |
| `item_events` | Append-only history used by insight: created, completed, reopened, dropped, rescheduled, skipped, snoozed, converted, restored. | yes | Dart |
| `time_entries` | Start/stop time spent on a task. | yes | Dart |
| `moments` | Reusable cues: a Bluetooth device connecting or disconnecting. | yes | Dart |
| `reminders` | What should fire for an item: at an absolute time, relative to the due time, or at a Moment. | yes | Dart |
| `reminder_runs` | One row per reminder per occurrence: the nag chain instance and its promise-ledger outcome. | yes | Dart |
| `note_suggestions` | Which detected commitment lines were accepted or dismissed. | yes | Dart |
| `suggestions` | Proposals made by the adaptive rules of chapter 16 and what the user did with each (ADP-005). | yes | Dart |
| `reviews` | One row per completed or started shutdown review. | yes | Dart |
| `settings` | Key/value settings. Rows with scope `device` are not exported. | `user` scope only | Dart |
| `applied_actions` | Ids of native actions already applied, for exactly-once draining (REM-011). Rows older than 30 days are purged. | no | Dart |
| `backup_log` | Result of each export attempt. | no | Dart |

The full-text index `items_fts` is derived from `items` by triggers and is rebuilt after a restore. No statement uses `INSERT OR REPLACE` on `items`: it removes the old row without firing the delete trigger, and the index then reports itself as malformed. A write that may meet an existing row uses `ON CONFLICT (id) DO UPDATE`. [Verified: run against `schema.sql` with SQLite 3.55.0]

### Items

- `items.kind` is `task` or `note` and never changes. Turning a note into a task creates a new task and links it (NTE-006).
- `items.status`: a task is `open`, `done` or `dropped`; a note is `open` or `archived`.
- `items.priority`: 1 is highest, 4 means none.
- `items.due_kind`, `items.due_date`, `items.due_time`, `items.due_tz`: when the task should happen. `date` means all day. Notes have no due.
- `items.est_min`: the user's estimate in minutes.
- `items.rrule`, `items.rrule_mode`, `items.rrule_anchor`, `items.occurrence_key`: recurrence, defined in REC-001 to REC-009. A recurring task is one row whose due moves forward; history is in `item_events` and `reminder_runs`.
- `items.future_self_msg`: the message shown during a nag (NAG-011).
- `items.first_step_for`: the day this task is pinned as "first step" by the shutdown review (INS-016).
- `items.source`: how the item was captured, for insight.
- `items.deleted_at`: when the item went to Trash. 0 marks a row that was emptied and is kept only for its reminder history (DAT-005).
- `items.pinned`: pins a note to the top of the notes list.

### Reminders and runs

- A reminder says *when in principle*: `reminders.kind` with `reminders.at_date`/`reminders.at_time`/`reminders.at_tz` (absolute), `reminders.offset_min` (relative to the due time, zero or negative) or `reminders.moment_id`.
- `reminders.once` marks a Moment reminder added by the "At a Moment" snooze; it is soft-deleted when the task is completed, skipped or dropped (ADP-012).
- No fire instant is stored on a reminder. The instant is computed (REM-002) and stored on the run as `reminder_runs.scheduled_at`. This resolves the contradiction in the research report, which stored a UTC fire time next to a rule forbidding it.
- `reminder_runs.occurrence_key` identifies the occurrence: the scheduled local date-time for timed runs, `m:<epoch ms>` for Moment runs. The pair (reminder, occurrence) is unique, which makes run creation idempotent; a row that ended as `cancelled` goes live again when its occurrence is needed again (REM-003).
- `reminder_runs.outcome` is the ledger result (NAG-013). `reminder_runs.in_ledger` is 1 when the run makes a promise and 0 otherwise: for whisper-level runs, for runs on notes, and for reminders other than the one that stands for the due (NAG-018), from M4 also for a Moment run when a timed reminder stands for the due (MOM-007). `reminder_runs.hour_from_at` is where the hour of NAG-013 starts after a snooze pressed in the first one. `reminder_runs.slip_reason` is the answer to "What got in the way?", from Not today (NAG-012), after the Decide card (NAG-014) and, from M5, in the shutdown review (INS-016).
- The scheduler's working copy of a live run is its `run_state` row in the native store (section 2.4).
- A `rescheduled` event records the old due in `item_events.from_value` and the new one in `item_events.to_value`: `2026-12-28T15:00`, `2026-12-28` for an all-day one, empty for none, in the clock time of the task; ADP-012 writes `moment:` and a label instead of a new due. The other kinds leave both empty unless a rule says otherwise.
- A `snoozed` event records the choice taken in `item_events.to_value` and where it was taken in `item_events.from_value` (ADP-010).

## 2.3 Settings

Every setting is a row in `settings`; a missing row means the default. Values are text. *Since* is the milestone whose feature first uses the key; before that the key only has its default and no screen shows it.

| Key | Default | Scope | Since | Meaning |
|---|---|---|---|---|
| `language` | `system` | user | M1 | `system`, `en` or `fr`. |
| `week_start` | `MO` | user | M1 | First day of the week in date pickers and reviews. |
| `day_start` | `00:00` | user | M1 | Start of the logical day (DAT-008). Asked for on the first start. |
| `quiet_start` | `22:00` | user | M2 | Start of quiet hours (NAG-004). |
| `quiet_end` | `07:00` | user | M2 | End of quiet hours. Equal to `quiet_start` disables them. |
| `default_nag_level` | `nudge` | user | M1 | Level given to new tasks. |
| `auto_reminder_timed` | `true` | user | M1 | A task with a due time gets a reminder at that time (REM-004). |
| `all_day_reminder_time` | `09:00` | user | M1 | Fire time of a reminder on an all-day task. |
| `daypart_morning` | `09:00` | user | M1 | Meaning of "morning" in quick-add and snooze. |
| `daypart_afternoon` | `14:00` | user | M1 | Meaning of "afternoon". |
| `daypart_evening` | `18:00` | user | M1 | Meaning of "evening". |
| `daypart_night` | `20:00` | user | M1 | Meaning of "tonight". |
| `work_start` | `09:00` | user | M5 | Start of the working window for the capacity meter. |
| `work_end` | `18:00` | user | M5 | End of the working window. |
| `work_break_min` | `60` | user | M5 | Minutes removed from the window for breaks. |
| `work_days` | `MO,TU,WE,TH,FR` | user | M5 | Days that have a working window. |
| `default_est_min` | `30` | user | M5 | Estimate assumed for a task without one. |
| `shutdown_enabled` | `true` | user | M5 | Whether the shutdown review prompt fires. |
| `shutdown_time` | `18:30` | user | M5 | When it fires. |
| `detect_commitments` | `true` | user | M3 | Commitment detection in notes (NTE-007). |
| `adaptive_off` | empty | user | M3 | Keys of the adaptive rules that are switched off, separated by commas (ADP-006). |
| `calendar_busy` | `false` | device | M5 | Subtract the phone's calendar events from capacity (INS-009). |
| `fullscreen_alarm` | `false` | device | M2 | Full-screen tier for alarm-level tasks (NAG-015). |
| `hide_titles` | `false` | device | M1 | Show "Reminder" instead of the title in every notification (SAF-010). |
| `backup_enabled` | `false` | device | M4 | Automatic export (SAF-003). |
| `backup_folder` | empty | device | M4 | Persisted folder grant for exports. |
| `backup_keep` | `14` | device | M4 | Number of automatic export files kept. |
| `last_backup_ok_at` | empty | device | M4 | Instant of the last successful export. |
| `onboarding_done` | `false` | device | M1 | Whether onboarding finished. |
| `last_self_test_at` | empty | device | M1 | Instant of the last reliability self-test. |
| `last_self_test_late_ms` | empty | device | M1 | Its measured lateness; empty until it has fired (REM-015). |
| `last_self_test_build` | empty | device | M1 | Build fingerprint of the system it was run on (REM-016). |
| `theme` | `system` | device | M1 | `system`, `light` or `dark`. |

**DAT-011** · M1 · both — Settings are read through one typed accessor that returns the default from the table above when the row is missing and rejects a value that does not parse. Unknown keys found in the database are preserved, not deleted.
- Accept: reading every key on an empty database returns exactly the defaults above; writing `quiet_start = 25:00` returns a validation error.

## 2.4 The native store

File `native.db`, defined in [`schema-native.sql`](schema-native.sql), owned by native code (DAT-006). Every row is either a copy of something in the app database, pushed by Dart, or something that happened while Dart was not running, waiting to be collected.

| Table | Holds | Filled by | Read by Dart through |
|---|---|---|---|
| `run_state` | One row per live run: notification text, level, the plan, the next fire, snooze state. Enough to post, re-plan after a snooze and re-arm after a reboot with no Dart running. | `syncRuns()` from Dart; then updated natively as steps fire and buttons are pressed | `readRunStates()` |
| `deliveries` | One row per notification actually posted, with its lateness. Kept 90 days. | native | `readDeliveries()` |
| `action_inbox` | Done, snooze, widget ticks, Moment firings, ended chains and requests for a scheduler pass, waiting to be applied. Acknowledged rows are deleted after 7 days. | native | `readInbox()`, `ackInbox()` |
| `widget_rows` | The tasks the widget shows for the current and the next logical day. | `setWidgetRows()` from Dart; `done` flipped natively on a tick | not read back |
| `moment_index` | Device address and event kind of each enabled Moment. | `setMomentIndex()` from Dart | not read back |
| `diag_log` | Events of the diagnostic log, from both sides, the newest 2,000 (QLT-011). It lives here because a failing app database must still be able to record its own error. | native, and `appendDiagnostics()` from Dart | `readDiagnostics()` |
| `native_meta` | The six settings native code needs alone: `language`, `quiet_start`, `quiet_end`, `day_start`, `fullscreen_alarm`, `hide_titles`. | `setNativeMeta()` from Dart | not read back |

- `run_state.plan_json` is the output of `planChain` converted to instants. `run_state.next_step` and `run_state.next_fire_at` say what to arm next.
- `run_state.floating` and `run_state.planned_zone` let native code keep wall-clock times after a zone change without Dart (REM-007).
- `run_state.decided` is set to `done` when **Done** was handled natively. Such a row is not armed until a pass deletes or replaces it, except for its safety fire (REM-012, M2). A snooze needs no mark: its row carries the new plan and stays armed.
- A row whose action Dart had not acknowledged when a pass was opened is not touched by that pass (REM-005), so a pass that crosses a button press never undoes it.

**DAT-012** · M1 · differs — The native store is disposable. If it is missing, unreadable or at an unknown version at start-up, native code recreates it empty and Dart refills it: `setNativeMeta()` first, because the pass may post a missed reminder at once, then a full scheduler pass, from M3 `setWidgetRows()`, from M4 `setMomentIndex()`. `resetStore()` does the same on request (SAF-005). At most the actions not yet drained and the delivery log are lost.
- Accept: deleting `native.db` while the app is stopped and starting the app restores the alarms that REM-005 prescribes within 5 seconds, verified with `dumpsys alarm`.
- iPhone: same rule for the store in the App Group container. [Unverified: Phase 2 spike LTR-002]


**DAT-013** · M1 · both — A damaged app database is never written to and never silently replaced. The daily maintenance job runs `PRAGMA quick_check`. When it reports an error, or when the file cannot be opened, the app stops writing, keeps the file, and shows one screen that says what happened and offers three ways on: restore a backup (SAF-005), go back to the local copy with its date (the newest one of DAT-007), or save the damaged file elsewhere. While it is damaged, no automatic backup, which exists from M4 (SAF-004), is written or deleted. Reminders that are already armed still fire, because they live in the native store.
- Accept: with a page of `nagdone.db` overwritten while the app is stopped, the next start shows the screen and changes no byte of the file; each of the three ways works; the backup folder is unchanged.
