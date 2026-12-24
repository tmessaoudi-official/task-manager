# Nagdone specification

This is the implementation spec for Nagdone: a phone app for tasks and notes whose reminders persist until the user decides. It covers Phase 0 and Phase 1 in full and Phases 2 to 4 at interface level. It was written on 2026-11-29 from the research report [`../research/exploration.md`](../research/exploration.md) and the rulings recorded in [`../plans/task-manager-exploration.plan.md`](../plans/task-manager-exploration.plan.md). Where the spec and the report disagree, the spec wins.

## Chapters

| # | Chapter | What it settles |
|---|---|---|
| 1 | [Product](01-product.md) | What the app is, principles, scope, the decisions it rests on |
| 2 | [Data model](02-data-model.md) | The two database files, every table, settings |
| — | [`schema.sql`](schema.sql), [`schema-native.sql`](schema-native.sql) | The executable definitions |
| 3 | [Reminders and the nag engine](03-reminders-nag.md) | How a reminder is computed, armed, fired, answered and scored |
| 4 | [Capture](04-capture.md) | The quick-add grammar in English and French; capture from outside the app |
| 5 | [Tasks, notes and recurrence](05-tasks-notes.md) | Task and note behaviour, commitment detection, repeating tasks |
| 6 | [Moments](06-moments.md) | Reminders tied to a Bluetooth device connecting or disconnecting |
| 7 | [Insight](07-insight.md) | The promise ledger, estimates, capacity, forecast, shutdown review, with formulas |
| 8 | [Screens](08-screens.md) | Navigation, each screen's content, onboarding, accessibility |
| 9 | [Android](09-android.md) | App structure, the Dart–Kotlin contract, channels, widget, background work |
| 10 | [iPhone](10-iphone.md) | How each capability maps to iPhone, the build chain, open questions |
| 11 | [Data safety](11-data-safety.md) | Export format, automatic backup, restore, privacy |
| 12 | [Quality](12-quality.md) | Tests, budgets, checks, definition of done |
| 13 | [Milestones](13-milestones.md) | Phase 0 experiments and milestones M1 to M6 with exit criteria |
| 14 | [Later phases](14-later-phases.md) | Phases 2 to 4 at interface level |
| 15 | [Version pins](15-pins.md) | Every version number, with its source |
| 16 | [Adaptive behaviour](16-adaptive.md) | The rules by which the app adjusts to its user, and what each may do by itself |
| — | `corpus/` | Test data that defines expected behaviour: `quick-add.tsv`, `commitments.tsv`, `nag-plan.tsv`, `outcomes.tsv`, `adaptive.tsv`, `recurrence.tsv` |

Suggested reading order for a developer starting M1: 1, 2, 3, then 4 and 5 (tasks, and the notes requirements tagged M1), 8, 9, 12, 13. Chapter 16 is not needed before M2.

## How to read a requirement

```
**REM-010** · M1 · differs — Statement of what must be true.
- Accept: how to demonstrate it.
- iPhone: mechanism, limit and fallback on iPhone, with an evidence grade.
```

- **ID**: a prefix and a number, stable for the life of the spec. Prefixes: PRD product, DAT data, REM reminders, NAG nag engine, CAP capture, TSK tasks, NTE notes, REC recurrence, MOM Moments, INS insight, UIX screens, AND Android, IOS iPhone, SAF data safety, QLT quality, SPK Phase 0 experiments, LTR later phases, ADP adaptive rules.
- **Milestone**: P0, M1 to M6 (Phase 1), P2, P3, P4. A requirement belongs to the milestone in which it must first be true.
- **Platform**: `both` (identical behaviour), `differs` (same outcome, different mechanism; the iPhone line says how), `android` (Android-only; the iPhone line says what replaces it or that nothing does).
- **Accept**: the test or observation that proves the requirement. Without it the requirement is not done (QLT-012). A line that also covers something a later milestone adds is run for the parts that exist when its own milestone is closed, and run again in full when the rest ships.
- **Evidence grades** on factual claims: *Verified* (read from the cited source on the date given), *Inferred* (follows from verified facts), *Unverified* (a checkable fact that was not checked; always tied to an experiment that will check it), *Speculative* (a design judgment, not a fact).

Statements use plain present tense and are all binding. Numbers are exact unless marked otherwise.

## Checking the spec

```
python3 tools/check-spec.py            # structure, cross-references, schemas, corpora
python3 tools/check-spec.py --list M1  # the requirements of one milestone
```

The checker verifies that every requirement has the form above, that every ID referenced exists, that no placeholder wording remains, that links resolve, that both schema files execute and keep their rules (text ids, deferrable foreign keys, one owner per file), that every table and column named in a chapter exists, that the corpora are well formed, that `nag-plan.tsv` matches the reference implementation `tools/nag_plan.py`, `outcomes.tsv` matches `tools/promises.py` and `adaptive.tsv` matches `tools/adapt_rules.py`, and that no chapter plans a paid AI service (ruling R8). It checks form, not sense: it cannot tell whether a requirement is right.

## Glossary

| Term | Meaning |
|---|---|
| Item | A task or a note. |
| Reminder | A rule for when to alert about an item. |
| Run | One occurrence of a reminder playing out; at most one for each due is also a promise in the ledger (NAG-018). |
| Chain, step, fire | The ordered alerts of a run; one position in it; one alert actually posted. |
| Level | How hard a run insists: whisper, nudge, nag, alarm. |
| Pass | A full recomputation of what should be armed. |
| Drain | Applying to the app database what native code recorded while Dart was not running. |
| App database | `nagdone.db`, all user data, opened by Dart only. |
| Native store | `native.db`, scheduler state and pending actions, opened by native code only. |
| Moment | A real-world cue the phone can observe; in Phase 1, a Bluetooth device connecting or disconnecting. |
| Ledger | The record of runs and their outcomes: kept, late, broken, moved, released. |
| Logical day | A day that starts at the `day_start` setting, which is midnight until the user says otherwise. |
| Adaptive rule | A fixed rule that adjusts what the app shows or proposes, computed on the phone from the user's own history (chapter 16). |
| Reference phone | The author's daily Android phone, fixed in Phase 0 (QLT-001). |

## What changed against the research report

| Topic | Report | This spec | Why |
|---|---|---|---|
| First platform | Ubuntu desktop and Android together | Android phone only in Phase 1; desktop in Phase 2 | Ruling R1 |
| iPhone | A port in Phase 4 | Specified now, built first in Phase 2 | Ruling R5 |
| Sync | In Phase 1 | Phase 2; Phase 1 schema is sync-ready and backed up locally | Rulings R1 and R6 |
| Notes | Absent | Light first-class notes with commitment detection | Rulings R2 and R4 |
| Nag-until-done | Phase 2 feature | The core of Phase 1 (M2) | Ruling R4; it is the product's name |
| Insight | AI features in Phase 3 | Rule-based insight (M5) and adaptive rules (chapter 16) in Phase 1; no paid AI service in any phase | Rulings R3, R8, R9 |
| Moments | Location and activity cues, later | Bluetooth cues in Phase 1 (M4) | Ruling R4 |
| Reminder storage | A UTC fire time on the reminder | Wall-clock rule on the reminder, instant on the run | Removes a contradiction in the report |
| Native access to data | Kotlin engine reading the task database | Two files, one owner each | SQLite corruption risk with two library copies (DAT-006) |
| Phase 1 size | One block of 540 hours | Phase 0 plus six milestones | Each ends in daily use |
| Network | Needed for sync | No network permission at all in Phase 1 | PRD-001 |

## Review findings and where each is resolved

The review of 2026-11-29 found eleven gaps between the report and an implementable spec.

| # | Finding | Resolved in |
|---|---|---|
| 1 | Notes were missing from the design | Chapter 5, section 5.2; `items` table |
| 2 | No insight before Phase 3 | Chapter 7 |
| 3 | Behaviour was described, not specified; no acceptance criteria | Every requirement has an Accept line, enforced by the checker |
| 4 | The data model was a sketch | `schema.sql`, `schema-native.sql`, chapter 2 |
| 5 | A stored UTC fire time contradicted the wall-clock rule | DAT-004, REM-002 |
| 6 | The quick-add grammar was one example | Chapter 4 and `corpus/quick-add.tsv` |
| 7 | Reminder engine numbers were placeholders; no quiet hours | NAG-003, NAG-004, `corpus/nag-plan.tsv` |
| 8 | Sync had no contract | Moved to Phase 2 with a stated interface (LTR-007) and an experiment (SPK-006) |
| 9 | Internal inconsistencies about export and phases | SAF-001 to SAF-008; chapter 13 |
| 10 | The old working name was used throughout the report | The spec uses Nagdone only; the report stays as the historical record (D11) |
| 11 | Phase 1 was one undivided block | Chapter 13 |

## Open items

- Decision D4 (first calendar provider) is open until the Phase 2 spec (LTR-010).
- Ruling R7 (nag chain defaults) is confirmed or adjusted at the end of M2.
- Every claim graded Unverified is listed with the experiment that settles it: SPK-001 to SPK-008 for Phase 1, LTR-002 to LTR-006 for iPhone.
- Picks made while writing that were not ruled on by the author are logged as "ASSUMED (review)" in the plan's decisions log: minimum Android version, state and navigation packages, the two-store design, minimum iOS version, the default level of Moment reminders, and the backup file format. The choices of the reviews of 2026-12-21 that a user can see were put to the author on 2026-12-22: all were confirmed except one, and plain notes moved from M3 to M1.
- The thresholds of the adaptive rules (chapter 16) are first values, logged the same way, and are confirmed or changed at the exit of M6.
- Whether any phone offers a suitable on-phone model at no cost has not been researched (LTR-011).
