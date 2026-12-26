# Handoff

Updated 2026-12-26, in Phase 0.

## State
The spec (`docs/spec/`, 251 requirements) is written and reviewed, and was audited against published practice on 2026-12-23. Phase 0 is running; its plan with the status of each step is
[`phase0-experiments.plan.md`](../plans/phase0-experiments.plan.md).

- **Answered**: SPK-004 (toolchain), SPK-005 (recurrence, written directly, corpus of 142 rows) and SPK-006 (sync can adopt the
  database). Reports are in [`docs/spikes/`](../spikes); what they change is already in the chapters.
- **Waiting for a real phone**: SPK-001, 002, 003, 007 and 008. The app `spikes/lab` measures them and
  [`phone-guide.md`](../spikes/phone-guide.md) says how. Emulators only show that the lab works. They answer none of the five.
  `python3 spikes/lab/tool/test_drive.py` plays the emulator driver on a pretended phone: run it before a push that touches the driver.
- **Skeleton**: `app/`, `packages/nagdone_native/`, `tools/check-code.py`, workflow `ci.yml`. Before the phone results are read,
  only the pure rules in `app/lib/domain/` are written (ruling 2026-12-23): quick-add, the reminder chain, what a pass does to
  the runs and how they end, presses made while the app was closed, zones and days, sort keys, Today and Upcoming with the days
  of Reschedule, sub-tasks, what an edit or an undo does to reminders, the banner and the self-test, pasted lines, names, and the settings.
  `whole_life_test.dart` plays all reminder rules together.
- **Lab, version 0.2.0**: rebuilt on 2026-12-23 so that no test passes without its condition (ruling "Rebuild first"). What it still
  cannot show is listed under "Known issues" of the plan.

Checks, each from the repository root: `python3 tools/check-spec.py`; `python3 docs/resume/sabotage.py .`;
`python3 docs/resume/reminder_model.py spec`; `python3 docs/resume/run_lifecycle.py .`; `python3 tools/check-code.py` and
`python3 tools/test_check_code.py` (after `flutter pub get` in `app/`); in `app/`, `flutter analyze` and `flutter test`;
`python3 tools/test_schema.py`; `python3 tools/test_domain.py` (some minutes, on a quiet machine) and `python3 tools/test_promises.py`; after `flutter test --coverage`, `python3 tools/check-lines.py`.

## Next
0. The lab package to test is the artifact `lab` of run 51666432561 (commit 7383759, version 0.2.0, kept until 2027-03-24): twenty
   emulator jobs green, one of them at the second try (Known issues of the plan). SHA-256 of `app-release.apk`:
   `e69e08da8241c28c533e9609e75e5e6c7cbb3823043f8073a3f20c03b60316fa`.
   It is handed over since 2026-12-25, so the files named in `CLAUDE.md` are frozen. Do not use an older package.
   The example app (`app/`, plan row 16) is a second package and can be tried at any time: it keeps nothing and never rings.
   Build it with `flutter build apk --release --target-platform android-arm64`. What the user says about it comes first. Plan row 17 (the findings of the reviewers) is done.
   Since then: `tools/test_schema.py` watches the rules of both database files, and quick-add was searched for errors that no test sees. Two of its readings wait for the user
   ("croissants du matin", and a range of more than two months that has begun): see "Needs input" of the plan.
   Chapters 6, 7, 10, 14 and 16 were read twice on 2026-12-26, the second time by a reader who did not write them (`cold-read-findings.md`). What is a mistake is corrected; what the user would see was asked in nine questions, answered on 2026-12-26 and written into the chapters (plan row 18). One answer changed a rule of M1: a snooze pressed within the first hour gives a new hour (NAG-013). It is written and tested in `app/lib/domain/`, but `reminder_runs` has no column for it yet: **add one before the first step of M1's database** (Known issues of the plan). Steps 9 and 16 wait for the user; nothing else in Phase 0 is open.
   On a busy machine the speed test CAP-013 and `tools/test_domain.py` can fail for want of time: run them alone.
1. The user runs the lab on the reference phone and sends the report. Never commit the report: the repository is public.
   Read it with `dart run tool/read_report.dart <file>` in `spikes/lab`.
2. Write SPK-001, 002, 003, 007 and 008 from it, apply a fallback where an acceptance fails, then close Phase 0 and start M1.
3. The user confirms or changes the picks marked `ASSUMED (review)`: those of 2026-12-22, 2026-12-23, 2026-12-25 and 2026-12-26 under "Needs input" of the Phase 0 plan;
   in the exploration plan the technical picks and thresholds of 2026-11-29, the engine rules and the backup format of
   2026-12-21 (the backup format before M1).

## Context
- Toolchain: `bash spikes/toolchain.sh`, then `. var/toolchain/env.sh`. In a cloud session Maven Central answers 429 at times, so a
  release build may fail there (on 2026-12-23 it worked); CI builds it too.
- A push that touches `spikes/lab/**`, `spikes/toolchain.sh`, `lab.yml` or the schema files starts twenty emulator jobs (about 40
  minutes) and cancels a run in progress.
- Stance: maximum imagination and innovation, one unconventional option in every brainstorm; no paid or hosted AI in any phase
  (ruling 2026-11-29; the checker fails on such wording).
- Any change to a reminder rule (REM, REC, TSK-002, UIX-010) goes with a run of both models.
- Lenses, sources and evidence for reviewers: `.claude/rules/expertise-core.md`; name it in an agent's prompt, or the expertise gate
  blocks the launch.
- Commits carry no Co-Authored-By. A cloud session works on its `claude/...` branch, never `master`.
