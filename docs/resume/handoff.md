# Handoff

Copied 2026-11-30 from the PC-only handoff and updated to the state after that day's push. The PC copy
(`~/.claude/projects/-stack-projects-personal-task-manager/memory/sessions/handoff.md`) was empty after that day's session
start, so this file is now the reference.

## State
The Nagdone spec (`docs/spec/`: 247 requirements, 16 chapters) is written, and `python3 tools/check-spec.py` passes (PASS, 0
findings). `python3 docs/resume/sabotage.py <repo-root>` catches 20 of 20 mutations. Both were verified on 2026-11-30.
Session `f84f518e` died on the usage limit inside plan step 17 (gate 6C). Advisor round 1 had been applied, the cold read
returned nothing, and round 2 never ran. All spec work is committed and pushed to `origin/master` as an **uncertified
checkpoint**. See `git log` for the "uncertified checkpoint" commit.

## Next
1. Read `docs/plans/task-manager-exploration.plan.md`, section "Resume brief", and do steps 17a to 17e in order:
   - 17a: the held chapter 13 edits;
   - 17b: done, the sabotage script is in `docs/resume/sabotage.py`;
   - 17c: the cold read, with the prompt in `docs/resume/cold-read-prompt.md`;
   - 17d: advisor round 2;
   - 17e: closing, then the commit question.
2. Deliver the four "to tell the user" points listed there, and get rulings on the three `ASSUMED (review)` entries.
3. Only then, and only on the user's word: Phase 0 experiments SPK-001 to SPK-008.

## Context
- On 2026-11-30 the user said "no more implementation" for that session and asked for an Opus handoff, so the next session
  resumes at step 17. Keep "maximum imagination and innovation" and one unconventional option in every brainstorm.
- No paid or hosted AI in any phase (ruling 2026-11-29). The checker fails on such wording.
- Agents need the expertise files (`docs/resume/expertise/`) quoted in their prompt, or the expertise gate blocks the launch.
- Commits carry no Co-Authored-By. A cloud session works on its `claude/...` branch, never `master`.
