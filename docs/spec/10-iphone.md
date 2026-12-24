# 10. iPhone

The iPhone app is built in Phase 2, as its first milestone (LTR-001). This chapter exists now so that nothing in Phase 1 has to be redesigned for it. Every Phase 1 requirement that behaves differently on iPhone carries its own iPhone line; this chapter gathers the platform-wide facts, the build chain and the open questions.

The author has neither a Mac nor an iPhone today. [Verified: user answer 2026-11-29] Nothing in Phase 1 depends on either.

## 10.1 What carries over unchanged

All Dart code: the domain layer (parser, recurrence, `planChain`, ledger rules, insight formulas), the data layer (drift, the app database, export and restore), the UI, both languages. The Pigeon contract of AND-005 generates the Swift side. The test corpora in `corpus/` apply as they are; `planChain` gets a third implementation in Swift verified against `corpus/nag-plan.tsv`. The adaptive rules of chapter 16 are Dart only and carry over with their corpus, `corpus/adaptive.tsv`.

## 10.2 What differs

| Capability | Android (Phase 1) | iPhone mechanism | Limit | Fallback | Evidence |
|---|---|---|---|---|---|
| Firing a chain | Native code arms one alarm at a time and re-arms at each fire | Every remaining fire is scheduled ahead as a local notification | 64 pending notifications per app | Budget rule NAG-017 and a refresh notice | [Verified: exploration report §4.3; Apple forums threads 811171 and 765490] |
| Fires with the app closed | Yes | Yes, for notifications already scheduled | Rescheduling needs the app to run | App runs on launch and on each notification action | [Verified: https://developer.apple.com/forums/thread/714337] |
| Done / Snooze from the notification | Native receiver, no engine | App is launched in the background to handle the action | Background time is short; behaviour after a force-quit is not documented on the pages read | Mark the action as opening the app if the spike shows background handling is unreliable | [Verified: background launch, https://developer.apple.com/documentation/usernotifications/declaring-your-actionable-notification-types.md. Unverified: after force-quit; LTR-003] |
| Varying sounds | One channel per tier | A sound file named per notification | Sound length capped by the system | Default sound | [Unverified: recall; LTR-003] |
| Quiet hours | Applied by `planChain` | Applied by `planChain`; Focus modes may hide more | The app cannot read Focus state reliably | Time-sensitive level for the insistent and urgent tiers | [Verified: "breaks through system notification controls", https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel] |
| Alarm level | Full-screen intent | AlarmKit alarm with a stop button and a secondary button bound to an app action | iOS 26 or later; one-time authorisation | Time-sensitive notification below iOS 26 | [Verified: https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit.md] |
| Group summary | A summary notification listing the titles (ADP-015) | The system groups by itself; the app supplies the summary wording | The order inside the group is the system's | The system's default group | [Unverified: recall; LTR-003] |
| Boot and zone change | Native receivers re-arm | Not needed: pending notifications survive a restart and use calendar triggers | None known | None needed | [Unverified: calendar-trigger behaviour from recall; LTR-003] |
| Moments | Bluetooth broadcast to a manifest receiver | A personal automation in Shortcuts runs an app action | One manual setup per Moment; connect and disconnect triggers not confirmed separately | Moment shown as "Needs setup" | [Verified: Bluetooth and CarPlay automations can run automatically, https://support.apple.com/guide/shortcuts/apdfbdbd7123/ios. Unverified: app action in the background; LTR-005] |
| Widget | Glance, checkboxes | WidgetKit with buttons backed by app actions | Buttons and toggles only; inactive on a locked phone | Tap opens the app | [Verified: exploration report §4.3] |
| Quick capture from anywhere | Quick Settings tile | Control Center control, Lock Screen control, Action button | Each opens the app; none takes text itself | App shortcut on the icon | [Unverified: controls API not researched; LTR-004] |
| Share target | Intent filter | Share extension | Small memory budget; cannot host the full sheet | Extension saves straight to the Inbox | [Unverified: recall; LTR-004] |
| Native store | `native.db` in private storage | Same schema in the App Group container, shared by app and widget extension | Two processes write it | Single-writer rule decided in the spike | [Unverified: LTR-002] |
| Automatic backup | Daily worker writes to a folder the user chose | Background refresh writes to a folder bookmark in Files | Timing is at the system's discretion | Backup on every app launch when the last one is older than a day | [Unverified: security-scoped bookmarks from recall; LTR-006] |
| Calendar busy time | Calendar provider, read-only | EventKit, read-only | Full-access prompt | Meter without calendar data | [Unverified: LTR-006] |
| Manufacturer battery guide | Needed | Not applicable | None | None | [Inferred: no equivalent in the research] |

## 10.3 Requirements

**IOS-001** · P2 · differs — The iPhone app supports iOS 17 and later. The `alarm` level uses AlarmKit on iOS 26 and later and a time-sensitive notification below that. The app is iPhone-only in Phase 2; no iPad layout, no watch app.
- Accept: the Phase 2 build installs on a device or simulator running iOS 17 and on one running the current iOS, and an `alarm`-level run behaves as described on each.
- iPhone: AlarmKit is available from iOS 26.0 and needs a usage description and a one-time authorisation. [Verified: https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit.md, fetched 2026-11-29] The minimum of iOS 17 is a design choice to be confirmed against the pinned Flutter version's supported range when Phase 2 starts. [Speculative]

**IOS-002** · P2 · differs — The iPhone app is built, signed and uploaded by CI on hosted macOS runners, so that no Mac is needed for routine builds. Signing material is held as CI secrets. A rented cloud Mac is used only for interactive debugging sessions.
- Accept: a tagged commit produces a signed build that installs on the test iPhone through TestFlight without any local Mac.
- iPhone: hosted macOS runners are free for public repositories ("Use of the standard GitHub-hosted runners is free and unlimited on public repositories"). [Verified: https://docs.github.com/en/actions/reference/runners/github-hosted-runners, fetched 2026-11-29] The current Xcode needs a recent macOS ("macOS Tahoe 26.6 or later" for Xcode 27.2). [Verified: https://developer.apple.com/support/xcode/, fetched 2026-11-29] Whether the hosted runner image carries that Xcode is checked when Phase 2 starts. [Unverified: runner image contents not read]

**IOS-003** · P2 · differs — Prerequisites that the author must obtain before Phase 2 iPhone work starts: an Apple Developer Program membership, one physical test iPhone, and either a Mac or rented macOS time for debugging. Before the first build is offered through the App Store, two more: the right to do so, because the store's terms add restrictions that the AGPL forbids, so that either the author holds the whole copyright or every contributor has agreed to an exception; and the answers to Apple's export questions about encryption, because the app brings its own (libsodium), with the French declaration when it is sold in France. [Verified for the licence: https://www.fsf.org/blogs/licensing/more-about-the-app-store-gpl-enforcement, read on 2026-12-23. Unverified for the encryption: https://developer.apple.com/help/app-store-connect/reference/export-compliance-documentation-for-encryption was seen only as an extract. A pointer, not legal advice]
- Accept: the first three items are recorded as obtained in the plan file before the first iPhone milestone is started.
- iPhone: the membership costs 99 US dollars per year. [Verified: exploration report §11] Simulators cannot stand in for the test phone for notification timing, Bluetooth automations or AlarmKit. [Inferred: these depend on device hardware and system services]

**IOS-004** · P2 · differs — Parity rule. On iPhone, every Phase 1 requirement tagged `both` passes its acceptance test unchanged, and every requirement tagged `differs` passes the behaviour described on its iPhone line. A requirement tagged `android` has no iPhone counterpart unless its iPhone line names one.
- Accept: the Phase 2 test report lists every Phase 1 requirement ID with pass, fail or not applicable for iPhone, and no ID is missing.
- iPhone: this requirement is the definition of "done" for the iPhone milestone (LTR-001). [Inferred: design]

**IOS-005** · P2 · differs — The app tells the user plainly what iPhone does differently: reminders already scheduled keep firing when the app is closed, but the app must be opened from time to time for far-future reminders to be scheduled, and a refresh notice appears when that is needed (NAG-017).
- Accept: onboarding on iPhone contains this explanation, and the refresh notice appears in a test with more live fires than the budget.
- iPhone: the 64-notification cap is the cause. [Verified: exploration report §4.3]

## 10.4 Open questions, each owned by a Phase 2 spike

| Spike | Question |
|---|---|
| LTR-002 | Sharing the native store between the app and its extensions |
| LTR-003 | Notification behaviour: handling actions in the background and after force-quit, scheduling from the handler, per-notification sounds, reading delivered notifications, calendar triggers across zone changes, detecting blocked delivery |
| LTR-004 | Capture surfaces: share extension limits, Control Center and Lock Screen controls |
| LTR-005 | Moments: an app action run in the background by a Shortcuts automation; separate connect and disconnect triggers |
| LTR-006 | Background backup to a Files folder; EventKit read access |
