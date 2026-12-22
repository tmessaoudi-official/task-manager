# phase0-experiments Plan

Goal: answer the eight Phase 0 questions of `docs/spec/13-milestones.md` (SPK-001 to SPK-008) with measurements, and apply the
prepared fallback of every experiment that fails, so that M1 starts on facts.

## Decisions Log
- [2026-12-22 00:35] AGREED: Start Phase 0; the user is asleep until about 08:00 on 2026-12-22 and asked for no questions and no blockers until then: finish everything that can be done without them.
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
| 2 | CI: build, permissions, emulator tests at API 31 and 36 | M | done | f10645c, runs 50948079345 and 50948079544 | .github/workflows/** |
| 3 | SPK-005 recurrence corpus and verdict | M | done | docs/spikes/SPK-005.md | spikes/recurrence/**, docs/spec/corpus/recurrence.tsv |
| 4 | SPK-006 sync adoption prototype and verdict | M | done | docs/spikes/SPK-006.md | spikes/sync/** |
| 5 | SPK-001 lab part built and tested (not the answer) | L | done | f10645c, lab run 50948079544 | spikes/lab/** |
| 6 | SPK-002 lab part built and tested (not the answer) | L | done | f10645c, lab run 50948079544 | spikes/lab/** |
| 7 | SPK-003, SPK-007, SPK-008 lab parts built and tested (not the answers) | L | done | f10645c, lab run 50948079544 | spikes/lab/** |
| 8 | APK and test guide handed to the user | S | done | 2026-12-22, artifact lab of run 50948079544 | docs/spikes/** |
| 9 | Phone report read, results written, fallbacks applied, pins updated | M | todo | - | docs/spikes/**, docs/spec/** |
| 10 | Repository skeleton with the static checks of QLT-006 | M | done | 54ba7d0 | app/**, packages/**, tools/check-code.py, .github/workflows/ci.yml |
<!-- /progress-block -->
### Blocked
### Needs input
- User: run the lab app on the reference phone and send back the report; name the phone (QLT-001).
- User: confirm or change seven picks of 2026-12-22 that change what the app does: recurrence written directly instead of with `rrule`; an all-day task ticked after midnight counts for the day before (REC-003); "every! month" after 31 January falls on the last day of February (REC-004); moving an occurrence with "yes" changes the weekday of the rule and keeps the total number (REC-007); removing the due date of a repeating task ends the repeat, after saying so (REC-007); "every! monday" means the same as "every monday" (CAP-007); the user interface imports only `domain`, never `data` or `platform` (AND-003).
### Needs research
### Fragile
### Known issues
- Two texts in `spikes/lab/lib/main.dart` are less exact than the guide: what the report holds (section 7), and that the days of the backup test "count again". Change them with the next build of the lab; the guide is right.
