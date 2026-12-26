# Cold-read findings and how each was settled (step 17d, 2026-12-21)

This is the working table, kept as a record. The spec is what binds; row 1 was replaced by the rule now in REM-003, and row 15 by the author's ruling of 2026-12-22: `//` works from M1, with a plain-text note screen.

 95 findings confirmed by refuters, 0 refuted, ~25 missed ones added.
Class C consistency | P platform fact | D chooses behaviour (ASSUMED (review)). Where readers and refuters disagree, the choice and its reason are given.

## Contested, resolved
| # | Subject | Decision | Why | Class |
|---|---|---|---|---|
| 1 | same (reminder, occurrence) needed again after its run ended | Keep the full unique index. The WRITE that makes the reminder pending again (reopen, restore, enable, move back, Undo) sets the ended row live again when its step 0 is ahead. An ordinary pass never revives: it inserts only when no run of any outcome has the key. | Partial index (4 agents) gives two ledger rows for one promise after complete-early + reopen, counted twice; and a pass would re-create the run of a recurring task's absolute reminder after each completion (refuter w1). Reviving in the write avoids both, no schema change. | D |
| 2 | decided / snooze | `decided` holds 'done' only. syncRuns: row whose run has an unacknowledged action = untouched; else Dart's row replaces it and clears decided; absent row = deleted. Native arming skips decided rows on every path (boot included). Done disarms every row of the same item. | simplest reading that keeps snooze armed and covers ack-to-sync gap | C |
| 3 | arming window | 40 nearest next fires in run_state, no 48 h, re-selected natively after syncRuns, fire, button, re-arm. Acceptance counts only alarms aimed at the app's reminder receiver (WorkManager keeps its own). | all refuters agree | D |
| 4 | zone / all-day time / changed key | Key = wall-clock arithmetic on the reminder's or due's own date and time, no zone. Live, unposted (native next_step = 0), unsnoozed: same key -> recompute scheduled_at; other key and new step 0 ahead -> cancelled + new; other key and past -> keep. Posted or snoozed -> leave instants, natively too. | refuters e2, e11, e18, w4 | C |
| 5 | closing as broken | M1 = NAG-013 rules 1-5; rule 6 from M2 with the Decide card; 60 min from the later of last planned and last posted fire. Notification goes away on closing. | keeping it (my E9) leaves buttons with no row | D |
| 6 | two engines | `beginPass()` native in-process counter, taken after the drain commits and before reading; `syncRuns(passNo, runs)` refuses a lower number, refused pass restarts | no storage, both engines share one process | D |
| 7 | self-test | no run_state row: alarm carries a fresh UUID and planned time, same call, receiver, channel; deliveries.self_test = 1. Fails: > 5 s late, or no row 60 s after. Blocked notifications give no row, so it fails. | ids in run_state break DAT-003 | D |
| 8 | OS update | setting last_self_test_build, fingerprint from schedulerHealth(); condition = "no self-test run on this OS build", never tested included | makes UIX-013 true on API 31 too | D |
| 9 | backup format | last 32 bytes = unkeyed BLAKE2b-256 of all before, checked first; limits above fixed maxima refused; NFC not promised: UTF-8 bytes exactly as typed; row order, NULL, chunk size, one read transaction stated; typed twice for every new password | libsodium already pinned; format freezes in M1 | D |
| 10 | hide titles | setting on = always "Reminder" + time only, locked or not; renamed "Hide titles in notifications" | lock-time redaction depends on a system setting | P+D |
| 11 | diagnostic log | table diag_log in native store, appendDiagnostics/readDiagnostics, 2,000 rows, kept by resetStore; errors: type, code, stack | UIX-018 forces app-db write failure | D |
| 12 | AND-005 | + resetStore, beginPass, takeLaunchRoute, append/readDiagnostics; - cancelRun; milestone per call; setNativeMeta always before syncRuns; restore order: resetStore, commit, meta, pass, snapshots | w12, p6 | C |
| 13 | revocation | honest: nothing until next open or daily job; REM-018 catches up. Not-exact mode = setWindow 10 min per row + one setAndAllowWhileIdle for the earliest. Shadow alarm = SPK-001 option only | advisor guidance; guard alarm is a new core mechanism | P |
| 14 | merged permissions | listed: ACCESS_NETWORK_STATE, FOREGROUND_SERVICE, app-scoped DYNAMIC_RECEIVER...; "network permission" = INTERNET | manifests read | P |
| 15 | `//` | moves to M3; grammar in a note: # @ (& from M4) only | no M1 screen opens a note | D |
| 16 | #name on an archived project | reuses and unarchives on save, preview says so | w21 wants a new project or a question; the preview + Save is the tap, no question in capture | D |
| 17 | catch-up noise | next_step on insert = first step after the run's last deliveries.fired_at; at insertion only, fires older than 24 h count as posted | rebuild and restore would post dozens | D |
| 18 | reminder never materialised | past step 0 also gets a run when no run of any outcome has the key and step 0 is later than reminders.updated_at and items.updated_at | w16, e19 | C |
| 19 | blocked notifications | no deliveries row, next_step kept, only future steps armed, caught up on grant | p-missed-1, e8 | C |
| 20 | acceptance of later features | QLT-012 rule: an acceptance line is run for the parts that exist, again in full when the rest ships; PLUS real M1 lines for REM-008/009/019/020, AND-008 (three-step plan handed to syncRuns) | w9, w22, p11 | C |

## Uncontested (applied with the refuter's wording)
02: DAT-005 purge list; DAT-010.1 open only when parent/project set; DAT-010 accept 1-4 in M1; DAT-012; settings Since column + new keys; invariant 4 "open, non-deleted".
03: REM-004 only when due gains a time; REM-005/7/8/10/11 wording; triggers + nag_level, project, project name, language, all_day_reminder_time; REM-007 first unlock; boot re-posts last posted step silently; boot test with headless off; detail text relative to fire day; planChain whole, cut to step 0 on gentle by callers until M2; NAG-003 exact instants.
04+corpus: token ends/punctuation; linking words; day-part beside a clock time; day words from logical day, optional `now` column; singular units, impossible dates, month clamp; ^ without due stays text; out-of-range token stays text; chip inserts backslash; title/paste limits block Save; quick-add draft in memory only.
05: sub-tasks (complete, drop, delete, move, restore); names by toLowerCase; Done list; reschedule keeps time; weekend; drag handle within equal priority; timed due -> logical day of its instant; "This time has passed: no reminder will fire" when no live run and no step 0 ahead.
08: bell = live and fired; UIX-010 Undo reverts the whole write; UIX-012, UIX-013, UIX-003 accept; More opens the item in M1.
09: notification tag = run id; pending intents distinct by data URI; battery settings screen; drain worker policy; alarm carries run, step, time; post then write.
11: SAF-005/007 settings scope; reworded alarms lines; save dialog named for M1.
12: QLT-004, QLT-007 unlock row, QLT-011, QLT-012. 13: build order + reminder domain step, `//`. 01: PRD-001, PRD-004 limits.

## Script-detectable classes
- M1 accept line naming a requirement of a later milestone: already covered by check_forward_references.
- New: every settings key in 2.3 has a Since milestone; every AND-005 call has a milestone; a corpus row's tokens need since >= that of the CAP-003 table (// row). Each with a red-first sabotage case.
- Schema: smoke test revives an ended run, and purge order (item with all dependants) runs clean.
- Not detectable: behavioural contradictions (rows 2-7, 17-19). Covered only by the re-read.

## Chapters 6, 7, 10, 14 and 16 (2026-12-26)

One reader who had not written them (opus, on commit 954d331) reported 28 findings; none loses data or a reminder. The author checked each
against the rule text and ran the reader's scripts again; there was no second refuter. The severity is the one after that check.
Not checked: every claim about iPhone, PowerSync and Android platforms, screens and languages, and releases.
"Asked and answered": the user answered on 2026-12-26 (Decisions Log of `docs/plans/phase0-experiments.plan.md`) and the chapters say it since then. "Known" means "Known issues" of that plan.

| # | Severity | Rule | Finding | Settled |
|---|---|---|---|---|
| F1 | P1 | MOM-007 | A Moment not acted on breaks a promise every day | A definition, not an error. Asked and answered |
| F2 | P1 | INS-007, INS-010 | Time already tracked still counts as load | Asked and answered |
| F3 | P1 | INS-005 to INS-007 | The estimate hint corrects its own correction | Asked and answered |
| F4 | P1 | INS-007, TSK-004 | A parent with undated sub-tasks counts as nothing | Asked and answered |
| F5 | P1 | ADP-032 | The Inbox card comes back at once after a round | Asked and answered |
| F6 | P2, was P1 | INS-011, INS-012 | Runs of all-day tasks flatter the morning | Only with a reminder added by hand (REM-004). Asked and answered |
| F7 | P2 | INS-010 | Evening tasks use up the working day | Asked and answered, replaces a narrower question |
| F8 | P2 | MOM-007, NAG-018 | The plan's own recommendation left a task without any promise | Recommendation corrected. Asked and answered |
| F9 | P2 | NAG-013, ADP-011 | A snooze of one hour ends as late | Asked and answered |
| F10 | P2 | ADP-013, ADP-014 | Early reminders counted as promises | Text corrected |
| F11 | P2 | ADP-014 | A quieter level for somebody who needed four alerts | Known, with the thresholds at the exit of M6 |
| F12 | P3, was P2 | ADP-013 | Its example is wrong while the task is still ignored | Text corrected by REC-010 |
| F13 | P2 | INS-013 | Nothing stores that a stuck task was handled; corrections count | Known (schema is frozen) |
| F14 | P2 | ADP-012, REC-010 | "At a Moment" on a repeating task rings the next day | Asked and answered |
| F15 | P3, was P2 | NAG-008, REM-010 | Ten minutes across the start of a day: snooze or Move | Text corrected: a snooze, as the code and the model have it |
| F16 | P2 | ADP-020, ADP-022 | "Chapter 1" and "Chapter 2" were one title | Corrected, rows AD3A, AD3B and AD48 |
| F17 | P2 | ADP-031 | "Unblocked" with a second blocker open | Text corrected; the pause of 30 days: Known |
| F18 | P2 | ADP-042 | No screen shows an archived note | Asked and answered |
| F19 | P2 | INS-002, DAT-005 | Runs of deleted tasks | Asked and answered |
| F20 | P2 | INS-016 | Friday plans Saturday, nothing plans Monday | Asked and answered |
| F21 | P2 | INS-009, ADP-030 | Capacity below zero; the labels ignore the calendar | The first corrected, the second asked and answered |
| F22 | P2 | INS-014 | One flight raises the alarm | Recommendation corrected. Asked and answered |
| F23 | P2 | MOM-009 | No call can post "Test now" | Known |
| F24 | - | SAF-012 | Two more values a server compares | No finding: both are dates and times, which SAF-012 exempts |
| F25 | P3 | MOM-008 | A note was given a due date | Text corrected |
| F26 | P3 | LTR-011 | `Draft` does not fit steps or a summary | Known |
| F27 | P3 | Chapter 13 | M3 and M4 cannot swap for NTE-011 | Text corrected |
| F28 | P3 | INS-003 to INS-006 | Five small edges | Known |
