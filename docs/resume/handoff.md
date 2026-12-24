# Handoff

Updated 2026-12-23, in Phase 0.

## State
The spec (`docs/spec/`, 249 requirements) is written and reviewed, and was audited against published practice on 2026-12-23. Phase 0 is running; its plan with the status of each step is
[`phase0-experiments.plan.md`](../plans/phase0-experiments.plan.md).

- **Answered**: SPK-004 (toolchain), SPK-005 (recurrence, written directly, corpus of 142 rows) and SPK-006 (sync can adopt the
  database). Reports are in [`docs/spikes/`](../spikes); what they change is already in the chapters.
- **Waiting for a real phone**: SPK-001, 002, 003, 007 and 008. The app `spikes/lab` measures them and
  [`phone-guide.md`](../spikes/phone-guide.md) says how. Emulators only show that the lab works. They answer none of the five.
- **Skeleton**: `app/`, `packages/nagdone_native/`, `tools/check-code.py`, workflow `ci.yml`. Before the phone results are read,
  only the pure rules in `app/lib/domain/` are written (ruling 2026-12-23): quick-add, the reminder chain, zones and days,
  sort keys so far.
- **Known limits of the lab**: the audit found tests that can pass without their condition. They are listed under "Known issues" of
  the plan; the lab is frozen until the user decides.

Checks, each from the repository root: `python3 tools/check-spec.py`; `python3 docs/resume/sabotage.py .`;
`python3 docs/resume/reminder_model.py spec`; `python3 docs/resume/run_lifecycle.py .`; `python3 tools/check-code.py` and
`python3 tools/test_check_code.py` (after `flutter pub get` in `app/`); in `app/`, `flutter analyze` and `flutter test`;
`python3 tools/test_domain.py`.

## Next
0. The lab package to test is the artifact `lab` of workflow run 50948079544 (all six emulator jobs green, kept until
   2027-03-22; the run names commit `f10645c`, whose files are those of `a3aae0b`). The lab has not changed since.
1. The user runs the lab on the reference phone and sends the report. Never commit the report: the repository is public.
   Read it with `dart run tool/read_report.dart <file>` in `spikes/lab`.
2. Write SPK-001, 002, 003, 007 and 008 from it, apply a fallback where an acceptance fails, then close Phase 0 and start M1.
3. The user confirms or changes the picks marked `ASSUMED (review)`: those of 2026-12-22 and 2026-12-23 under "Needs input" of the Phase 0 plan;
   in the exploration plan the technical picks and thresholds of 2026-11-29, the engine rules and the backup format of
   2026-12-21 (the backup format before M1).

## Context
- Toolchain: `bash spikes/toolchain.sh`, then `. var/toolchain/env.sh`. In a cloud session Maven Central answers 429 at times, so a
  release build may fail there; CI builds it.
- A push that touches `spikes/lab/**`, `spikes/toolchain.sh`, `lab.yml` or the schema files starts six emulator jobs (about 30
  minutes) and cancels a run in progress.
- Stance: maximum imagination and innovation, one unconventional option in every brainstorm; no paid or hosted AI in any phase
  (ruling 2026-11-29; the checker fails on such wording).
- Any change to a reminder rule (REM, REC, TSK-002, UIX-010) goes with a run of both models.
- Lenses, sources and evidence for reviewers: `.claude/rules/expertise-core.md`; name it in an agent's prompt, or the expertise gate
  blocks the launch.
- Commits carry no Co-Authored-By. A cloud session works on its `claude/...` branch, never `master`.
