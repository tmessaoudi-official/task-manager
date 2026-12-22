# Handoff

Written 2026-12-21 and updated 2026-12-22, after the author ruled on the choices of the review.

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
1. The choices of 2026-12-21 that a user can see are ruled (2026-12-22): eleven confirmed, one changed (plain notes in M1). Still
   `ASSUMED (review)` in the plan: the technical picks and the adaptive thresholds of 2026-11-29, the engine rules and the backup
   format of 2026-12-21.
2. Then, and only on the developer's word: the Phase 0 experiments SPK-001 to SPK-008 (`docs/spec/13-milestones.md`).

## Context
- Stance: maximum imagination and innovation, one unconventional option in every brainstorm; no paid or hosted AI in any phase
  (ruling 2026-11-29; the checker fails on such wording).
- Any change to a reminder rule (REM, REC, TSK-002, UIX-010) goes with a run of both models. Careful readers missed two ways to
  ring after Done that the random model found.
- Agents need the expertise files (`docs/resume/expertise/`) quoted in their prompt, or the expertise gate blocks the launch.
- Commits carry no Co-Authored-By. A cloud session works on its `claude/...` branch, never `master`.
