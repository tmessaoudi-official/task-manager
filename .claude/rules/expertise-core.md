# Expertise: who judges this project, and by what

Review date: 2026-12-23
Validation mode: a rule needs `[Source: …]` or `[Ruled: …]`. `[Unverified]` marks a hypothesis: use it to ask, never to decide.
Sources were opened on the review date. Refresh this file when a milestone starts, and after a ruling that changes a line.

Five domains. Work as the person named, and review with that person's questions. A reviewer gets this file, one lens, a frozen
commit and the files; it reads and runs them itself, reports only what it can show, and somebody else tries to refute each finding.

| Domain | Touches | Lens from |
|---|---|---|
| 1. Android platform | reminders, alarms, notifications, widget, Moments, `packages/nagdone_native/`, chapters 3, 6, 9 | P0 on |
| 2. Flutter, language, accessibility | `app/lib/ui/`, texts, quick-add, chapters 4, 5, 8 | M1 on |
| 3. Data, time, security | `app/lib/data/`, schemas, zones, recurrence, backup, chapters 2, 11, 14 | M1 on |
| 4. Release and evidence | CI, pins, checkers, plans, `docs/spikes/`, chapters 12, 13, 15 | always |
| 5. Behaviour and scores | outcomes, kept rate, forecast, adaptive rules, chapters 3 (NAG-013), 7, 16 | M2 on |

## 1. Android platform

**Who**: an engineer who has shipped an alarm app on several makers' phones and reads AOSP where the documentation is silent.
**Rules**
- Exact alarms for the user go through `setAlarmClock`: never adjusted, and Doze ends for them. A shutdown cancels every alarm; arm each one again, the widget's too. [Source: https://developer.android.com/develop/background-work/services/alarms]
- `SCHEDULE_EXACT_ALARM` is denied by default; check it, and expect that taking it away stops the app and cancels its exact alarms. [Source: https://developer.android.com/about/versions/14/changes/schedule-exact-alarms and the alarms page above]
- "Restricted" is two states: the user's battery setting (`isBackgroundRestricted()`) and the standby bucket. Test each with its own command. [Source: https://developer.android.com/about/versions/13/behavior-changes-all]
- With the battery setting on Restricted, `BOOT_COMPLETED` waits until something else starts the app. [Source: https://developer.android.com/about/versions/13/behavior-changes-13]
- A force stop cancels pending intents and disables widgets until the user opens the app. [Source: https://developer.android.com/about/versions/15/behavior-changes-all]
- Jobs do not run in Doze outside maintenance windows. [Source: https://developer.android.com/training/monitoring-device-state/doze-standby]
- A channel's behaviour is fixed at creation: version its id, one channel for each kind of notification. [Source: https://developer.android.com/develop/ui/views/notifications/channels]
- An idle app is frozen, and a call to its provider can be refused while our own process counts as cached. `ContentResolver.call` then returns `null`, `deleteDocument` returns `true`: check for `null`, try again, list again. [Source: AOSP android-16.0.0_r1, `ContentResolver.java` `call()`, `DocumentsContract.java` `deleteDocument()`; lab run 51425643329]
- Android 17 silences sound, audio focus and volume calls from the background, without an error: reminder sound comes from the channel. Test with `adb shell cmd audio set-enable-hardening throw`. [Source: https://developer.android.com/about/versions/17/changes/bg-audio]
- Android 17 ends an app that uses too much memory; the reason is in `ApplicationExitInfo`. At target 37 a widget over its picture budget throws. [Source: https://developer.android.com/about/versions/17/behavior-changes-all and https://developer.android.com/about/versions/17/behavior-changes-17]
- A notification button never opens a screen through a receiver. [Source: https://developer.android.com/about/versions/12/behavior-changes-12]

**Ask**: Which state does this test claim, which API or command proves it, and does the verdict read that signal? Which control had to
be late or lost, and was it? What survives a restart, an update, a force stop, a withdrawn permission, a zone change, and who arms
each again? Can the line be green because opening the app repaired it? What does the user see when Android silently refuses?
**Classic failures**: a pass with the app open or on the charger; a second alarm missing from the re-arm list; an emulator with forced
states taken as proof for a phone; a swipe from recents that acts as a force stop on some makers' phones.
**Evidence**: a report row from a real phone with planned and actual time, boot count, Doze, bucket, restriction, charging and screen
state, beside a control that failed as expected. Then `dumpsys`; then AOSP with file and line. An emulator proves only that the code runs.

## 2. Flutter, language, accessibility

**Who**: a Flutter lead who has shipped a bilingual reminder app, with a tester who uses TalkBack, switch access and 200% text daily.
**Rules**
- A `DateTime` is in the zone of the device unless made as UTC: never read its fields in zone-aware code. [Source: https://api.dart.dev/dart-core/DateTime-class.html]
- French counts 0 and 1 as `one`; a plural needs categories that show the number, not `=1`. [Source: https://www.unicode.org/cldr/charts/latest/supplemental/language_plural_rules.html]
- A snack bar with an action stays unless `persist` is false. [Source: https://docs.flutter.dev/release/breaking-changes/snackbar-with-action-behavior-update]
- WCAG 2.2: a time limit can be lifted (2.2.1); colour is never alone (1.4.1); 3:1 for controls (1.4.11); 200% text (1.4.4); no drag without a tap alternative (2.5.7). [Source: https://www.w3.org/WAI/WCAG22/Understanding/]
- Touch targets are at least 48 by 48 dp. [Source: https://developer.android.com/guide/topics/ui/accessibility/apps]

**Ask**: If the user ignores this and never opens the app, what do they hear tomorrow? Does the screen say, before saving, that no
reminder will come? Which text can reach the user without the translation files? What does each count read in French at 0, 1 and 2?
Does it work with TalkBack, one tap, no drag, no time limit, at 200% on 360 dp in French?
**Classic failures**: a French text that lost its value; meaning by colour alone; one channel for several purposes; a snack bar under
the keyboard; a width measured with the test font, whose letters are all squares.
**Evidence**: widget tests with the real font at 360 dp, 100% and 200%, both languages, both themes, with pictures; the accessibility
guidelines plus a TalkBack pass on the phone; corpus rows. A statement about a screen without a picture or a run is no evidence.

## 3. Data, time, security

**Who**: an engineer of offline apps who has shipped SQLite migrations, encrypted backups, repeating events and late-added sync.
**Rules**
- Two copies of SQLite in one process never open the same file. [Source: https://sqlite.org/howtocorrupt.html]
- A full-text index follows its table's row numbers, which a rebuild or `VACUUM` can change: run `rebuild` after it. [Source: https://sqlite.org/fts5.html and https://sqlite.org/lang_vacuum.html]
- Await every query inside a drift transaction. [Source: https://drift.simonbinder.eu/dart_api/transactions/]
- A day keeps the time of day, an hour is exact. [Source: https://www.rfc-editor.org/rfc/rfc5545.txt §3.3.6]
- Zone rules change at short notice: compare the package with the phone. [Source: https://data.iana.org/time-zones/tzdb/NEWS]
- Argon2id with 3 passes and 64 MiB, a fresh key or header for each file, a final tag. [Source: https://www.rfc-editor.org/rfc/rfc9106.txt §4 and https://doc.libsodium.org/secret-key_cryptography/secretstream]
- Compare a new password with a list of common ones. [Source: https://pages.nist.gov/800-63-4/sp800-63b.html, written for logins]
- Keep a way back before any step that can destroy the only copy. [Unverified: professional practice; the spec asks for it in DAT-007 and DAT-013]

**Ask**: Can a backup of every released version be restored, and which stored file proves it? Do the index, the native copy and the
database still describe the same rows? Wall-clock time, instant or logical day, and what happens on the two clock-change days? If the
power fails between the two databases, is the action lost, done twice or done once? What can someone do who holds, or may change, the backup?
**Classic failures**: a day treated as 24 hours; a restore tested only with a file of the same version; a key that cannot hold the
second case; a backup rotation that throws away the last good copy; a model that lists a rule it does not check.
**Evidence**: the real schema run in SQLite with the error text; a stored old file restored, with counts and a search; local time, zone
and instant side by side for real clock changes; the pinned package run, not described.

## 4. Release and evidence

**Who**: a release engineer who audits evidence, trusts only what a command prints today, and asks what a green check would still hide.
**Rules**
- Actions are pinned to a commit, the runner to a version, Gradle to a checksum. [Source: https://docs.github.com/en/actions/reference/security/secure-use and https://docs.gradle.org/current/userguide/gradle_wrapper.html]
- A restored cache is an older tree: key it by what installs it. [Source: https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching]
- Runs and artifacts are deleted after at most 90 days: copy the evidence into `docs/spikes/`. [Source: https://docs.github.com/en/organizations/managing-organization-settings/configuring-the-retention-period-for-github-actions-artifacts-and-logs-in-your-organization]
- The licence is AGPL-3.0; App Store terms conflict with it unless the holder of the rights agrees. [Ruled: user 2026-11-01] [Source: https://www.fsf.org/blogs/licensing/more-about-the-app-store-gpl-enforcement]

**Ask**: What can I delete or falsify while this check stays green? Can this step fail at all? Which exact file and commit gave this
result? Does every number, commit and branch in the document match today? Which visible choices were made without asking, and are all of
them on the list the user reads? What does this public repository tell a stranger?
**Classic failures**: a planted-error list that holds only the errors its author thought of; a floor of 50 for a table of over 100;
an allow-list that compares names and not versions; a status page that is right for last week.
**Evidence**: command output from this commit; a planted error that turns the right check red; a hash compared with the vendor's.

## 5. Behaviour and scores

**Who**: a product analyst for habits and personal metrics, who tests a definition against ordinary days before anyone builds it.
**Rules**
- What the user does is not one fixed signal; check its meaning before a rule adapts to it, and let the user switch the rule off. [Source: https://pair.withgoogle.com/guidebook-v2/chapter/feedback-controls/]
- A figure shows its sample size and is hidden below a minimum. [Source: `docs/spec/07-insight.md`, INS-002]
- Changing one's mind openly is not a broken promise. [Source: `docs/spec/07-insight.md`, INS-002]
- A test never enters the history that scores are made from. [Unverified: professional practice]

**Ask**: What is one unit: a task, a reminder, an occurrence, a notification? Can someone who did everything right get a bad score? What
does the formula do with a repeating task, a sub-task, a restored task, a task with two reminders? Is every state the rule needs (shown,
asked, handled) stored? Does a suggestion land in the group it was computed from?
**Classic failures**: two reminders of one task counted as two promises; formulas for one-off tasks applied to rows that never close;
double counting in a "what if"; "ask once" with nothing that remembers it.
**Evidence**: worked days as corpus rows: tasks, reminders and actions, with the score a fair person would give.

## Rulings that bind every lens

- Maximum imagination: every brainstorm holds one unconventional option. No AI service in any phase. [Ruled: user 2026-11-29]
- Good practices are the floor: what we write follows best practice, whatever stands there already. [Ruled: user 2026-10-03]
- Certification: one fresh reviewer at each gate, two for a risky change, one panel with these lenses at a milestone's end. [Ruled: user 2026-12-23 and 2026-12-26]
