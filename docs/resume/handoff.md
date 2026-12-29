# Handoff

Updated 2026-12-29: ready for a cloud session, which builds step 26 (backup) first. Built until 2026-12-27: projects, tags, notes, history, Trash, order by hand and selection (step 23 of the plan).

## State
The spec (`docs/spec/`, 251 requirements) is written and reviewed, and was audited against published practice on 2026-12-23. Phase 0 is running; its plan with the status of each step is
[`phase0-experiments.plan.md`](../plans/phase0-experiments.plan.md).

- **Answered**: SPK-004 (toolchain), SPK-005 (recurrence, written directly, corpus of 142 rows) and SPK-006 (sync can adopt the
  database). Reports are in [`docs/spikes/`](../spikes); what they change is already in the chapters.
- **The app (`app/`, plan row 19)** saves and rings since 2026-12-27: `nagdone.db` in `app/lib/data/app_database.dart`, the contract in
  `app/lib/domain/ports.dart`, the link in `Session.refresh()` (read what was pressed, apply it, save, hand over the plans), and native
  code in `packages/nagdone_native/`: `Plan.kt` (rules), `NativeStore.kt`, `Reminders.kt` (alarms, notifications), `Receivers.kt`.
  `Session` without storage and phone is still the example with a test clock, which the older screen tests use.
  Since then, steps 20 to 23: history of each task, Drop, Delete forever and the purge, projects and tags as rows of their own, every field of a
  task, notes, order by hand, a selection of several rows. They are in **version 0.3.0**, which ran on an emulator (Android 17) on 2026-12-27 as an
  update over 0.2.0. Since 2026-12-29 it is on the user's phone **with real tasks in it**, and there is no backup yet.
  What the app does not do yet is in two entries under "Known issues" of the plan: "M1 by requirement" and "First real version".
- **Dropped on 2026-12-27**: the phone test with `spikes/lab`. SPK-001 (exact alarms) and SPK-002 (buttons without
  Flutter) are answered by using the app; SPK-003 (Bluetooth), 007 (background backup) and 008 (widget) in the milestones that need them. The lab stays as tested code to borrow from.
- **Lab, version 0.2.0**: rebuilt on 2026-12-23 so that no test passes without its condition (ruling "Rebuild first"). What it still
  cannot show is listed under "Known issues" of the plan.

Checks, each from the repository root: `python3 tools/check-spec.py`; `python3 docs/resume/sabotage.py .`;
`python3 docs/resume/reminder_model.py spec`; `python3 docs/resume/run_lifecycle.py .`; `python3 tools/check-code.py` and
`python3 tools/test_check_code.py` (after `flutter pub get` in `app/`); in `app/`, `flutter analyze` and `flutter test`;
`python3 tools/test_schema.py`; `python3 tools/test_domain.py` (some minutes, on a quiet machine) and `python3 tools/test_promises.py`; after `flutter test --coverage`, `python3 tools/check-lines.py`.

## Next
1. Anything the user reports about the real app on their phone goes before the steps below, with the page "When reminders came". Never commit a report or a device name.
2. Before the next package: a new version number, then an emulator run that installs it over the one before with data and a waiting reminder, restarts while a
   reminder is snoozed, presses Done with the app open, and changes the zone with the app closed. One notification was once missing from the shade
   with the app alive; it was never seen again.
3. Of the open steps of the plan, 26 (backup file, export, restore) comes first [Ruled: user 2026-12-29], then 24 (hide titles, log, self-test) and 25 (work with
   the app closed). The password rule is settled (SAF-006); name the free word lists and their licence to the user before using them.
4. The user confirms or changes the picks marked `ASSUMED (review)` ("Needs input" of the Phase 0 plan).
On a busy machine the speed test CAP-013 and `tools/test_domain.py` can fail for want of time: run them alone.

## Context
- Toolchain: `bash spikes/toolchain.sh`, then `. var/toolchain/env.sh`; in a cloud session `.claude/cloud-setup.sh --wait` instead of the first (see `CLAUDE.md`). There Maven Central answers 429 at times, so a
  release build may fail there (on 2026-12-23 it worked); CI builds it too.
- A push that touches `spikes/lab/**`, `spikes/toolchain.sh`, `lab.yml` or the schema files starts twenty emulator jobs (about 40
  minutes) and cancels a run in progress.
- Stance: maximum imagination and innovation, one unconventional option in every brainstorm; no paid or hosted AI in any phase
  (ruling 2026-11-29; the checker fails on such wording).
- Any change to a reminder rule (REM, REC, TSK-002, UIX-010) goes with a run of both models.
- Lenses, sources and evidence for reviewers: `.claude/rules/expertise-core.md`; name it in an agent's prompt, or the expertise gate
  blocks the launch.
- Commits carry no Co-Authored-By. A cloud session works on its `claude/...` or `ccr-...` branch, never `master`.
