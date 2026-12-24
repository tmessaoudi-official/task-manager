# Cold-read prompt (recovered from session f84f518e, transcript line 617)

Launched as: Agent, subagent_type general-purpose, model opus, name cold-read-m1.

Before reusing it, substitute these two paths, which exist only on the developer's PC:

- `/stack/projects/personal/task-manager` → the repository root of the current session (`git rev-parse --show-toplevel`).
- the report path `/tmp/claude-1000/...f84f518e.../scratchpad/cold-read-m1.md` → a file in the current session's scratchpad.

The expertise excerpt it quotes was in `docs/resume/expertise/practices.md` (removed on 2026-12-23, see `.claude/rules/expertise-core.md`). The first attempt (2026-11-29) read every chapter and
then died at the usage limit without returning a finding; nothing from it survives.

````text
You are an agent doing a read-only review. The phase gates, size question, advisor() and closing questions of the global CLAUDE.md do not apply to you: do the task and return. Do not edit, create or delete any file in the repository. Do not commit.

## Project practices (from ~/.claude/projects/-stack-projects-personal-task-manager/expertise/practices.md, read 2026-11-29)
- Floor rule: the project's good practices are the floor; anti-patterns are flagged and never copied. When a better way is large or costly, ask first, never do it automatically. A security finding is reported at once.
- Tool-found, do not repeat: (1) "tracked-dump-file": docs/spec/schema.sql and docs/spec/schema-native.sql are flagged by pattern as possible database dumps. They are schema definitions (CREATE statements only, no data), read in full by the parent session, so this is a false positive; do not treat them as data dumps. (2) the end-of-life snapshot is 57 days old; do not rely on it for "not end-of-life" claims. Neither affects this review.
- Never open .env files, key files or dump contents.

## Task
Cold-read the implementation spec of a phone app called Nagdone, as the developer who will start building its first milestone (M1) tomorrow with no access to the authors. Repository: /stack/projects/personal/task-manager. The spec is in docs/spec/.

Goal: find every place where you could NOT build M1 without asking someone a question, and every place where two parts of the spec contradict each other in a way that affects M1.

## What to read (in this order)
1. docs/spec/README.md (conventions: requirement form, milestones, evidence grades, glossary)
2. docs/spec/01-product.md
3. docs/spec/02-data-model.md, docs/spec/schema.sql, docs/spec/schema-native.sql
4. docs/spec/03-reminders-nag.md
5. docs/spec/04-capture.md and docs/spec/05-tasks-notes.md (only the requirements tagged M1; skip notes and recurrence unless an M1 requirement depends on them)
6. docs/spec/08-screens.md, docs/spec/09-android.md, docs/spec/12-quality.md, docs/spec/13-milestones.md
7. docs/spec/11-data-safety.md, M1 requirements only (export and restore are in M1)

`python3 tools/check-spec.py --list M1` prints the 110 requirements tagged M1; use it as your checklist. `python3 tools/check-spec.py` already passes (structure, cross-references, schema executes, test rows match reference functions), so do not spend time on form. It checks form, not sense; sense is your job.

Read the chapters themselves. Files are 50 to 170 lines each; read them whole.

## Context you need
- A requirement belongs to the milestone in its tag. Text such as "from M2" or "from M3" inside an M1 requirement describes later behaviour and is not M1 work.
- The spec was extended today with a chapter 16 (adaptive rules, milestones M2, M3 and M6). You do not need to review chapter 16. But today's change also touched M1-relevant text, so check these with extra care for consistency with the rest: REM-005, REM-007, REM-009, REM-011 in 03-reminders-nag.md; the new `suggestions` table, the `reminders.once` column and the `blocks` link kind in schema.sql; DAT-005 and DAT-010 in 02-data-model.md. Question to answer for each: does an M1 developer know what to do with it in M1 (for example, must the M1 schema already contain the tables and columns that only later milestones use, and does the spec say so)?
- Claims graded [Unverified] that are tied to a Phase 0 experiment (SPK-001 to SPK-008) are known open points, not findings, unless the experiment does not actually cover the claim.

## What counts as a finding
- BLOCKING: an M1 developer cannot proceed without an answer (missing definition, undefined behaviour in a normal case, two requirements that cannot both hold, an acceptance line that cannot be tested as written, a column or channel call used but not defined).
- SHOULD-FIX: ambiguous or inconsistent, but a careful developer would probably guess right.
- Do not report style, wording preferences, or ideas for new features.

For each finding give: severity, file:line, the requirement ID(s), a one-sentence statement of the problem, and the exact text that shows it (quote at most two lines). Verify each finding by re-reading the lines before reporting it; say [Verified: read file:line] or, if you could not confirm, [Inferred]. If you find nothing blocking, say so plainly.

## Output
Write the full report to /tmp/claude-1000/-stack-projects-personal-task-manager/f84f518e-4752-49f0-877d-cb8ab2c60c70/scratchpad/cold-read-m1.md (create the directory if needed). Rank findings most severe first, at most 20.
Return to me only: the count of BLOCKING and SHOULD-FIX findings, a one-line title for each BLOCKING finding with its file:line, and the report path. Keep the returned text under 2 KB.
````
