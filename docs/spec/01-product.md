# 1. Product

## 1.1 What Nagdone is

Nagdone is a phone app for tasks and notes whose reminders do not go away until the user decides something. It is built on one observation: people do not fail at writing tasks down, they fail at the moment the reminder fires, by swiping it away. Every other task app treats that swipe as the end. Nagdone treats it as the start.

Four packs make it different, and all four run on the phone with no AI model and no network:

| Pack | Promise to the user | Chapter |
|---|---|---|
| Nag engine | "A reminder keeps coming back, each time a little harder to ignore, until I say done, later, smaller or drop." | [3](03-reminders-nag.md) |
| Honest mirror | "The app tells me the truth about my promises: kept, late, broken. No streaks, no confetti." | [7](07-insight.md) |
| Moments | "Remind me when I get in the car, not at 17:42." | [6](06-moments.md) |
| Living notes | "When I write 'call Sam friday' in a note, the app offers to make it a task." | [5](05-tasks-notes.md) |

On top of the packs, a set of adaptive rules makes the app adjust to its user: the snooze that works for them comes first, a task they keep creating again is offered as a repeating one, a note linked to a task shows up with its reminder. These are fixed rules computed on the phone, specified in [chapter 16](16-adaptive.md).

## 1.2 Who it is for

One person organising their own life on their own phone. No teams, no sharing, no accounts in Phase 1. The first user is the author, on Android, in English and French.

## 1.3 Principles

**PRD-001** · M1 · both — Phase 1 works fully offline and the app does not request the network permission. No account, no sign-in, no telemetry, no crash reporting service.
- Accept: the merged Android manifest of a release build contains no `android.permission.INTERNET`; every feature shipped so far passes its acceptance test in airplane mode.

**PRD-002** · M1 · both — A reminder ends only through a decision by the user. The app never silently drops, expires or forgets a reminder, and it never punishes: no streaks, no points, no shaming copy.
- Accept: a review of every user-facing string finds no streak counter and no reproach; run outcomes are covered by NAG-013 and, from M2, the chain behaviour by NAG-007.

**PRD-003** · M1 · both — Capturing a thought takes one line of text and one press of the send key. Every other field is optional and can be filled later.
- Accept: creating a task with a due time and a reminder by typing "call Sam tomorrow 15:00" requires no tap other than opening quick-add and pressing send.

**PRD-004** · M1 · both — The app is honest about what it cannot guarantee. When the phone's settings could stop a reminder from firing on time, the app says so and shows how to fix it. Five limits cannot be fixed by the app and are stated in its help text. (1) After a restart nothing fires until the phone is unlocked once (REM-007). (2) Withdrawing the exact-alarm permission silences reminders until the app is next opened or its daily job runs (REM-006). (3) A force stop, by the user or by a cleaning app, silences everything until the app is opened. (4) While the phone's battery setting for the app is Restricted, a restart silences reminders until the app is opened (REM-007). (5) After a few months in which the user neither opens the app nor uses its widget or a notification (swiping one away does not count), Android takes its permissions away and stops its alarms and jobs. In each case the missed reminders are announced at the next pass. [Verified: (3) https://developer.android.com/about/versions/15/behavior-changes-all, (4) https://developer.android.com/about/versions/13/behavior-changes-13, (5) https://developer.android.com/topic/performance/app-hibernation, all read on 2026-12-23]
- Accept: each blocking condition of REM-016 shows its banner; the help text names the five limits in both languages; the reliability self-test of REM-015 is reachable from onboarding and Settings.

**PRD-005** · M1 · both — The user's data belongs to the user: it can be exported at any time into a documented file, restored from that file, and nothing leaves the phone unless the user sends it.
- Accept: SAF-001 and SAF-005 pass; the export format is documented in SAF-002.

**PRD-006** · M1 · both — The interface is available in English and French, follows the system language by default, and every string comes from translation files.
- Accept: a lint fails the build when a user-facing string literal appears in widget code; switching the `language` setting changes every screen without restart.

**PRD-007** · M5 · both — Insight is computed on the phone by fixed, documented formulas. Every number shown can be traced to the rows it was computed from, and every insight says how much data it rests on.
- Accept: each card on the Mirror tab has a "How is this calculated?" entry showing the formula of chapter 7 and the count of runs or tasks used.

**PRD-008** · M1 · differs — Android is built and released first. Every Phase 1 requirement states how it will work on iPhone, with the mechanism, the limit and the fallback, so the iPhone build in Phase 2 needs no redesign.
- Accept: the spec checker confirms every requirement tagged `differs` or `android` carries an iPhone line.
- iPhone: built in Phase 2 as its first milestone (LTR-001); requires a Mac or rented macOS build time, a test iPhone and a developer membership, none of which the author has today. [Verified: user answer 2026-11-29]

## 1.4 Scope of Phase 1

In scope: tasks, sub-tasks (one level), projects, tags, notes, quick-add, recurring tasks, reminders, the nag engine, Moments (Bluetooth), widget, tile, share target, search, time tracking, the promise ledger and the Mirror tab, the shutdown review, the adaptive rules of chapter 16, encrypted export and automatic backup, English and French.

Out of scope for Phase 1, with the phase that takes each up in [chapter 14](14-later-phases.md): iPhone build, sync between devices, desktop app, calendar sync, an optional on-phone model (LTR-011), attachments and images, voice capture, hard deadlines distinct from due dates, sharing with other people, location-based Moments, end-to-end encrypted sync.

**PRD-009** · M1 · both — A feature absent from this spec is not built in Phase 1. A change to scope is made by editing this spec first.
- Accept: every merged feature pull request cites at least one requirement ID from this spec in its description.

## 1.5 Decisions this spec rests on

| ID | Decision | Applies from |
|---|---|---|
| D1 | Licence: AGPL-3.0, public repository | now |
| D2 | Flutter for the app, with a Kotlin module for Android system features | Phase 1 |
| D3 | Self-hosted sync server reached over a private network | Phase 2 |
| D4 | First calendar provider: open, decided when the Phase 2 spec is written | Phase 2 |
| D5 | No Google Tasks integration | all phases |
| D6 | Android distribution: sideload over ADB first, then limited distribution | Phase 1 |
| D7 | Exact alarms through `SCHEDULE_EXACT_ALARM` only; no `USE_EXACT_ALARM` | Phase 1 |
| D8 | Withdrawn on 2026-11-29 and replaced by R8 | — |
| D9 | End-to-end encryption in Phase 4; the schema is ready for it now | Phase 4 |
| D10 | Name: Nagdone; application id `app.nagdone` | now |
| D11 | Research report kept as the historical record | now |
| D12 | Free and open source; paid option for hosted sync later | Phase 3 |
| D13 | Desktop package: `.deb` first | Phase 2 |
| D14 | Watch: notification mirroring only | Phase 1 |
| R1 | Phase 1 is phone only; the desktop app, sync and the local tool server move to Phase 2 | 2026-11-29 |
| R2 | Light first-class notes | 2026-11-29 |
| R3 | Rule-based insight on the phone from Phase 1 | 2026-11-29 |
| R4 | Four packs in Phase 1: nag engine, honest mirror, Moments, living notes | 2026-11-29 |
| R5 | iPhone-ready spec; iPhone built first in Phase 2 | 2026-11-29 |
| R6 | Automatic daily encrypted export, last 14 kept | 2026-11-29 |
| R7 | Nag chain: quiet hours 22:00 to 07:00, six escalation steps at most, then broken; to be confirmed in daily use during M2 | 2026-11-29 |
| R8 | No paid or remote AI service in any phase; at most an optional model that runs on the phone at no cost and is never required (LTR-011) | 2026-11-29 |
| R9 | Adaptive rules in Phase 1, in four families: reminding, capture, planning, notes (chapter 16) | 2026-11-29 |
| R10 | An adaptive rule may arrange what is shown by itself; any change to a time, a level or a task needs a tap; every rule explains itself | 2026-11-29 |

Where this spec and `docs/research/exploration.md` disagree, this spec wins; the differences are listed in the [index](README.md).
