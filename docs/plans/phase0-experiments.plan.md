# phase0-experiments Plan

Goal: answer the eight Phase 0 questions of `docs/spec/13-milestones.md` (SPK-001 to SPK-008) with measurements, and apply the
prepared fallback of every experiment that fails, so that M1 starts on facts.

## Decisions Log
- [2026-12-22 00:35] AGREED: Start Phase 0; the user asked for no questions and no blockers until the morning: finish everything that can be done without them.
- [2026-12-22 00:35] ASSUMED (review): One lab app for all phone experiments, exporting one report file — because the user installs once and copies no figures by hand (advisor agreed). Alternatives: one throwaway app per experiment; emulators only.
- [2026-12-22 00:35] ASSUMED (review): Accepting the Android SDK licences on the build machine — because no Android build is possible without them and the user asked for one (advisor agreed). Alternatives: build only in GitHub Actions, whose images have them accepted.
- [2026-12-22 00:35] ASSUMED (review): Build with the versions current on 2026-12-22 (Flutter 3.50.4, newest packages) and re-pin chapter 15 afterwards — because chapter 15 orders a re-read at SPK-004. Alternatives: the pins of 2026-11-29.
- [2026-12-22 01:48] ASSUMED (review): The release package is built for arm64-v8a only — because one package for three processor types is 64.6 MB and QLT-009 allows 40 MB (advisor agreed); the CI emulators keep using the x86_64 part. Alternatives: raise the budget; one package per processor type.
- [2026-12-22 01:48] ASSUMED (review): The product skeleton is one Flutter app in app/ and the plugin in packages/nagdone_native, with its own CI workflow, no feature code — because the exit of Phase 0 asks for a skeleton with the static checks of QLT-006 and the layout is easy to move (advisor agreed). Alternatives: the app at the repository root; wait for the phone results.
- [2026-12-22 02:18] ASSUMED (review): Recurrence is written directly and the rrule package is dropped — because behind the interface both pass all 142 rows and 25,000 random rules, while validation, zones, end dates and the anchor are our code either way and the package slows down with the age of a series; SPK-005 itself did not force this, since no case failed (advisor agreed). Alternatives: keep rrule behind the interface.
- [2026-12-22 02:18] ASSUMED (review): REC-003: an all-day task ticked at 00:30 counts for the logical day before — because DAT-008 already counts every other event that way (advisor agreed). Alternatives: count the calendar day.
- [2026-12-22 02:18] ASSUMED (review): REC-004: 'every! month' after 31 January falls on 28 or 29 February, and intervals count logical days on both sides — because skipping to 31 March would lose two months and a 01:00 task would otherwise never move forward (advisor agreed). Alternatives: skip to the next month that has the day.
- [2026-12-22 02:18] ASSUMED (review): REC-007: moving an occurrence with 'yes' changes the weekday or month day of the rule and lowers COUNT to what remains; the rule editor shows the remaining number — because without it the next occurrence falls back to the old day and a series of ten runs longer (advisor agreed). Alternatives: re-anchor only.
- [2026-12-22 02:18] ASSUMED (review): LTR-007 is rewritten with the four rules measured in SPK-006 — because SPK-006 asks for them and nothing in Phase 1 changes (advisor agreed). Alternatives: leave them in the report until Phase 2.
- [2026-12-22 02:31] ASSUMED (review): a skipped every! occurrence counts from the later of the skip day and the current due (REC-004) — because counting from the skip day alone can give the skipped date again. Alternatives: count from occurrence_key; forbid skipping in that mode
- [2026-12-22 02:31] ASSUMED (review): moving an occurrence with Yes replaces every matching entry of both lists by one entry; no match leaves the lists alone (REC-007) — because the old text had no answer for no ordinal, several matches or none. Alternatives: replace one entry only; ask the user
- [2026-12-22 02:31] ASSUMED (review): removing the due date of a recurring task ends the repeat, after saying so (REC-007) — because schema.sql refuses a repeat without a due. Alternatives: refuse the removal
- [2026-12-22 02:31] ASSUMED (review): every! with named days is the same as every (CAP-007) — because REC-004 forbids BYDAY and BYMONTHDAY there and fixed mode already gives the next such day after completion. Alternatives: keep the words in the title; block Save
- [2026-12-22 02:31] ASSUMED (review): every 3 days 8:00 typed at 10:00 starts tomorrow (CAP-007) — because CAP-006 already reads 8:00 alone that way. Alternatives: start in three days
- [2026-12-22 02:31] ASSUMED (review): interfaces of repositories and system capabilities live in domain; ui, data and platform import domain only; main.dart joins them (AND-003) — because the checker needs a rule it can test and clock.dart already works so. Alternatives: interfaces in data and platform with a naming rule
- [2026-12-22 02:31] ASSUMED (review): direct packages of app/ must be named in chapter 15 (check-code.py dependencies) — because a list of known collectors misses new ones. Alternatives: a committed list of all resolved packages
- [2026-12-22 02:37] ASSUMED (review): LTR-007 rule 2 keeps two lists (gone, and lost a clash) and treats references to purged rows as DAT-005 does; columns tied by one CHECK are merged as a group; joining with an older copy warns about purges before the first switch-on — because the old text dropped living rows and tags. Alternatives: refuse such uploads; one list. Phase 2 design, unmeasured
- [2026-12-22 02:37] ASSUMED (review): REC-001 also advances due_kind, and all-day is defined by rrule_anchor — because the CHECK on due_kind refuses the write otherwise. Alternatives: forbid moving between all-day and timed with No
- [2026-12-22 02:37] ASSUMED (review): REC-004 takes the logical day in the task's zone when it has one — because the phone's zone can give a next due before the completion. Alternatives: always the phone's zone
- [2026-12-22 02:37] ASSUMED (review): the strings check allows keys, routes and indexes, and any line marked // not shown: why — because AND-004 and UIX-001 need such literals. Alternatives: a longer list of exempt calls
- [2026-12-22 02:37] ASSUMED (review): the three-day test has 20 fires instead of 18, and stays open when a missed step lies before a restart — because the backup needs three full days and a silenced lab looks like a phone that was off. Alternatives: judge it green or red
- [2026-12-22 02:37] ASSUMED (review): the lab's questions about what the user saw accept Not sure, which leaves the result open — because an honest did-not-look was counted as red. Alternatives: keep yes and no
- [2026-12-23 17:00] AGREED: Certification: advisor() at every 3C and 6C gate, plus one reviewer panel with the project's own domain lenses on a frozen commit at each milestone end.
- [2026-12-23 17:00] AGREED: Expertise lives in the repository: a short CLAUDE.md (gates, commands, branch and frozen-file rules) and .claude/rules/expertise-core.md with sourced domains and lenses.
- [2026-12-23 17:00] AGREED: The pure Dart core of M1 (quick-add parser, reminder planning, other pure rules in app/lib/domain) starts before the phone report, test-first; no screens, alarms or database. Relaxes the handoff rule 'no feature code before the phone results are read' for this part only.
- [2026-12-23 17:00] ASSUMED (review): The audit of 6f8bd9d uses four domain lenses (Android platform; Flutter, UX and tests; data, time, crypto and privacy; CI, supply chain and evidence), one refuter each and a completeness critic - because they cover the domains of the plan's 'Stance to keep' plus test honesty and the public repository. Alternatives: the default three lenses; five refuters per P0 or P1.
- [2026-12-23 17:22] ASSUMED (review): quick-add: of several priorities, levels or estimates the last counts and the others stay in the title, like projects; an unaccented 'a' means 'à' only when the app is in French; '’' and no-break spaces are read like plain ones (CAP-003) — because the text gave no answer, and a dropped word would be lost. Alternatives: the first counts; refuse the draft
- [2026-12-23 17:22] ASSUMED (review): limits the app admits: five instead of two (PRD-004), and the battery setting Restricted shows the fix-it banner like the standby bucket (REM-016) — because Android's pages say reminders are lost in each case. Alternatives: keep two and correct them after the phone test
- [2026-12-23 17:22] ASSUMED (review): '1 day before' keeps the time of day when the clocks change (REM-002), a logical day runs from one day_start to the next (DAT-008), and the phone's own offsets win over the package's (REM-002) — because the old text was one hour off twice a year and failed for zones such as Europe/Amsterdam. Alternatives: count 24 hours
- [2026-12-23 17:22] ASSUMED (review): data safety: a local copy before each migration and restore, a screen for a damaged database (new requirement DAT-013), old backups migrated in a temporary database (SAF-005), the file header bound to the first chunk (SAF-002), common passwords refused (SAF-006) — because each closes a shown way to lose data or to open a backup. Alternatives: only the restore order now, the rest before M4
- [2026-12-23 17:22] ASSUMED (review): screens: tokens are undone on chips in the preview line, 'no reminder' is said before saving (CAP-011), Undo stays while a screen reader is on (UIX-010), rows show P1 to P3 (UIX-004), Move up and Move down exist beside dragging (TSK-011), the French tab reads 'Réception' — because the old text broke UIX-015 or the label wrapped at 360 dp. Alternatives: drop the promise of WCAG AA
- [2026-12-23 17:22] ASSUMED (review): alerts: in one minute the loudest reminder is heard (NAG-006), and the shutdown prompt and backup warnings get channels of their own (AND-006) — because a whisper could mute an alarm, and switching off one prompt would have silenced reminders. Alternatives: first come, first heard; one quiet channel
- [2026-12-23 17:22] ASSUMED (review): scores of repeating tasks: one estimate sample per occurrence (INS-005), their occurrences count in later days (INS-007), they are never zombies (INS-013); a task counts once in 'day that fits' (ADP-030); 'Test now' of a Moment makes no promise (MOM-009) — because the formulas were written for tasks that close once. Alternatives: decide at M4 to M6
- [2026-12-23 17:27] ASSUMED (review): smaller texts: every kind of space becomes an ordinary one in a title (CAP-010), the self-test says when the app was open (REM-015), the phone's 'next alarm' shows reminders and a tap opens the item (REM-005), the forecast offers the median time of the better part of the day (INS-012) — because each was open or misleading; the first follows the code, which was written before the text. Alternatives: keep the typed space; ask at M1
- [2026-12-23 17:42] AGREED: The lab is rebuilt before the user runs the phone test, so that no test can pass without the condition it is named after.
- [2026-12-23 17:42] AGREED: FLU-1: a repeating task that was ignored rings once at each new occurrence, naming the day it has been open since (one alert, not the whole chain); Drop stays at hand.
- [2026-12-23 17:42] AGREED: CRI-1: only the due time makes a promise. An early reminder is information: it makes none and ends quietly. Done before the due time counts as kept.
- [2026-12-23 17:42] AGREED: Quick-add learns '1er mars', 'dec 15th', '9 am', 'december 15, 2027'; '8h du matin' and '8h du soir'; 'tonight at 12' and 'tonight 1:30' as the coming night. 'il a 5 ans' stays as it is.
- [2026-12-23 17:54] ASSUMED (review): lab rebuild: both schema files stay as they are (DAT-1, CRI-5, CRI-7, FLU-14 wait, nothing in the lab runs them); the three days alone have one alarm a day, 12 hours from the backup job, instead of twenty, and turn the widget's page at the real 04:00; the backup is judged by its 24-hour job alone; a control alarm adds a line and never decides — because the old alarms woke the phone every four hours and so helped the backup, and new measuring code must not spoil a result of several days (advisor agreed on the schema, the 24-hour job and the controls; the one alarm a day is my own). Alternatives: two separate periods of three days; change the schemas now
- [2026-12-23 18:27] ASSUMED (review): early reminders and promises (NAG-018, NAG-012 to NAG-014): one promise for each due, so a reminder after the due makes none; an early reminder is one alert unless it has a level of its own; a whole day counts as kept until it ends; Not today is offered only from the due day on; the Decide card lists a task once, and never a whisper or a note; a new notification of a task replaces its finished older one - because the ruling says only the due time promises, and advisor agreed. Alternatives: every reminder a promise, whole days late after 60 minutes, one card entry per missed reminder
- [2026-12-23 18:27] ASSUMED (review): ignored repeating tasks (REC-010, REM-012): each ring is a promise of its own, because ADP-013 counts missed days; only the reminder closest to the due rings again; a snooze that would pass the next ring makes way for it; tasks counted from completion do not ring again - advisor agreed on the first, the models decided the third. Alternatives: rings outside the score, every reminder rings again, the snooze wins
- [2026-12-23 18:38] ASSUMED (review): quick-add, beyond the three rulings of 2026-12-23 17:42: 'le 1er' with no month stays text, although 'le 15' alone is a date (CAP-004), so 'payer le loyer le 1er' gets no due - because 'lire le 1er tome' would lose its words; tonight at 2 and at 3 are the coming night as 1:30 is; 'ce soir à 12h' is midnight in French too; after a comma a year counts only from this year on. Alternatives: 'le 1er' as a date at the end of the text, or always; only 12 and 1 as the small hours; 12h as noon in French
- [2026-12-23 18:58] ASSUMED (review): after a long time without a pass, an early reminder whose due has come is not announced as missed (REM-003) - because of NAG-018: an early reminder is information and ends at the due; the missed due itself is announced. Alternative: announce both
- [2026-12-23 19:11] ASSUMED (review): order of the lists (TSK-008, TSK-009): overdue day by day with timed tasks before all-day ones; equal rows by priority, then manual order; completed newest first; weeks of Upcoming begin on week_start, the first one shortened by the seven single days; empty groups hidden - because the texts for today, TSK-003 and DAT-009 already say so for the neighbouring cases; advisor agreed. Alternative: one flat order by due
- [2026-12-23 19:11] ASSUMED (review): a task completed today stays under completed today also when its project is archived (TSK-005, TSK-008) - because TSK-005 hides only open tasks. Alternative: hide it too
- [2026-12-23 19:17] ASSUMED (review): the one-tap days of Reschedule are logical days (TSK-010): at 22:00 on 2 December, Today moves a task at 00:30 to the 3rd and Tomorrow to the 4th - because read as calendar dates Today gives an overdue task and Tomorrow one that stays under Today, against TSK-008 (0 of 41,472 cases land elsewhere, against 6,912 and 9,516), and REC-004 counts this way; advisor agreed. In 4 of 8 rows typed words (CAP-006) give another date; listed under Needs input. Also: This time has passed is said when all reminders are past (UIX-006), in all three places. Alternatives: the calendar date; the next instant of CAP-006
- [2026-12-23 19:38] ASSUMED (review): A task whose only sub-tasks are in Trash can be made a sub-task; those then let go of it and come back as tasks of their own (TSK-004) - because one level of sub-tasks (DAT-010) must also hold after a restore, and the reviewer asked for the rule to be written down. Alternatives: refuse the move because of an item the user no longer sees; let the restored item become a sub-task of the new parent.
- [2026-12-23 19:56] ASSUMED (review): Undo also puts back what a pass changed since the action: a reminder that was waiting waits again, with a snooze it got since; a run takes back its level, its place in the scores and an earlier outcome (UIX-010) - because the rule says 'as if it had not happened', and 20,000 random rounds beside a world without the action show it; the reviewer agreed. Alternatives: leave such a reminder silent; cancel it.
- [2026-12-23 20:17] ASSUMED (review): CAP-014: the limit of 50 lines counts the lines that are not empty and holds for both choices — because empty lines are skipped anyway and one limit is simpler to explain; advisor() agrees. Alternatives: count every line; no limit for one item with a body
- [2026-12-23 20:17] ASSUMED (review): REM-016: while a self-test is running, neither the banner of a failed test nor that of a missing test is shown — because the answer is two minutes away; advisor() agrees. Alternatives: keep the old banner until the result is in
- [2026-12-23 20:17] ASSUMED (review): REM-015: a self-test without permission for exact alarms has a result of its own, not permitted, beside late and missing — because the user has to do something else about it; advisor() proposed it. Alternatives: report it as late
- [2026-12-23 20:51] ASSUMED (review): DAT-005, TSK-014: the 30 days in Trash are 30 times 24 hours from the deletion, for the days left as for the purge — because the deletion is stored as an instant and nobody waits for a time of day; advisor() asked for the pick. Alternatives: 30 calendar days of the phone's zone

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
| 1 | Toolchain script, lab skeleton, release build with the full package set | M | done | docs/spikes/SPK-004.md | spikes/lab/**, spikes/toolchain.sh |
| 2 | CI: build, permissions, emulator tests at API 31 and 36 | M | done | a3aae0b, runs 50948079345 and 50948079544 | .github/workflows/** |
| 3 | SPK-005 recurrence corpus and verdict | M | done | docs/spikes/SPK-005.md | spikes/recurrence/**, docs/spec/corpus/recurrence.tsv |
| 4 | SPK-006 sync adoption prototype and verdict | M | done | docs/spikes/SPK-006.md | spikes/sync/** |
| 5 | SPK-001 lab part built and tested (not the answer) | L | done | a3aae0b, lab run 50948079544 | spikes/lab/** |
| 6 | SPK-002 lab part built and tested (not the answer) | L | done | a3aae0b, lab run 50948079544 | spikes/lab/** |
| 7 | SPK-003, SPK-007, SPK-008 lab parts built and tested (not the answers) | L | done | a3aae0b, lab run 50948079544 | spikes/lab/** |
| 8 | First APK and test guide handed to the user; replaced by row 14 | S | done | 2026-12-22, artifact lab of run 50948079544 | docs/spikes/** |
| 9 | Phone report read, results written, fallbacks applied, pins updated | M | todo | - | docs/spikes/**, docs/spec/** |
| 10 | Repository skeleton with the static checks of QLT-006 | M | done | 59d50f0 | app/**, packages/**, tools/check-code.py, .github/workflows/ci.yml |
| 11 | Audit of 6f8bd9d against published practice, five lenses, findings refuted; everything outside the frozen files settled | L | done | 468b2c7; 63 findings and a refuter each: 61 stand, 2 fell; 12 more of the critic were read against the text only | docs/spec/**, tools/**, .github/workflows/ci.yml |
| 12 | Project instructions, expertise file and lenses | M | done | expertise-verify --strict: 0 findings | CLAUDE.md, .claude/rules/expertise-core.md |
| 13 | M1 pure rules before the phone report: quick-add, reminder chain, runs, zones and days, sort keys, lists by day, settings, sub-tasks, draining, undo, edits, banner, pasted lines, names. What is left of M1 needs native code, the database, encryption or a screen, except two small rules: the backup password (SAF-006, waits for an answer) and the backup file name (SAF-002, comes with the format) | L | done | 238f3f7, fc6e776, c137162, 2d2d72b, 4a6822c, 31b7c1d, 299ddd9, 376d301, 693c05c, 7e485c0, a746708, a2c4b41, 948e301, 67ece76; the requirements left out are listed under "M1 requirements that no domain test names"; every planted error of `tools/test_domain.py` caught | app/lib/domain/**, app/test/domain/** |
| 14 | Lab rebuilt so that no test passes without its condition; new package and guide handed over | L | doing | lab tests 40 of 40, Kotlin tests pass; run 51410402667: both `days` jobs failed in the driver, which restarted before the home screen had saved the widget: while it is paused it only queues a new widget, and saves it when it is next shown [Verified: Launcher3 of Android 16, `ItemInstallQueue` and `Launcher.onPause`; the log shows no saved entry; `widget_restart` did show the home screen and kept the widget]. `swiped` passes on both, 3 of 3, but no gesture worked: the app was removed by the call behind it (`am stack remove`). Driver changed in 66a21a1 and after, played on a pretended phone (`test_drive.py`) | spikes/lab/**, spikes/toolchain.sh, .github/workflows/lab.yml, docs/spikes/phone-guide.md |
| 15 | The rulings on ignored repeating tasks and early reminders, and three quick-add wordings, in spec, corpora and code | M | done | 4718439, 89699ee, e48f404, 1ae67ec; the rings themselves (REC-010) are code of M2 | docs/spec/**, tools/**, app/lib/domain/** |
<!-- /progress-block -->
### Blocked
### Needs input
- User: run the lab app on the reference phone and send back the report; name the phone (QLT-001).
- User: confirm or change eleven picks of 2026-12-22 that change what the app does: recurrence written directly instead of with `rrule`; an all-day task ticked after midnight counts for the day before (REC-003); "every! month" after 31 January falls on the last day of February (REC-004); moving an occurrence with "yes" changes the weekday of the rule and keeps the total number (REC-007); removing the due date of a repeating task ends the repeat, after saying so (REC-007); "every! monday" means the same as "every monday" (CAP-007); the user interface imports only `domain`, never `data` or `platform` (AND-003); a skipped `every!` occurrence counts from the later of the skip day and the due (REC-004); "every 3 days 8:00" typed at 10:00 starts tomorrow (CAP-007); days of a repeating task are counted in the task's own zone when it has one (REC-004); an occurrence of an all-day series that was given a time is followed by an all-day one (REC-001).
- User: SAF-012 promised encrypted sync later "without a data migration" (D9). Three values that the sync server compares (tag names, Moment labels, note line hashes) would need keyed hashes first; the text now says so.
- User: confirm or change the twenty-one groups of picks of 2026-12-23 in the Decisions Log (the last seven are about early reminders, ignored repeating tasks, missed early reminders, the order of the lists, completed tasks of an archived project, the days of Reschedule, and quick-add, where "payer le loyer le 1er" gets no date; one is about sub-tasks in Trash; one about what Undo puts back; one about pasted lines; two about the self-test; one about the 30 days in Trash); all are visible in the app except the one on scores before M4.
- User: a reminder of a task in an archived project still fires (TSK-005), but the task then stands in no group of Today, only under Browse → Archived projects. Should Today show it while its reminder waits for an answer?
- User: "today" has two meanings after midnight. Typed at 01:00 on 3 December, "today 15:00" is the 3rd and "tomorrow 0:30" was half an hour ago (CAP-006; the preview says so); a task due at 01:00 that night stands in Today and reads "Tomorrow, 01:00" (UIX-016); the Reschedule button Today means the 2nd, which the app still calls today, and Tomorrow at 0:30 is the night after. Should typing follow the button?
- User: "vendredi 15 décembre" keeps "vendredi" in the title. Should a weekday before a date be read as part of it?
- User: the backup password (SAF-006): does `12345678` in capitals or with accents count as the same common password, what is one character of "at least 8", and from which free lists come the 10,000 common passwords and the words of the proposed one? Needed for the manual export of M1.
- User: the ruling puts the reviewer panel at the end of M1. The pure rules are finished now and nothing is built on them yet: should a panel read them already, besides the one at the end?
- User: should commits carry GitHub's noreply address? The e-mail address is in every public commit.
### Needs research
### Fragile
### M1 requirements that no domain test names
Of the 117 requirements of M1, tests in `app/test/` name 42 (some only for the part that is a pure rule). The others wait for the phone report, because each needs:
- native code, alarms, notifications: REM-001, REM-005, REM-006, REM-007, REM-008, REM-009, REM-010, REM-013, REM-014, REM-018, REM-019, DAT-012, AND-001, AND-002, AND-005, AND-006, AND-007, AND-008, AND-011, AND-012, SAF-010
- the database: DAT-001, DAT-002, DAT-003, DAT-004, DAT-006, DAT-007, DAT-013, TSK-001, SAF-007, SAF-009
- encryption and files: SAF-001, SAF-002, SAF-005, SAF-006
- a screen: PRD-003, PRD-004, CAP-001, CAP-012, TSK-011, NTE-001, NTE-003, NTE-004, UIX-002, UIX-003, UIX-004, UIX-005, UIX-008, UIX-011, UIX-012, UIX-013, UIX-014, UIX-015, UIX-017, UIX-018
- a promise, a process or a layout of the code, held by CI, by a checklist or by reading: PRD-001, PRD-005, PRD-008, PRD-009, CAP-002, AND-003, AND-004, AND-013, SAF-011, SAF-012, QLT-002, QLT-005, QLT-006, QLT-007, QLT-008, QLT-009, QLT-010, QLT-011, QLT-012, QLT-013
### Known issues
- **Lab, limits that stay after the rebuild**: the restricted standby bucket can only be set from a computer, and Android 12 refuses it for an app that was just used; when the phone tells the app late about a restart, the report cannot say whether the user unlocked late (Android tells only running apps about the unlock); a late page turn of the widget is reported as open, not as a failure, because nobody has decided how late is too late.
- **Schema, frozen until the phone report is read**: `widget_rows.id` cannot hold one task on two days (DAT-1); a Moment needs an address that an iPhone cannot give (CRI-5); `note_suggestions` and the settings have no place for "shown", "asked once" and "handled" (CRI-7, FLU-14).
- Before M4: a Moment reminder waits for a background job and a Flutter start; let native code post the first notification itself, or measure the delay (CRI-4). Before M5: nothing yet can post the shutdown prompt while the app is closed (CRI-6). Before Phase 2: MOM-001, MOM-011, TSK-013, REM-014, REM-018 and INS-014 are tagged `both` but differ on an iPhone (CRI-5).
- 56 of the 64 CHECK rules and unique indexes of `schema.sql` can be removed without the spec checker noticing (PRO-4). The data tests of M1 have to cover them.
