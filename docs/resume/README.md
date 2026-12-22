# Resume kit

The files a fresh session (on the developer's PC or in a claude.ai cloud session) needs to resume step 17 of
`docs/plans/task-manager-exploration.plan.md`. Before 2026-11-30 they existed only on the developer's PC, under `~/.claude/`
and in a dead session's transcript; a cloud session cannot read either. Read the plan's "Resume brief" first, then this.

| File | What it is | Where it came from |
|---|---|---|
| `handoff.md` | The session handoff (state, next steps, context), updated to the state after the 2026-11-30 push | the 2026-11-30 session-start banner (the PC file `~/.claude/projects/-stack-projects-personal-task-manager/memory/sessions/handoff.md` was empty by then) |
| `sabotage.py` | 21 mutations of the spec, plus a check that `--list` agrees with the counts; each must make `tools/check-spec.py` fail for its stated reason. Run: `python3 docs/resume/sabotage.py "$(git rev-parse --show-toplevel)"`. Expected: `sabotage result: 21 of 21 caught`, exit 0 | rebuilt from transcript `f84f518e` lines 529 (creation), 550 (case 19) and 642 (`shown=` became `later=`); lines 552 and 654 were retries that never ran |
| `cold-read-prompt.md` | The prompt of the M1 cold-read agent (step 17c), as it was found. Substitute the two paths listed in the file before launching it | transcript `f84f518e` line 617 |
| `expertise/index.md`, `expertise/practices.md` | The project's expertise files. The expertise gate blocks an agent launch unless they are quoted in its prompt | `~/.claude/projects/-stack-projects-personal-task-manager/expertise/` |

## In a cloud session

- Work on the branch the harness gave you (`claude/...` or `ccr-...`), never `master`; the developer lands it on the PC.
- The gates need only `python3` with its standard library (`sqlite3` included): `python3 tools/check-spec.py`, then the
  sabotage script above.
- This repository has no `CLAUDE.md`. The binding rules are in the plan file (Decisions Log, Resume brief "Stance to keep").

## When step 17 is done

Move `sabotage.py` to `tools/` (the plan proposes it) and delete this folder, or keep it until the user rules.
