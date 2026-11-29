# task-manager exploration Plan

## Decisions Log
- [2026-11-01 22:10] AGREED: Task is Large, research/design only — deliverable is a report (artifact page + Markdown copy), no app code.
- [2026-11-01 22:10] AGREED: Audience is "me first, product later" — must integrate deeply with daily life (phone, PC, calendar, home-screen widgets, OS reminders/notifications).
- [2026-11-01 22:10] AGREED: Deliverable is a rich Artifact page plus a Markdown copy in this repo.
- [2026-11-01 22:20] AGREED: Phone strategy — cross-platform codebase, Android first; iOS kept ready for a later phase (user uses Android daily).
- [2026-11-01 22:20] AGREED: Calendar integration targets Google Calendar, Outlook/Microsoft 365, Apple/iCloud and Nextcloud/CalDAV, plus phone and desktop notifications.
- [2026-11-01 22:20] AGREED: Desktop strategy — cross-platform native desktop app, Ubuntu (GNOME/Wayland) first; Windows/macOS later from the same code.
- [2026-11-01 22:25] AGREED: Framework — user leans Flutter, but research decides neutrally among Flutter / KMP+Compose / RN-Expo / Tauri 2 and presents the decision with reasons for the user to validate or change.
- [2026-11-01 22:25] AGREED: Certification tier — advisor() at 3C/6C gates.
- [2026-11-01 22:25] AGREED: This directory is its own git repo (master), local identity Takieddine MESSAOUDI <takieddine.messaoudi.official@gmail.com>, signing key 0C537690706EB7F5, commit+tag gpgsign on.
- [2026-11-01 22:25] AGREED: Remote is a PUBLIC GitHub repo tmessaoudi-official/task-manager (free unlimited CI), SSH, plain push of master.
- [2026-11-01 23:17] AGREED: D1 framework validated by user: Flutter 3.47.9 + in-repo Kotlin Android module (KMP runner-up not pursued).
- [2026-11-01 23:17] AGREED: D11 licence validated by user: AGPL-3.0 for the repository.
- [2026-11-01 23:18] AGREED: D10 name: Holdfast acceptable but user objects it does not evoke a task/todo app; requires a verified-unused name - availability research (stores, trademarks, domains, registries) before fixing it.
- [2026-11-01 23:46] AGREED: D10 name chosen by user: Nagdone (app id app.nagdone; domain nagdone.app). Formal EUIPO/INPI clearance and domain/GitHub-org registration remain the user's manual steps.
- [2026-11-29 15:14] AGREED: Spec scope: write an implementation-ready spec covering Phase 0 and Phase 1 in full, split into milestones with the local-only build first; Phases 2-4 fixed at interface level only. User added: 'this needs to be a mobile app' and 'maximum imagination and innovation' (what 'mobile app' means for the Ubuntu desktop scope is still to be confirmed).
- [2026-11-29 15:15] AGREED: Notes: light first-class notes (Markdown text, project, tags, links to tasks; a line can become a task; a note can carry a reminder). No notebook tree, no rich editor.
- [2026-11-29 15:15] AGREED: Intelligence: rule-based on-device insight from Phase 1 (no AI model); AI model features stay in Phase 3 behind a defined interface.
- [2026-11-29 15:15] AGREED: Open decisions accepted at the report's recommended defaults: D2 Flutter 3.47.9 pin then 3.50; D3 self-hosted sync + Tailscale; D5 ignore Google Tasks; D6 ADB + Limited Distribution; D7 SCHEDULE_EXACT_ALARM only; D8 Anthropic Haiku via BYOK now, proxy at Phase 3; D9 E2EE in Phase 4, schema ready now; D12 free/OSS + Sync & AI subscription; D13 .deb now, Flatpak in Phase 4; D14 Wear OS notification bridging only. D4 (first calendar provider) has no concrete default in the report ('whichever the user lives in') and stays open for the Phase 2 spec.
- [2026-11-29 15:19] AGREED: Mobile scope: Phase 1 is mobile only. Ubuntu desktop app, phone-to-PC sync and the local MCP server move to Phase 2 (supersedes the 2026-11-01 'Ubuntu first' desktop ruling for Phase 1); schema stays sync-ready, with export and backup. User added: 'support iphone too' (iPhone timing and prerequisites still to be confirmed).
- [2026-11-29 15:19] AGREED: Innovation packs in Phase 1, all on-device with no AI model: Nag engine (escalating varied nag-until-done, per-task nag level, third-snooze decision prompt, future-self message); Honest mirror (promise ledger, slip reasons, slip forecast, capacity meter with personal estimate ratio, evening shutdown review); Moments phone edition (Bluetooth connect/disconnect cues); Living notes (commitment detection in notes, note pinned to a Moment).
- [2026-11-29 15:21] AGREED: iPhone: the spec is iPhone-ready (every Phase 1 feature specified for both phones, with iPhone limits and fallbacks); Android is built and released first; iPhone is the first milestone of Phase 2. User has neither a Mac nor an iPhone: the spec plans iPhone builds on rented macOS build machines and lists a Mac and a test iPhone as prerequisites before iPhone work starts.
- [2026-11-29 15:28] AGREED: Backup in Phase 1: automatic daily password-encrypted export to a folder the user chooses, keeping the last 14 files, plus manual export and restore; restore re-runs permission onboarding.
- [2026-11-29 15:28] AGREED: Nag chain ending (approved with the plan as a default to confirm in daily use): no nagging in quiet hours (default 22:00-07:00) except alarm-level tasks; at most 6 escalation steps per reminder; then the reminder is marked broken in the promise ledger and reappears once in the next morning review.
- [2026-11-29 15:28] AGREED: Plan files live in the repository (docs/plans/). Helper agent models: documentation page readers on sonnet; the final cold-read reviewer on opus. The spec overrides the exploration report wherever the 2026-11-29 rulings changed scope; D3 and D13 apply from Phase 2, D8 from Phase 3, D2 becomes Flutter 3.50.x if every Phase 1 plugin supports it.
- [2026-11-29 16:03] ASSUMED (review): Two database files with one owner each (nagdone.db Dart-only, native.db Kotlin-only) — because two SQLite builds on one file in one process can corrupt it (sqlite.org howtocorrupt 2.3). Alternatives: one shared file (ruled out), native reads via Dart only
- [2026-11-29 16:03] ASSUMED (review): Minimum Android API 31, minimum iOS 17; Riverpod + go_router + Pigeon; own Kotlin plugin instead of notification/workmanager/widget plugins; Moment reminders default to nudge level; backup format NDBK v1 (Argon2id + XChaCha20-Poly1305) — because each is the simplest option meeting the spec's rules. Alternatives: API 24, Bloc, third-party plugins, task-level Moment nags
- [2026-11-29 20:50] AGREED: AI rule: no paid or hosted AI model in any phase. Only a free model that runs on the phone itself may be added later, as an optional extra that is never required; every feature works without it. D8 (hosted model with the user's own key) is withdrawn; D12 becomes a paid option for hosted sync only. Intelligence means smart rule-based behaviour on the phone.
- [2026-11-29 20:50] AGREED: Smart behaviour packs added to the Phase 1 spec, all four: Reminding (adaptive nag level, snooze choices ordered by what worked, grouped alerts, earned quiet), Notes (linked note shown with a task's reminder, forgotten lists in the evening review, linked notes on Today), Capture (duplicate warning, project and tag suggestions, repeat detection), Planning (reschedule choices that show which day has room, blocker follow-up, inbox sort for old items).
- [2026-11-29 20:50] AGREED: Autonomy rule for smart behaviour: mixed. The app may order and group on its own; anything that changes a time, a nag level or a task needs one tap; every smart choice carries a 'Why?' line with the numbers behind it.
- [2026-11-29 20:52] AGREED: Spec update plan approved (steps 11-17): smart behaviour goes into a new chapter 16 (prefix ADP) with one shared suggestion mechanism and reference functions with test rows; Phase 1 gains a sixth milestone M6 for the history-based rules (grouped alerts in M2, capture pack and note links in M3); the existing spec is committed locally as a checkpoint before any edit, without push.

## Formal Plan
1. Repo setup: git init + local identity/signing (done), README + .gitignore, gh repo create --public, signed initial commit, push.
2. Research workflow: 6 web-sourced researchers (competitors; differentiators; OS integration Android/iOS/Linux/Win/macOS; framework comparison; sync/backend local-first vs BaaS; privacy/AI/policy/cost risks) each pipelined into an adversarial verifier (Rule 9 deprecation lens) → synthesis architect (concept, architecture, effort in hours + calendar weeks, roadmap with personal MVP first, framework decision + why).
3. Write the report: Markdown copy at docs/research/exploration.md + Artifact page.
4. 6C advisor() certification, signed commit + push, present link, stop.

### Spec plan (approved 2026-11-29)

Goal: an implementation-ready spec for Nagdone as a mobile app (Android built first, iPhone-ready), with tasks, light first-class notes and four on-device packs; Phase 0-1 in full, Phases 2-4 at interface level. The spec overrides `docs/research/exploration.md` wherever the 2026-11-29 rulings changed scope.

5. Checker first: `tools/check-spec.py` (+ `tools/nag_plan.py` reference), run red before any chapter exists.
6. Close unverified facts with sources: sync engine raw tables, iPhone notification actions and Shortcuts, Flutter 3.50 and the Phase 1 plugin set.
7. Foundations: `docs/spec/schema.sql`, `02-data-model.md`, `03-reminders-nag.md`, `corpus/nag-plan.tsv`.
8. Remaining chapters: product, capture (+ corpora), tasks and notes, Moments, insight, screens, Android, iPhone, data safety, quality, milestones, later phases, version pins.
9. `docs/spec/README.md` (index, conventions, delta against the report, the 11 review findings mapped to their resolution); update the top-level `README.md`.
10. Checker green; 6C: advisor + cold-read of the first-milestone chapters by a fresh agent (opus).

Acceptance: checker reports zero findings; schema executes; every Phase 0-1 requirement has an ID, a platform tag and an acceptance line; the cold-read returns no blocking question for milestone M1.
Rollback: `git checkout -- README.md docs/plans/` and delete `docs/spec/` and `tools/`. Nothing is committed unless the user asks.

## Status
<!-- progress-block v1 -->
| # | Step | Size | State | Evidence | Files |
|---|------|------|-------|----------|-------|
| 1 | Repo setup + public remote | S | done | 0946d99 | README.md, .gitignore |
| 2 | Research workflow (research → verify → synthesize) | L | done | 0946d99 | - |
| 3 | Report: Markdown + Artifact page | M | done | 0946d99 | docs/research/** |
| 4 | 6C certify, commit, push, present | S | done | - | - |
| 5 | Spec checker written and run red | S | done | - | tools/** |
| 6 | Unverified facts closed with sources | M | done | - | - |
| 7 | Spec foundations: schema, data model, reminders and nag | L | done | checker PASS, 0 findings | docs/spec/** |
| 8 | Spec chapters: product, capture, tasks and notes, Moments, insight, screens, platforms, safety, quality, milestones, later phases, pins | L | done | checker PASS: 225 requirements, 21 tables | docs/spec/** |
| 9 | Spec index + top-level README update | S | done | - | docs/spec/README.md, README.md |
| 10 | Checker green + 6C certification with cold-read | M | doing | checker green and 8 sabotage checks red; 6C advisor + cold-read NOT yet run; nothing committed | - |
<!-- /progress-block -->
### Blocked
### Needs input
- D1–D3, D5–D14 decided (see Decisions Log). D4 (first calendar provider) stays open for the Phase 2 spec.
- User: register nagdone.app + GitHub org; formal EUIPO/INPI trademark check.
- User, before iPhone work starts (Phase 2): a Mac or rented macOS build time, a test iPhone, Apple Developer Program membership.
### Needs research
### Fragile
### Known issues
