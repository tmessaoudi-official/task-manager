# task-manager exploration Plan

## Decisions Log
- [2026-11-01 22:10] AGREED: Task is Large, research/design only — deliverable is a report (artifact page + Markdown copy), no app code.
- [2026-11-01 22:10] AGREED: Audience is "me first, product later" — must integrate deeply with daily life (phone, PC, calendar, home-screen widgets, OS reminders/notifications).
- [2026-11-01 22:10] AGREED: Deliverable is a rich Artifact page plus a Markdown copy in this repo.
- [2026-11-01 22:20] AGREED: Phone strategy — cross-platform codebase, Android first; iOS kept ready for a later phase (user uses Android daily).
- [2026-11-01 22:20] AGREED: Calendar integration targets Google Calendar, Outlook/Microsoft 365, Apple/iCloud and Nextcloud/CalDAV, plus phone and desktop notifications.
- [2026-11-01 22:20] AGREED: Desktop strategy — cross-platform native desktop app, Ubuntu (GNOME/Wayland) first; Windows/macOS later from the same code.
- [2026-11-01 22:25] AGREED: Framework — user leans Flutter, but research decides neutrally among Flutter / KMP+Compose / RN-Expo / Tauri 2 and presents the decision with reasons for the user to validate or change.
- [2026-11-01 22:25] AGREED: Certification tier — advisor() at 3C/6C gates.
- [2026-11-01 22:25] AGREED: This directory is its own git repo (master), local identity Takieddine MESSAOUDI <takieddine.messaoudi.official@gmail.com>, signing key 0C537690706EB7F5, commit+tag gpgsign on.
- [2026-11-01 22:25] AGREED: Remote is a PUBLIC GitHub repo tmessaoudi-official/task-manager (free unlimited CI), SSH, plain push of master.
- [2026-11-01 23:17] AGREED: D1 framework validated by user: Flutter 3.47.9 + in-repo Kotlin Android module (KMP runner-up not pursued).
- [2026-11-01 23:17] AGREED: D11 licence validated by user: AGPL-3.0 for the repository.
- [2026-11-01 23:18] AGREED: D10 name: Holdfast acceptable but user objects it does not evoke a task/todo app; requires a verified-unused name - availability research (stores, trademarks, domains, registries) before fixing it.
- [2026-11-01 23:46] AGREED: D10 name chosen by user: Nagdone (app id app.nagdone; domain nagdone.app). Formal EUIPO/INPI clearance and domain/GitHub-org registration remain the user's manual steps.
- [2026-11-29 15:14] AGREED: Spec scope: write an implementation-ready spec covering Phase 0 and Phase 1 in full, split into milestones with the local-only build first; Phases 2-4 fixed at interface level only. User added: 'this needs to be a mobile app' and 'maximum imagination and innovation' (what 'mobile app' means for the Ubuntu desktop scope is still to be confirmed).
- [2026-11-29 15:15] AGREED: Notes: light first-class notes (Markdown text, project, tags, links to tasks; a line can become a task; a note can carry a reminder). No notebook tree, no rich editor.
- [2026-11-29 15:15] AGREED: Intelligence: rule-based on-device insight from Phase 1 (no AI model); AI model features stay in Phase 3 behind a defined interface.
- [2026-11-29 15:15] AGREED: Open decisions accepted at the report's recommended defaults: D2 Flutter 3.47.9 pin then 3.50; D3 self-hosted sync + Tailscale; D5 ignore Google Tasks; D6 ADB + Limited Distribution; D7 SCHEDULE_EXACT_ALARM only; D8 Anthropic Haiku via BYOK now, proxy at Phase 3; D9 E2EE in Phase 4, schema ready now; D12 free/OSS + Sync & AI subscription; D13 .deb now, Flatpak in Phase 4; D14 Wear OS notification bridging only. D4 (first calendar provider) has no concrete default in the report ('whichever the user lives in') and stays open for the Phase 2 spec.
- [2026-11-29 15:19] AGREED: Mobile scope: Phase 1 is mobile only. Ubuntu desktop app, phone-to-PC sync and the local MCP server move to Phase 2 (supersedes the 2026-11-01 'Ubuntu first' desktop ruling for Phase 1); schema stays sync-ready, with export and backup. User added: 'support iphone too' (iPhone timing and prerequisites still to be confirmed).
- [2026-11-29 15:19] AGREED: Innovation packs in Phase 1, all on-device with no AI model: Nag engine (escalating varied nag-until-done, per-task nag level, third-snooze decision prompt, future-self message); Honest mirror (promise ledger, slip reasons, slip forecast, capacity meter with personal estimate ratio, evening shutdown review); Moments phone edition (Bluetooth connect/disconnect cues); Living notes (commitment detection in notes, note pinned to a Moment).
- [2026-11-29 15:21] AGREED: iPhone: the spec is iPhone-ready (every Phase 1 feature specified for both phones, with iPhone limits and fallbacks); Android is built and released first; iPhone is the first milestone of Phase 2. User has neither a Mac nor an iPhone: the spec plans iPhone builds on rented macOS build machines and lists a Mac and a test iPhone as prerequisites before iPhone work starts.
- [2026-11-29 15:28] AGREED: Backup in Phase 1: automatic daily password-encrypted export to a folder the user chooses, keeping the last 14 files, plus manual export and restore; restore re-runs permission onboarding.
- [2026-11-29 15:28] AGREED: Nag chain ending (approved with the plan as a default to confirm in daily use): no nagging in quiet hours (default 22:00-07:00) except alarm-level tasks; at most 6 escalation steps per reminder; then the reminder is marked broken in the promise ledger and reappears once in the next morning review.
- [2026-11-29 15:28] AGREED: Plan files live in the repository (docs/plans/). Helper agent models: documentation page readers on sonnet; the final cold-read reviewer on opus. The spec overrides the exploration report wherever the 2026-11-29 rulings changed scope; D3 and D13 apply from Phase 2, D8 from Phase 3, D2 becomes Flutter 3.50.x if every Phase 1 plugin supports it.
- [2026-11-29 16:03] ASSUMED (review): Two database files with one owner each (nagdone.db Dart-only, native.db Kotlin-only) — because two SQLite builds on one file in one process can corrupt it (sqlite.org howtocorrupt 2.3). Alternatives: one shared file (ruled out), native reads via Dart only
- [2026-11-29 16:03] ASSUMED (review): Minimum Android API 31, minimum iOS 17; Riverpod + go_router + Pigeon; own Kotlin plugin instead of notification/workmanager/widget plugins; Moment reminders default to nudge level; backup format NDBK v1 (Argon2id + XChaCha20-Poly1305) — because each is the simplest option meeting the spec's rules. Alternatives: API 24, Bloc, third-party plugins, task-level Moment nags
- [2026-11-29 20:50] AGREED: AI rule: no paid or hosted AI model in any phase. Only a free model that runs on the phone itself may be added later, as an optional extra that is never required; every feature works without it. D8 (hosted model with the user's own key) is withdrawn; D12 becomes a paid option for hosted sync only. Intelligence means smart rule-based behaviour on the phone.
- [2026-11-29 20:50] AGREED: Smart behaviour packs added to the Phase 1 spec, all four: Reminding (adaptive nag level, snooze choices ordered by what worked, grouped alerts, earned quiet), Notes (linked note shown with a task's reminder, forgotten lists in the evening review, linked notes on Today), Capture (duplicate warning, project and tag suggestions, repeat detection), Planning (reschedule choices that show which day has room, blocker follow-up, inbox sort for old items).
- [2026-11-29 20:50] AGREED: Autonomy rule for smart behaviour: mixed. The app may order and group on its own; anything that changes a time, a nag level or a task needs one tap; every smart choice carries a 'Why?' line with the numbers behind it.
- [2026-11-29 20:52] AGREED: Spec update plan approved (steps 11-17): smart behaviour goes into a new chapter 16 (prefix ADP) with one shared suggestion mechanism and reference functions with test rows; Phase 1 gains a sixth milestone M6 for the history-based rules (grouped alerts in M2, capture pack and note links in M3); the existing spec is committed locally as a checkpoint before any edit, without push.
- [2026-11-29 21:09] ASSUMED (review): Adaptive rule thresholds and details in chapter 16, picked as first values to be confirmed at the exit of M6: snooze order needs 5 uses and a 50% done rate over 90 days and moves only the best choice; stronger level at 3 broken of the newest 5 runs, quieter level at 8 kept runs with no snooze, both for recurring tasks only, floor nudge, alarm never proposed, 30-day pause; duplicate at 75% shared words; project or tag hint at 3 tasks and 80% over 180 days; repeat proposal on six exact spacings of three tasks; day fits at 80% of capacity; Inbox sort at 5 items older than 7 days; forgotten list at 14 days; turn-off question at 6 of 10 dismissed. Also: a reminders.once column for the At a Moment snooze, and the blocker link changes no reminder — because each is the simplest rule consistent with the approved packs and the mixed autonomy ruling. Alternatives: per-project levels, looser spacing tolerance for repeats, pausing a blocked task's reminders
- [2026-11-30 12:24] AGREED: Push everything plus a resume kit so a cloud session can resume step 17: spec committed as uncertified checkpoint 6223fe3; handoff, sabotage script (rebuilt from transcript f84f518e, 20 of 20), cold-read prompt and expertise files copied to docs/resume/ (not tools/, pending the 17b proposal); README points to the kit.
- [2026-12-21 23:08] ASSUMED (review): 17a effort split after ADP-001 to ADP-004 moved to M3: 5 h of adaptive work in M2, 40 h in M3, 80 h in M6 (M2 155 h, M3 170 h, total still 855 h) — because the four shared rules are about 5 h of the former M2 share. Alternatives: leave 10/35/80; re-estimate every milestone
- [2026-12-21 23:08] ASSUMED (review): 17c cold read runs as four independent opus readers with different lenses (the recovered whole-M1 prompt; reminder engine; capture, tasks and screens; platform and data safety), each followed by one opus refuter, on a frozen commit — because the tier and the model were ruled on 2026-11-29 (advisor + cold read, opus) and one reader alone is a single point of failure. Alternatives: the single recovered reader
- [2026-12-21 23:31] AGREED (ratified ASSUMED, 2026-12-22 00:21): PRODUCT, user-visible: the setting becomes 'Hide titles in notifications' and works locked or not (commit 4792182) — because the lock-screen variant depends on a phone setting the app cannot read reliably. Alternatives: keep it lock-screen only, with a warning that the phone decides.
- [2026-12-21 23:31] REJECTED (by the user, 2026-12-22): PRODUCT, user-visible: the // note prefix moves from M1 to M3 (commit cccc216) — because M1 has no screen that opens a note. Alternatives: a plain note editor in M1 (about 5 h, Speculative).
- [2026-12-21 23:31] AGREED (ratified ASSUMED, 2026-12-22 00:21): PRODUCT, user-visible: reminders of tasks in an archived project still fire, and #name of an archived project brings it back on save with a notice in the preview (commit c4a467f) — because PRD-002 forbids silent loss and Save is the tap. Alternatives: silence archived projects; create a second project with the same name; ask.
- [2026-12-21 23:31] AGREED (ratified ASSUMED, 2026-12-22 00:21): PRODUCT, user-visible: sub-tasks (commit 360c7d5): closing a parent asks, No or a notification button leaves them open as rows naming the parent; delete and move take them along; restore brings them back — because the old rule contradicted its own question. Alternatives: close sub-tasks with the parent always; forbid closing a parent with open sub-tasks.
- [2026-12-21 23:31] AGREED (ratified ASSUMED, 2026-12-22 00:23): PRODUCT, user-visible: in M1 a whisper task is silent (channel quiet) and the other levels ring once on gentle; an unanswered reminder stays live until answered, closing as broken starts in M2 with the Decide card (commit ff7b088) — because chapters 9 and 13 disagreed and M1 had no card to show a broken run. Alternatives: every level on gentle in M1; close unanswered runs from M1.
- [2026-12-21 23:31] AGREED (ratified ASSUMED, 2026-12-22 00:23): PRODUCT, user-visible: quick-add grammar completed with 24 corpus rows: day words count from the logical day before 04:00; 'tomorrow evening 7:30' is 19:30; 'at 3:30' is 15:30 but '3h30' and '03:30' are as written; a due already past shows 'This time has passed: no reminder' — because the readers found two readings of each. Alternatives: calendar day words; hours always as written.
- [2026-12-21 23:31] ASSUMED (review): ENGINE (ff7b088): a cancelled run goes live again when its occurrence is needed again, any other outcome never does; the 40 earliest alarms with native top-up and no 48 h window; one pass at a time through beginPass(); self-test outside run_state; catch-up ignores steps older than 24 h only when a row is new to the store; diagnostic log in the native store — because each closed a trace that lost or repeated a reminder (executed on schema.sql where possible). Alternatives: a partial unique index with two ledger rows per promise; a pass counter in the app database; a test row in run_state.
- [2026-12-21 23:31] AGREED (ratified ASSUMED, 2026-12-22 00:23): PLATFORM: withdrawing the exact-alarm permission silences reminders until the next app open or daily job; stated openly instead of adding an always-armed shadow alarm, which SPK-001 will try (ff7b088) — because Android cancels exact alarms on withdrawal (verified 2026-12-21). Alternatives: adopt the shadow alarm now.
- [2026-12-21 23:31] ASSUMED (review): FORMAT: the backup file ends with a BLAKE2b-256 hash, checked before the password; passwords are used as typed and entered twice — because otherwise a wrong password and a damaged file cannot be told apart, and the format freezes in M1. Alternatives: SHA-256; a password check value in the header.
- [2026-12-21 23:41] AGREED (ratified ASSUMED, 2026-12-22 00:23): PRODUCT, user-visible: Today gets a group for tasks that are not due, or due later, whose reminder is unanswered — because after a restore such a reminder is silent and the task was listed nowhere. Alternatives: announce every old reminder again after a restore; list them only in the task.
- [2026-12-21 23:41] AGREED (ratified ASSUMED, 2026-12-22 00:21): PRODUCT, user-visible (M2): completing or skipping a recurring task deletes its absolute reminders that lie before the new due time — because they belonged to the finished occurrence. Alternatives: let them ring although the occurrence is done.
- [2026-12-21 23:41] AGREED (ratified ASSUMED, 2026-12-22 00:23): PRODUCT, user-visible: after a restore or a lost native store, a reminder that fired in the last 24 hours may be announced once more — because the record that it fired is lost with the store and a repeat is better than a loss. Alternatives: record every fire in the app database too.
- [2026-12-21 23:41] AGREED (ratified ASSUMED, 2026-12-22 00:23): PRODUCT, user-visible: 'tonight at midnight' and 'tonight 1am' mean the night that follows, so the date is the next day — because the literal date is already past. Alternatives: keep the literal date and show 'This time has passed'.
- [2026-12-21 23:50] AGREED (ratified ASSUMED, 2026-12-22 00:23): PRODUCT, user-visible (M2): the safety notification of a recurring task, shown only when no background work ran since the last Done, has a single button, More — because a Done on it could complete the wrong day when a task has two reminders. Alternatives: a Done without a run id that also stops the task's other safety fires.
- [2026-12-22 00:23] AGREED: M1 gets plain notes: a simple text editor for notes, so the // prefix of quick-add works from M1. About 5 h more in M1 (Speculative). Markdown, links, pins, commitment detection and note search stay in M3.
- [2026-12-22 00:24] ASSUMED (review): ENGINE correction to the entry of 2026-12-21 23:31: a run that ended as kept before its own reminder time also goes live again when its task is open again (1da4172), not only a cancelled one — because a task completed early and reopened lost its reminder (executed on schema.sql). Alternatives: the special clause in TSK-002, which revived runs of removed reminders.
- [2026-12-22 00:24] ASSUMED (review): PRODUCT details of plain notes in M1: autosave, a list by last edit, notes shown on project and tag screens and in the Inbox, no swipe on a note row, an empty title keeps the last one; 5 h moved from M3 to M1 with the total unchanged (Speculative) — because the ruling of 2026-12-22 asks for a usable editor and these rules already existed for M3. Alternatives: a note screen without a list.
- [2026-12-22 00:28] ASSUMED (review): PRODUCT details of notes and task text (f285c59): Undo and Redo buttons on the note screen; a title over 500 or a body over 100,000 characters is refused with a message, for tasks too; quotes and backslashes in a // line work as in the rest of quick-add — because autosave with no history could otherwise lose text, and the schema refuses longer text. Alternatives: cut long text; keep quotes as typed in notes.
- [2026-12-22 00:30] AGREED: Start Phase 0 (SPK-001 to SPK-008): plan the experiments and write the test code in the cloud session, starting with exact alarms; the user runs it on their phone.

## Formal Plan
1. Repo setup: git init + local identity/signing (done), README + .gitignore, gh repo create --public, signed initial commit, push.
2. Research workflow: 6 web-sourced researchers (competitors; differentiators; OS integration Android/iOS/Linux/Win/macOS; framework comparison; sync/backend local-first vs BaaS; privacy/AI/policy/cost risks) each pipelined into an adversarial verifier (Rule 9 deprecation lens) → synthesis architect (concept, architecture, effort in hours + calendar weeks, roadmap with personal MVP first, framework decision + why).
3. Write the report: Markdown copy at docs/research/exploration.md + Artifact page.
4. 6C advisor() certification, signed commit + push, present link, stop.

### Spec plan (approved 2026-11-29)

Goal: an implementation-ready spec for Nagdone as a mobile app (Android built first, iPhone-ready), with tasks, light first-class notes and four on-device packs; Phase 0-1 in full, Phases 2-4 at interface level. The spec overrides `docs/research/exploration.md` wherever the 2026-11-29 rulings changed scope.

5. Checker first: `tools/check-spec.py` (+ `tools/nag_plan.py` reference), run red before any chapter exists.
6. Close unverified facts with sources: sync engine raw tables, iPhone notification actions and Shortcuts, Flutter 3.50 and the Phase 1 plugin set.
7. Foundations: `docs/spec/schema.sql`, `02-data-model.md`, `03-reminders-nag.md`, `corpus/nag-plan.tsv`.
8. Remaining chapters: product, capture (+ corpora), tasks and notes, Moments, insight, screens, Android, iPhone, data safety, quality, milestones, later phases, version pins.
9. `docs/spec/README.md` (index, conventions, delta against the report, the 11 review findings mapped to their resolution); update the top-level `README.md`.
10. Checker green; 6C: advisor + cold-read of the first-milestone chapters by a fresh agent (opus).

Acceptance: checker reports zero findings; schema executes; every Phase 0-1 requirement has an ID, a platform tag and an acceptance line; the cold-read returns no blocking question for milestone M1.
Rollback: `git checkout -- README.md docs/plans/` and delete `docs/spec/` and `tools/`. Nothing is committed unless the user asks.

### Spec update plan (approved 2026-11-29, evening)

Goal: remove paid AI from the spec and add rule-based adaptive behaviour (four families: reminding, capture, planning, notes) as chapter 16, with a sixth milestone M6; then run the certification step 10 never reached. Rulings: the three AGREED entries of 2026-11-29 20:50 and the plan approval that follows them.

11. Checker first, run red: require `16-adaptive.md`, prefix `ADP`, milestone M6, `corpus/adaptive.tsv` checked against `tools/adapt_rules.py`; fail on paid-AI wording.
12. AI rule: D8 withdrawn, D12 hosted sync only, LTR-011 rewritten as an optional free on-phone model, LTR-012 reworded (`01-product.md`, `14-later-phases.md`, spec `README.md`).
13. Data: `suggestions` table, `blocks` link kind, snooze choice in `item_events.to_value`, setting `adaptive_off` (`schema.sql`, `02-data-model.md`).
14. Reference functions and hand-written test rows (`tools/adapt_rules.py`, `corpus/adaptive.tsv`).
15. Chapter 16: shared rules, then reminding, capture, planning, notes (22 requirements: 2 in M2, 12 in M3, 8 in M6, after 6C round 1 moved ADP-001 to ADP-004 from M2 to M3).
16. Knock-on edits: chapters 3, 5, 7, 8, 9, 10, 12, 13, spec `README.md`, top `README.md`.
17. Checker green, one sabotage run per new check, then 6C on the whole spec (advisor + cold read of the M1 chapters). Supersedes step 10.

Acceptance: checker reports zero findings; every adaptive rule passes its rows, with at least one "no proposal" row per rule; no paid-AI wording remains; the cold read returns no blocking question for M1.
Rollback: `git checkout 6d4f3f7 -- docs/spec tools README.md` and delete `docs/spec/16-adaptive.md`, `docs/spec/corpus/adaptive.tsv`, `tools/adapt_rules.py` (6d4f3f7 is the checkpoint commit of the spec as the first session left it).

### Resume brief (updated 2026-12-21; read this first)

State on 2026-12-21: all steps are complete (17 did what step 10 had deferred). The reviewed spec is on the branch `claude/lucid-thompson-p19frw`; `origin/master` still holds the version from before the review. Read `docs/resume/README.md` too.

Verified on 2026-12-21: `python3 tools/check-spec.py` gives `RESULT: PASS (0 findings)`, 247 requirements, 23 tables, 119 quick-add rows; per milestone P0=9 M1=115 M2=30 M3=28 M4=15 M5=20 M6=8 P2=16 P3=4 P4=2 (after plain notes moved to M1 on 2026-12-22). `sabotage.py` catches 29 of 29, and the seven cases added in step 17 are missed by the checker as it was before (aad2c7e). `reminder_model.py` and `run_lifecycle.py` pass and their controls fail as they should.

What step 17 did:

- 17a. Done 2026-12-21 (d341af7): the held chapter 13 edits.
- 17b. Done 2026-11-30: the sabotage script was rebuilt from transcript `f84f518e` (lines 529, 550, 642) into `docs/resume/sabotage.py`; run against the tree it caught 20 of 20. Still to propose: moving it to `tools/`.
- 17c. Done 2026-12-21. Four readers, each followed by an agent that tried to refute it, on commit d341af7: 95 findings confirmed, none refuted, about 25 more found by the refuters.
- 17d. Done 2026-12-21. The findings were applied topic by topic (ff7b088 engine, f27f8b7 data safety, 4e2bd97 milestones, a993581 quick-add, cccc216 notes, c4a467f projects, 360c7d5 sub-tasks, 4792182 titles, c1f9e7e). A random model of the reminder rules then found two ways to ring after Done (2ce6d05). Only the changed text was read again, by fresh agents: round 2 confirmed 9 engine findings and 5 others (1da4172), round 3 confirmed 4 (2c675cb), round 4 none blocking.
- 17e. Done 2026-12-21: 6C round 2 by the advisor (nothing blocking in the spec, closing items applied), session branch sent to GitHub.

To tell the user plainly at the close (never delivered, the session died first):

- Earned quiet is narrow: only recurring tasks set to `nag` or `alarm`.
- Grouped alerts already existed (NAG-006, AND-008); ADP-015 only specifies the summary content.
- The adaptive rules add about 125 h; Phase 1 is now about 855 h (60 + 200 + 155 + 165 + 75 + 120 + 80; 5 h moved from M3 to M1 with the plain notes). Speculative.
- `ASSUMED (review)` entries above await a ruling: two of 2026-11-29 16:03, the thresholds of 21:09, and the engine and backup format entries of 2026-12-21. The user ruled on all PRODUCT entries on 2026-12-22.
- The hour figures were not re-estimated after 17d. The plain notes moved to M1 are likely more than the 5 h quoted: they also bring autosave, the notes list, note sections and rows on other screens, and limits. The reviews added work to M1 (diagnostic log, single-pass lock, stricter restore), so its 200 h is more likely low than high. Speculative.

Stance to keep (user rulings 2026-11-29): a mobile app with "maximum imagination and innovation"; in every brainstorm set one unconventional option beside the conventional one; intelligence is rule-based and on the phone, never a paid or hosted model; the app may order and group alone, anything that changes a time, a level or a task needs one tap, and every smart choice shows a "Why?" line with its numbers. Work as the specialist of each domain (Android alarms and background limits, iOS notifications, SQLite, Flutter), with every unverified fact tied to a Phase 0 experiment (SPK-001 to SPK-008).

After step 17: implementation starts with Phase 0 (the eight experiments in `docs/spec/13-milestones.md`), and only when the user says so.

## Status
<!-- progress-block v1 -->
| # | Step | Size | State | Evidence | Files |
|---|------|------|-------|----------|-------|
| 1 | Repo setup + public remote | S | done | 0946d99 | README.md, .gitignore |
| 2 | Research workflow (research → verify → synthesize) | L | done | 0946d99 | - |
| 3 | Report: Markdown + Artifact page | M | done | 0946d99 | docs/research/** |
| 4 | 6C certify, commit, push, present | S | done | - | - |
| 5 | Spec checker written and run red | S | done | - | tools/** |
| 6 | Unverified facts closed with sources | M | done | - | - |
| 7 | Spec foundations: schema, data model, reminders and nag | L | done | checker PASS, 0 findings | docs/spec/** |
| 8 | Spec chapters: product, capture, tasks and notes, Moments, insight, screens, platforms, safety, quality, milestones, later phases, pins | L | done | checker PASS: 225 requirements, 21 tables | docs/spec/** |
| 9 | Spec index + top-level README update | S | done | - | docs/spec/README.md, README.md |
| 10 | Checker green + 6C certification with cold-read | M | deferred | 6d4f3f7 | - |
| 11 | Checker extended and run red | S | done | - | tools/check-spec.py |
| 12 | AI rule: no paid AI, optional on-phone model only | S | done | - | docs/spec/01-product.md, docs/spec/14-later-phases.md, docs/spec/README.md |
| 13 | Data for adaptive rules | S | done | - | docs/spec/schema.sql, docs/spec/02-data-model.md |
| 14 | Reference functions and test rows | M | done | - | tools/adapt_rules.py, docs/spec/corpus/adaptive.tsv |
| 15 | Chapter 16: adaptive behaviour | L | done | - | docs/spec/16-adaptive.md |
| 16 | Knock-on edits and milestone M6 | M | done | - | docs/spec/** README.md |
| 17 | Checker green, sabotage runs, 6C with cold read | M | done | 6717ec3 | docs/spec/**, tools/check-spec.py, docs/resume/** |
<!-- /progress-block -->
### Blocked
### Needs input
- D1–D3, D5–D7, D9–D14 decided (see Decisions Log); D8 withdrawn and replaced by the AI rule of 2026-11-29 (no paid AI). D4 (first calendar provider) stays open for the Phase 2 spec.
- User: review the remaining ASSUMED (review) entries: minimum versions, packages and the two-store design (2026-11-29 16:03), adaptive thresholds (2026-11-29 21:09, due at the exit of M6), engine rules and backup format (2026-12-21).
- User: move the three scripts of `docs/resume/` to `tools/` and delete the rest of that folder, or keep it.
- User: register nagdone.app + GitHub org; formal EUIPO/INPI trademark check.
- User, before iPhone work starts (Phase 2): a Mac or rented macOS build time, a test iPhone, Apple Developer Program membership.
- User: the one-time certification-schedule question for this project is still owed (only matters in autonomous mode; no `certification-schedule` file exists).
### Needs research
- LTR-011: whether any phone offers a suitable on-phone model at no cost (Phase 3 spec, not before).
### Fragile
- `6223fe3` on `origin/master` holds the spec as it was before the cold read; do not build from it. The reviewed spec is on `claude/lucid-thompson-p19frw` until the developer lands it.
- Chapters 6, 7, 10, 14 and 16 had no cold read of their own; only what they share with the M1 chapters was checked. M2 to M6 rules were checked where M1 changes touch them.
### Known issues
- The reminder rules are checked by models and readers, not by running code: the models leave out zones, chains of several steps and two engines at once. The facts about Android that nobody could verify here are tied to SPK-001 to SPK-008.
- To settle before M3 to M6 are built (older gaps, found 2026-12-22): no control is named for pinning a note or giving it a reminder (UIX-008, NTE-010); whether the shortcut "New note" opens quick-add or the note screen (CAP-017); MOM-008 speaks of a due date on a note; the Inbox sort offers Schedule and Drop on notes (ADP-032); no list shows an archived note (ADP-042).
- The scope check of chapter 13 catches requirement ids only, not prose such as "the shared rules".
- Every Bash call on this machine prints `bash: command not found: php-config`; it is harmless.
