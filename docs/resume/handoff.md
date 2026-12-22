# Handoff

Written 2026-12-21 at the end of plan step 17d; it replaces the handoff of 2026-11-30.

## State
The Nagdone spec (`docs/spec/`: 247 requirements, 16 chapters) is written and reviewed. These checks are green, each run from
the repository root:

- `python3 tools/check-spec.py`: PASS, 0 findings;
- `python3 docs/resume/sabotage.py .`: 29 of 29 caught;
- `python3 docs/resume/reminder_model.py spec`: 0 violations of 60,000, and its three controls go red;
- `python3 docs/resume/run_lifecycle.py`: 18 traces pass, six controls fail as they should, exit 0.

The cold read of the M1 chapters (step 17c) confirmed 95 findings; all were settled in step 17d, then the changed text was read
again until a round found nothing blocking. The plan's row 17 names the commits. The work is on the branch
`claude/lucid-thompson-p19frw`; the developer lands it on the PC.

## Next
1. The developer reviews the `ASSUMED (review)` entries of 2026-11-29 and 2026-12-21 in the plan's Decisions Log. Those marked
   PRODUCT change what a user sees; most sit in a commit of their own, so a rejected one can be reverted alone.
2. Then, and only on the developer's word: the Phase 0 experiments SPK-001 to SPK-008 (`docs/spec/13-milestones.md`).

## Context
- Stance: maximum imagination and innovation, one unconventional option in every brainstorm; no paid or hosted AI in any phase
  (ruling 2026-11-29; the checker fails on such wording).
- Any change to a reminder rule (REM, REC, TSK-002, UIX-010) goes with a run of both models. Careful readers missed two ways to
  ring after Done that the random model found.
- Agents need the expertise files (`docs/resume/expertise/`) quoted in their prompt, or the expertise gate blocks the launch.
- Commits carry no Co-Authored-By. A cloud session works on its `claude/...` branch, never `master`.
