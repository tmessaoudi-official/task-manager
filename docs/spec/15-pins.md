# 15. Version pins

This is the only place in the spec where versions are written. They were first read from their source pages on 2026-11-29. Sections 15.1 and 15.2 were read again on 2026-12-22 for SPK-004, which builds them together in one release package; section 15.3 was not, and pub.dev has newer versions of some of its packages: evidence marked "SPK-004" means that build ([docs/spikes/SPK-004.md](../spikes/SPK-004.md)). Pins age: each milestone start re-reads any row older than 30 days.

## 15.1 Toolchain

| Item | Pin | Evidence |
|---|---|---|
| Flutter | 3.50.4 (stable); no package needed the fallback line 3.47.9 | [Verified: SPK-004; release notes at https://docs.flutter.dev/release/release-notes] |
| Dart | 3.14.4 (bundled with Flutter 3.50.4) | [Verified: SPK-004] |
| Android Gradle Plugin / Gradle / Kotlin Gradle Plugin | 9.3.1 / 9.5.0 / 2.4.20 | [Verified: Flutter 3.50 defaults, SPK-004] |
| Java | 17 | [Verified: SPK-004, in CI; the same build also passes with 21] |
| compileSdk / targetSdk | 37 / 37, Android 17 | [Verified: SPK-004 for compileSdk; `permission_handler` and `receive_sharing_intent` do not build against 36.] Target 37 since 2026-12-23, on the user's word: the reference phone runs Android 17, and its tests count only for the target we ship. The store requires 36, exploration report §4.1. [Unverified: target 37 on the emulators, run of 2026-12-23; if Flutter or a package breaks there, back to 36] |
| minSdk | 31 | [Speculative: this spec's choice, AND-001; Flutter's own minimum is 24] |
| Material widgets | `material_ui` 1.14.0, not the in-SDK library | [Verified: the in-SDK Material and Cupertino libraries are deprecated in 3.50, "What's new in Flutter 3.50", https://flutter.dev/blog/whats-new-in-flutter-3-50; https://pub.dev/packages/material_ui] |

Plugins must use the Kotlin support built into the Android Gradle Plugin; a plugin that still applies the separate Kotlin plugin will fail on the next major Gradle plugin version. [Verified: Flutter 3.50 release notes] Every package below builds with `android.builtInKotlin=true` and `android.newDsl=true`, which the Flutter template still sets to false. [Verified: SPK-004] With them, a Kotlin test names `kotlin-test-junit5` and its version itself: the plain `kotlin-test` no longer picks its JUnit half. [Verified: SPK-004]

## 15.2 Packages used in Phase 1

| Package | Pin | Used for | Evidence |
|---|---|---|---|
| `drift` / `drift_dev` | 2.36.0 / 2.36.0 | App database | [Verified: https://pub.dev/packages/drift] |
| `sqlite3` | 3.9.3 | Bundled SQLite with full-text search; replaces the older `sqlite3_flutter_libs` | [Verified: https://drift.simonbinder.eu/platforms/] |
| `flutter_riverpod` / `riverpod_annotation` / `riverpod_generator` | 3.5.0 / 4.0.8 / 4.0.10 | State | [Verified: pub.dev pages; 3.5.0 was published on 2026-11-06] |
| `go_router` | 18.2.1 | Navigation | [Verified: https://pub.dev/packages/go_router; "considered feature-complete", fixes continue] |
| `pigeon` | 31.1.0 | Generated Dart–Kotlin–Swift contract | [Verified: https://pub.dev/packages/pigeon] |
| `timezone` | 0.11.2 | Zone rules for REM-002, from `latest_all.dart`, whose own conversion replaces `TZDateTime(zone, …)`; holds no clock changes after 2037 | [Verified: pub.dev page] |
| `uuid` | 4.7.0 | Version 7 ids | [Verified: pub.dev page] |
| `intl` | 0.20.3 | Dates, numbers, translations | [Verified: pub.dev page] |
| `sodium` | 4.1.5+3 | Backup encryption | [Verified: https://pub.dev/packages/sodium] |
| `flutter_secure_storage` | 11.2.0 | Backup password | [Verified: pub.dev page] |
| `permission_handler` | 13.1.1 | Runtime permission requests | [Verified: pub.dev page] |
| `file_picker` | 13.6.3 | Choosing a backup file to restore, and the save dialog of an export. After saving, it returns the path of a content address without its provider, so the app cannot open the file again through it ([SPK-004](../spikes/SPK-004.md)) | [Verified: pub.dev page] |
| `share_plus` | 13.3.1 | Handing an export to the share sheet | [Verified: pub.dev page] |
| `receive_sharing_intent` | 1.9.0 | Share target (M3) | [Verified: https://pub.dev/packages/receive_sharing_intent] |
| `quick_actions` | 1.1.1 | App icon shortcuts (M3) | [Verified: https://pub.dev/packages/quick_actions] |
| `flutter_markdown_plus` | 1.1.0 | Rendering notes (M3) | [Verified: pub.dev page; named as the replacement on the discontinued `flutter_markdown` page] |
| Jetpack Glance | 1.2.0 | Widget (M3), in Kotlin | [Verified: https://developer.android.com/jetpack/androidx/releases/glance, stable dated 2026-08-26] |
| androidx WorkManager | 2.12.0 | Headless worker | [Verified: SPK-004] |
| androidx core-ktx | 1.20.0 | Notifications and file access in Kotlin | [Verified: SPK-004] |
| `kotlin-test-junit5` / `junit-platform-launcher` | 2.4.20 / the version the first one brings | Kotlin unit tests, not in the app | [Verified: six tests ran with them on 2026-12-27] |

## 15.3 Considered and not used in Phase 1

| Package | Why not |
|---|---|
| `flutter_local_notifications` 23.0.4 | Notifications must be posted and re-armed with no Dart running; the plugin package does this in Kotlin (chapter 3). |
| `workmanager` 0.10.10 | The headless job is started from Kotlin, when no Dart is running to register it (AND-012). |
| `rrule` 0.2.18 | It passes `corpus/recurrence.tsv` behind REC-008, but validation, zones, end dates and the anchor are our code either way, and 73 lines replace the rest ([SPK-005](../spikes/SPK-005.md)). |
| `home_widget` 0.10.0 | The widget reads the native store directly; kept as the fallback of SPK-008. |
| `flutter_blue_plus` 2.3.16 | Moments need two system broadcasts and the list of paired devices, not a Bluetooth stack. |
| `device_calendar` 4.3.3 | Last published two years before the read; busy time is read through one native call (AND-005). |
| `flutter_markdown` 0.7.7+1 | Discontinued. [Verified: notice on its pub.dev page] |
| `cryptography` 2.9.0 | Twelve months without a release at the time of the read; `sodium` covers the need. |
| `fractional_indexing_dart` 1.0.7 | Sort keys are about sixty lines of domain code with their own tests (DAT-009). |
| `speech_to_text` 7.5.0 | Voice capture is Phase 3 (LTR-013). |

## 15.4 Later phases

| Item | Note | Evidence |
|---|---|---|
| Sync client | `powersync` 1.18.0 or later for raw tables; 2.6.5 tested, runs without Flutter ([SPK-006](../spikes/SPK-006.md)); the drift bridge `drift_sqlite_async` is in beta | [Verified: https://docs.powersync.com/client-sdks/advanced/raw-tables.md and https://docs.powersync.com/client-sdks/orms/flutter-orm-support] |
| Server | Postgres 18 with an identity provider, self-hosted | [Verified: exploration report §7] |
| iPhone tools | Xcode 27.2 needs macOS Tahoe 26.6 or later | [Verified: https://developer.apple.com/support/xcode/] |
| iPhone alarms | AlarmKit, iOS 26.0 and later | [Verified: https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit.md] |
