# Nagdone

A local-first task and note app that nags until you decide. Android first (Flutter, Kotlin plugin in this repository), offline.
The spec decides what the app does: [`docs/spec/`](docs/spec/README.md). Where things stand: [`docs/resume/handoff.md`](docs/resume/handoff.md).

## Rules

- **The spec comes first.** Behaviour changes in `docs/spec/` (and its corpus) before code. Tests name the requirement they prove (`REM-002: …`).
- **Test first, then run it.** A guard also needs a planted error that turns it red (`tools/test_check_code.py`, `docs/resume/sabotage.py`).
- **A reminder rule** (REM, NAG, REC, TSK-002, UIX-010) changes together with a run of both models below.
- **What the user can see is the user's choice.** A choice made without asking is logged as `ASSUMED (review)` in the plan and listed under its "Needs input".
- **No AI service, paid or hosted, in any phase.** Phase 1 has no network permission. A new package needs a row in chapter 15 first.
- **The repository is public.** Never commit a phone report, a device name, or anything about a person.
- **Frozen from the hand-over of the rebuilt lab until its phone report is read** (handed over on 2026-12-25):
  `spikes/lab/`, `spikes/toolchain.sh`, `.github/workflows/lab.yml`, `docs/spec/schema.sql`, `docs/spec/schema-native.sql`.
  A push that touches one rebuilds the package that is being tested, about 40 minutes on twenty emulators.
- **Before that report**, only the pure rules in `app/lib/domain/` and the example app may be written: screens that keep their data in
  memory and never ring. No alarms, no database. [Ruled: user 2026-12-23]
- A cloud session works on its `claude/…` branch, never on `master`. No force-push, no amended pushed commits, no `Co-Authored-By`.

## Checks

From the repository root. The Dart ones need `bash spikes/toolchain.sh` once and `. var/toolchain/env.sh` in each shell.

| What | Command |
|---|---|
| Spec, and proof of its checker and corpus | `python3 tools/check-spec.py`, `python3 docs/resume/sabotage.py .`, `python3 tools/test_promises.py` |
| Rows that the two database files take or refuse, and proof that every rule in them is watched | `python3 tools/test_schema.py` |
| Reminder rules in random order, run lifecycle | `python3 docs/resume/reminder_model.py spec`, `python3 docs/resume/run_lifecycle.py .` |
| Code rules, and proof of their checker | `python3 tools/check-code.py`, `python3 tools/test_check_code.py` (after `flutter pub get` in `app/`) |
| Dart, and proof of the domain tests | in `app/`: `flutter analyze`, `flutter test`, `dart format .`; then `python3 tools/test_domain.py`; `python3 tools/mutate_domain.py FILE` looks for errors that no test sees; after `flutter test --coverage`, `python3 tools/check-lines.py` |

CI (`.github/workflows/ci.yml`) runs all of them, plus the recurrence cross-check, a release build and its permission list.

## Gates

Before work and before calling it done: `advisor()`. At the end of a milestone: one panel of reviewers on a frozen commit, one for
each lens of [`.claude/rules/expertise-core.md`](.claude/rules/expertise-core.md) that the milestone touches. [Ruled: user 2026-12-23]
