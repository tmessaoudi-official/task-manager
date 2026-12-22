# Resume kit

The files a fresh session (on the developer's PC or in a claude.ai cloud session) needs to continue after step 17 of
`docs/plans/task-manager-exploration.plan.md`. Before 2026-11-30 they existed only on the developer's PC, under `~/.claude/`
and in a dead session's transcript; a cloud session cannot read either. Read the plan's "Resume brief" first, then this.

| File | What it is | Where it came from |
|---|---|---|
| `handoff.md` | The session handoff (state, next steps, context), updated to the state after the 2026-11-30 push | the 2026-11-30 session-start banner (the PC file `~/.claude/projects/-stack-projects-personal-task-manager/memory/sessions/handoff.md` was empty by then) |
| `sabotage.py` | 29 mutations of the spec, plus a check that `--list` agrees with the counts; each must make `tools/check-spec.py` fail for its stated reason. Run: `python3 docs/resume/sabotage.py "$(git rev-parse --show-toplevel)"`. Expected: `sabotage result: 29 of 29 caught`, exit 0 | rebuilt from transcript `f84f518e` lines 529 (creation), 550 (case 19) and 642 (`shown=` became `later=`); lines 552 and 654 were retries that never ran |
| `reminder_model.py` | A random model of the pass, Done and Snooze rules of chapter 3 for one-step reminders: 60,000 runs in about 10 seconds. `spec` must report 0 violations; `old_done`, `insert_anyway` and `no_ahead_rule` each drop one rule and must report some. Exit 0 when that holds | written 2026-12-21 during step 17d |
| `run_lifecycle.py` | Eighteen traces of REM-003 (edit, delete, reopen, undo, recurring) on the real `docs/spec/schema.sql`, with six controls that use a dropped rule. Exit 0 when all hold | written 2026-12-21 during step 17d |
| `cold-read-prompt.md` | The prompt of the M1 cold-read agent (step 17c), as it was found. Substitute the two paths listed in the file before launching it | transcript `f84f518e` line 617 |
| `cold-read-findings.md` | How the 95 findings of the cold read were settled, with the reason where readers disagreed. Row 1 was replaced during step 17d by the rule now in REM-003 | written 2026-12-21 |
| `expertise/index.md`, `expertise/practices.md` | The project's expertise files. The expertise gate blocks an agent launch unless they are quoted in its prompt | `~/.claude/projects/-stack-projects-personal-task-manager/expertise/` |

## In a cloud session

- Work on the branch the harness gave you (`claude/...` or `ccr-...`), never `master`; the developer lands it on the PC.
- The gates need only `python3` with its standard library (`sqlite3` included): `python3 tools/check-spec.py`, then the
  sabotage script and the two models above.
- This repository has no `CLAUDE.md`. The binding rules are in the plan file (Decisions Log, Resume brief "Stance to keep").

## When step 17 is done

Move `sabotage.py`, `reminder_model.py` and `run_lifecycle.py` to `tools/` (the plan proposes it) and delete the rest of this folder, or keep it until the user rules.
