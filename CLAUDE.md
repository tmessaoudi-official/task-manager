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
- **The app saves and rings since 2026-12-27**: `nagdone.db` belongs to Dart (`app/lib/data/`), `native.db`, the alarms and the
  notifications to Kotlin (`packages/nagdone_native/`). The freeze of the lab and of the schema files is lifted, and the real app is the
  phone test. [Ruled: user 2026-12-27] A push that touches `spikes/lab/`, `spikes/toolchain.sh`, `lab.yml` or a schema file starts
  twenty emulator jobs, about 40 minutes.
- **People keep data in it now**: a change of `docs/spec/schema.sql` needs a new version and a migration (DAT-007), never an edit alone.
  `app/assets/schema_1.sql` and the copy in the plugin's assets equal the files of the spec; a test compares them.
- No force-push, no amended pushed commits, no `Co-Authored-By`. A cloud session never pushes `master`: see below.

## Checks

From the repository root. The Dart ones need `. var/toolchain/env.sh` in each shell, after `bash spikes/toolchain.sh` once; in a cloud
session after `.claude/cloud-setup.sh --wait` instead.

| What | Command |
|---|---|
| Spec, and proof of its checker and corpus | `python3 tools/check-spec.py`, `python3 docs/resume/sabotage.py .`, `python3 tools/test_promises.py` |
| Rows that the two database files take or refuse, and proof that every rule in them is watched | `python3 tools/test_schema.py` |
| Reminder rules in random order, run lifecycle | `python3 docs/resume/reminder_model.py spec`, `python3 docs/resume/run_lifecycle.py .` |
| Code rules, and proof of their checker | `python3 tools/check-code.py`, `python3 tools/test_check_code.py` (after `flutter pub get` in `app/`) |
| Dart, and proof of the domain tests | in `app/`: `flutter analyze`, `flutter test`, `dart format .`; then `python3 tools/test_domain.py`; `python3 tools/mutate_domain.py FILE` looks for errors that no test sees; after `flutter test --coverage`, `python3 tools/check-lines.py` |
| Kotlin rules (plans, what is due, zones) | in `app/android/`, after one build of the app: `./gradlew :nagdone_native:testDebugUnitTest` |

CI (`.github/workflows/ci.yml`) runs all of them, plus the recurrence cross-check, a release build and its permission list.

## Gates

Before work and before calling it done: one fresh reviewer, two for a risky change. At the end of a milestone: one panel of reviewers on a frozen commit, one for
each lens of [`.claude/rules/expertise-core.md`](.claude/rules/expertise-core.md) that the milestone touches. [Ruled: user 2026-12-23, the reviewer 2026-12-26]

## A cloud session

- **Branch**: work on the branch the harness gave you (`claude/…` or `ccr-…`), never on `master`; the developer lands it on the PC. CI runs on it when the app,
  the packages, the tools or the documents change.
- **Commits** are unsigned, in the name of the developer (`git config user.name`, `user.email`), with no trailer of any kind.
- **Flutter** is installed in the background while the environment is made (6 GB, about 8 minutes). Before the first Dart check run
  `.claude/cloud-setup.sh --wait`: it waits for that run, or starts it again if it failed or was cut off, and ends with `ok`, or with
  another word and the end of `var/cloud-setup.log`. After `cut off`, or when the command was stopped for its time limit, run it
  again; after `failed` read the log, then run it once more. Never call `spikes/toolchain.sh` directly there: only the script holds the lock. The Python checks need none of this.
- **Never hand out a package built there**: it has another signing key, so the phone takes it only after an uninstall, and that deletes the
  user's tasks. The package for the phone is built on the PC.
- **Not possible there**: the phone, and a proof of alarms or notifications. Write what waits for them in the plan and the handoff.
