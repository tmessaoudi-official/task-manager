# 9. Android

Android is the first platform. The app is one Flutter application plus a Kotlin plugin in the same repository for everything that must work while the Flutter engine is not running. Exact versions are in [chapter 15](15-pins.md).

## 9.1 Shape of the app

**AND-001** · M1 · android — Application id `app.nagdone`. Minimum Android version: API 31 (Android 12). Target and compile versions as pinned in chapter 15. One activity. The native code is an in-repository Flutter plugin package, `packages/nagdone_native`, so that it is registered on every Flutter engine the app creates, including the headless one (REM-011). It is the only place that touches `AlarmManager`, notifications, receivers, the widget, the tile, Bluetooth events, the backup folder and the native store.
- Accept: `aapt dump badging` of the release package reports the application id and SDK versions above; a headless engine started by the worker can call `readInbox()` (part of the SPK-002 spike).
- iPhone: bundle id `app.nagdone`; minimum iOS 17, with the `alarm` level's full behaviour from iOS 26 (IOS-001). The same plugin package carries the Swift side. [Speculative: the minimum iOS version is a design choice, confirmed in Phase 2]
- Why API 31: the exact-alarm permission, the ban on notification trampolines and the Bluetooth runtime permission all start at 31; supporting older versions would double the test matrix for a first release with one user. Flutter itself would allow API 24. [Speculative: design choice, logged for review in the plan's decisions log]
- Why a plugin package: plugins are registered automatically on each engine, while channel code placed in the activity is not available to a headless engine. [Unverified: from recall of Flutter's plugin registration; SPK-002 confirms]

**AND-002** · M1 · android — Declared permissions and nothing else: `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM`, `RECEIVE_BOOT_COMPLETED`, `VIBRATE`, `WAKE_LOCK`; from M2 `USE_FULL_SCREEN_INTENT`; from M4 `BLUETOOTH_CONNECT`; from M5 `READ_CALENDAR`. Libraries add to the merged manifest, and these additions are accepted because they give no access to the user's data or the network: `ACCESS_NETWORK_STATE` and `FOREGROUND_SERVICE` from WorkManager, and `app.nagdone.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` from androidx.core, which only the app itself can hold. [Verified: merged list of the full package set at the pinned versions, [docs/spikes/SPK-004.md](../spikes/SPK-004.md)] `INTERNET` is absent in Phase 1 (PRD-001). `android:allowBackup` is `false` and data-extraction rules exclude everything, because the user's data is protected by the app's own export (SAF-001).
- Accept: a CI step compares the merged release manifest's permission list with these two lists and fails on any difference.
- iPhone: usage descriptions for notifications, calendars and alarms only; no location, no Bluetooth entitlement. [Inferred: follows from the mechanisms chosen in chapters 3, 6 and 7]

**AND-003** · M1 · android — Layers. `domain` (pure Dart: entities, rules, parser, planner, insight formulas; no Flutter, no database imports), `data` (drift database, repositories, export), `platform` (one implementation per system capability: scheduler, native store, widget, Moments, backup folder, calendar; with a fake for tests), `ui` (Flutter widgets and state). The interfaces of the repositories and of the system capabilities are part of `domain`. `data`, `platform` and `ui` each depend on `domain` only, `ui` also on the generated texts in `l10n`, `domain` depends on nothing but pure Dart packages, and `main.dart` joins them.
- Accept: an import-rule lint fails the build when `domain` imports Flutter, drift or `platform`, or when `ui` imports drift, `data` or `platform`.
- iPhone: same layers; only the native side of `platform` differs. [Inferred: design]

**AND-004** · M1 · android — State management uses Riverpod with code generation; navigation uses `go_router`. Database queries exposed to the UI are streams, so lists update when data changes.
- Accept: completing a task in one screen updates an open list in another tab with no manual refresh call in UI code.
- iPhone: identical; both packages list Android and iOS as supported. [Verified: https://pub.dev/packages/flutter_riverpod and https://pub.dev/packages/go_router, fetched 2026-11-29; go_router states it "is considered feature-complete", with fixes continuing]

**AND-005** · M1 · android — The Dart–native contract is defined once with Pigeon and generated for both sides; no hand-written channel code exists. Calls from Dart:

| Group | Calls | Since |
|---|---|---|
| Scheduler | `beginPass()`, `syncRuns(passNo, runs)`, `readRunStates()`, `runSelfTest()`, `schedulerHealth()`, `resetStore()` | M1 |
| Inbox | `readInbox()`, `ackInbox(ids)`, `headlessDone()` | M1 |
| Logs | `readDeliveries(sinceMs)`, `appendDiagnostics(entries)`, `readDiagnostics()` | M1 |
| Settings and system | `setNativeMeta(entries)`, `openSystemScreen(which)`, `takeLaunchRoute()` | M1 |
| Widget | `setWidgetRows(rows)` | M3 |
| Moments | `setMomentIndex(rows)`, `listBondedDevices()` | M4 |
| Backup folder | `pickBackupFolder()`, `writeBackup(name, bytes)`, `listBackups()`, `readBackup(name)`, `deleteBackup(name)` | M4 |
| Timer and calendar | `showTimer(itemId, title, startedAtMs)`, `hideTimer()`, `readCalendarBusy(fromMs, toMs)` | M5 |

Calls from native code to a live engine: `onInboxChanged()` and `onOpenRoute(route)`. When a tap starts the app, no Dart code is listening yet: the route is kept, and Dart collects it once with `takeLaunchRoute()` before it draws the first screen. `schedulerHealth()` returns whether notifications are on, which channels are blocked, whether exact alarms and full-screen intents are permitted, whether the user has restricted the app's background use (`ActivityManager.isBackgroundRestricted()`), the standby bucket and the system's build fingerprint; it is what REM-016 reads. `resetStore()` cancels every alarm, removes every notification and empties every table of the native store except `diag_log`.

The backup folder and the calendar belong to other apps, and Android freezes an app that is idle. A call to a frozen app can be refused, and the platform hides that: `ContentResolver.call` and `query` answer `null`, and `DocumentsContract.deleteDocument` answers `true` although the file is still there. [Verified: AOSP android-16.0.0_r1, `ContentResolver.java`, `DocumentsContract.java`; seen in lab run 51425643329 on Android 16, where two of three daily backups were lost so] The methods for them therefore have an answer "could not reach" beside "empty" and "done". Creating a file is tried again within the same run, through an unstable `ContentProviderClient`. A deletion counts only when a new listing no longer shows the file.
- Accept: a contract test calls every method whose milestone has shipped against the fake and against the real implementation on an emulator; tapping a reminder with the app stopped opens its item; a search of the repository finds no `MethodChannel(` outside generated files.
- iPhone: the same Pigeon definition generates the Swift side. [Verified: "Swift and Objective-C code for iOS and macOS", https://pub.dev/packages/pigeon, fetched 2026-11-29]

## 9.2 Notifications

**AND-006** · M1 · android — Notification channels are created once, at first launch, with fixed ids, and never altered afterwards, because a channel's sound and importance cannot be changed by the app after creation. [Verified: https://developer.android.com/develop/ui/views/notifications/channels, fetched 2026-11-29] A change of sound in a later release means a new channel id and deletion of the old one.

Sound comes from the channel only. The app never plays, never asks for audio focus and never changes the volume from the background: on Android 17 such calls fail without a word unless an activity is visible or a foreground service runs, and at target 37 that service needs while-in-use rights too, except for an app that holds the exact-alarm permission and plays with `USAGE_ALARM`. [Verified: https://developer.android.com/about/versions/17/changes/bg-audio, fetched 2026-12-23; the page does not mention the sound of a channel, so that it is unaffected is Inferred and belongs to the phone test, where test 4 must be heard]

| Channel id | Used for | Importance | Sound | Vibration |
|---|---|---|---|---|
| `quiet_v1` | whisper level, note reminders | low | none | none |
| `gentle_v1` | step 0 of nudge and nag | high | `nd_gentle` (soft double tone, 1 s) | one short pulse |
| `firm_v1` | steps 1 and 2 | high | `nd_firm` (rising triple tone, 1.5 s) | two pulses |
| `insistent_v1` | steps 3 and 4 of nag | high | `nd_insistent` (repeating tone, 3 s) | three long pulses |
| `urgent_v1` | steps 5 and 6 of nag | high | `nd_urgent` (alarm-like tone, 5 s) | long pattern, 5 s |
| `alarm_v1` | alarm level | high, alarm audio stream | `nd_alarm` (looping until acted on, 30 s cap) | continuous, 30 s cap |
| `timer_v1` | running timer | low | none | none |
| `review_v1` | shutdown prompt, from M5 (INS-015) | low | none | none |
| `backup_v1` | backup warnings | low | none | none |

The channel named in a plan step (`quiet`, `gentle`, `firm`, `insistent`, `urgent`, `alarm`) maps to the id with the `_v1` suffix. The six sound files are original synthesised tones shipped in the app under its licence. The first six are the reminder channels, which REM-016 watches; the other three have their own, so that switching one of them off never silences a reminder. All nine are created at first launch; M1 uses only `quiet_v1` (for the `whisper` level) and `gentle_v1` (for the three others); `backup_v1` is first used in M4, `timer_v1` and `review_v1` in M5.
- Accept: `dumpsys notification` lists exactly these channels after first launch; updating the app does not recreate or alter them.
- iPhone: mechanism: no channels; each notification names its sound and interruption level (`passive` for quiet, `active` for gentle and firm, `timeSensitive` for insistent and urgent). The alarm level uses AlarmKit. [Verified: interruption levels, https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel, fetched 2026-11-29]

**AND-007** · M1 · android — Notification buttons are delivered to a `BroadcastReceiver`, never to an intermediate activity. The receiver uses `goAsync()`, does its work in the native store on the store's thread, finishes within 10 seconds, and then either calls `onInboxChanged()` on a live engine or enqueues the headless worker as expedited work. Tapping the notification body, **More** or **Decide** opens the activity directly on the item.
- Accept: no "trampoline" warning appears in logcat when a button is tapped; the receiver's measured run time in the SPK-002 spike is under 500 ms at the 95th percentile.
- iPhone: actions are delivered to the app's notification delegate after a background launch. [Verified: URL in REM-007]

**AND-008** · M1 · android — Notifications of one run share one identity, the run id as notification tag with one constant number, so each new step replaces the previous one. Every pending intent of an alarm or a button carries the run id in its data URI, so that those of two runs are never mistaken for each other; a number cut from the id would not do, because version 7 ids made in the same minute start alike. Runs are grouped under a summary when four or more are visible; from M2 the summary's content is fixed by ADP-015; in M1 it reads "N reminders".
- Accept: with a plan of three steps handed to `syncRuns()` by a device test, one notification updates, not three; two runs created in the same second and firing in the same minute show two notifications. From M2 the same with a nag-level chain.
- iPhone: mechanism: one thread identifier groups a run's notifications; earlier delivered steps are removed when the app next runs. Limit: without the app running, earlier steps stay visible in Notification Centre. [Unverified: Phase 2 spike LTR-003]

## 9.3 Widget, tile, share

**AND-009** · M3 · android — The home-screen widget is written in Kotlin with Glance. It shows the title "Today", up to five rows of `widget_rows` for the current logical day (computed natively from the `day_start` entry of `native_meta`) in `widget_rows.position` order, a checkbox per row and an add button. Ticking a checkbox sets `widget_rows.done`, inserts a `done` action for the item, redraws the widget with the row struck through, and requests a drain; a struck-through row cannot be unticked from the widget. The add button opens the app on quick-add; a tap on a row opens the task. Dart replaces the rows with `setWidgetRows()` after every write that changes Today, sending the rows for the current and the next logical day so that the widget turns the page at `day_start` by itself. For this, native code holds one alarm of its own for the next `day_start`; it is set again after it fires, when `day_start` changes, and on every native trigger of REM-007, because a restart removes it.
- Limit: at target 37 an update whose pictures need more than 6 bytes for each pixel of the widget throws `IllegalArgumentException`; the widget uses text and vector icons only. [Verified: https://developer.android.com/about/versions/17/behavior-changes-17, fetched 2026-12-23]
- Accept: with the app stopped, ticking a task on the widget strikes it through within 1 second and the task is done when the app is next opened; at `day_start` the widget shows the next day's rows without the app having run, also when the phone was restarted the evening before.
- Basis: Glance creates the class behind a checkbox by its name, and its own shrinker rule keeps the class but not the constructor. A release build therefore needs a rule for the constructor; without it the box looks ticked and nothing is stored. The Accept line is checked on a release build. [Verified: lab app on API 31 and 36, `NoSuchMethodException` in the device log, 2026-12-22]
- iPhone: see CAP-018. [Verified: exploration report §4.3]

**AND-010** · M3 · android — The Quick Settings tile is a `TileService` that opens the activity on quick-add through a pending intent. The share target is an intent filter for `ACTION_SEND` with `text/plain`, handled with the `receive_sharing_intent` package. The app accepts no routing information from an external intent other than this fixed set: quick-add, quick-add with shared text, open item by id, open Today.
- Accept: an intent carrying an unknown route extra opens Today and logs the refusal; sharing text from another app opens quick-add pre-filled.
- iPhone: see CAP-015 and CAP-016. [Unverified: Phase 2 spike LTR-004]
- Basis: release builds of the pinned Flutter version ignore engine routing extras from external intents. [Verified: Flutter 3.50 release notes and announcement post, fetched 2026-11-29; sources listed in chapter 15] The pending-intent requirement for tiles on recent Android versions is from recall. [Unverified: confirmed when the tile is built in M3]

## 9.4 Staying alive

**AND-011** · M1 · android — The app asks to be exempt from battery optimisation only if the self-test fails or the phone holds the app back in the background (the fourth condition of REM-016), and explains why before opening the system's list of battery-optimised apps (`ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`), which needs no permission of its own. It runs no foreground service for reminders: alarm-clock alarms are delivered in Doze without one. [Verified: `setAlarmClock` behaviour, exploration report §4.1]
- Accept: on a clean reference phone the app holds no foreground service at any time; the Doze tests of SPK-001 pass without the exemption.
- iPhone: not applicable; there is no user-facing battery exemption. [Inferred: no equivalent in the research]

**AND-012** · M1 · android — Background work uses one Kotlin worker class on androidx WorkManager, which starts a headless Flutter engine on `headlessMain` with a reason: `drain` (expedited, on demand, REM-011; when the system's quota for expedited work is used up it runs as ordinary work), `maintenance` (once a day near `day_start`: pass, purge of old rows in both stores, from M3 widget rows), or `backup` (M4, once a day, SAF-003). Drains form one unique chain: a request made while a drain is running is appended, never dropped, and the headless engine calls `headlessDone()` only after `readInbox()` has returned nothing. No third-party background plugin is used. None of these jobs is needed for a reminder that already has a `run_state` row to fire on time.
- Accept: with the worker disabled in a test build, ledger updates and backups are delayed and every reminder already synced still fires on time.
- iPhone: mechanism: background app refresh for maintenance and backup, at the system's discretion. Limit: not guaranteed daily. Fallback: the same work runs on app launch. [Unverified: Phase 2 spike LTR-003]

**AND-013** · M1 · android — Distribution in Phase 1: a signed release package for the `arm64-v8a` processor type, installed over ADB on the author's phone, built by CI from a tagged commit, with the signing key held outside the repository. No store listing.
- Accept: the CI release job produces a signed package whose signature verifies with `apksigner verify`, and its SHA-256 is printed in the job summary.
- iPhone: distribution through TestFlight in Phase 2. [Unverified: TestFlight rules not confirmed on the pages fetched; Phase 2 prerequisite]
