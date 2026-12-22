# 15. Version pins

This is the only place in the spec where versions are written. All were read from their source pages on 2026-11-29. Pins age: SPK-004 re-reads every row before the first line of product code, and each milestone start re-reads any row older than 30 days.

## 15.1 Toolchain

| Item | Pin | Evidence |
|---|---|---|
| Flutter | 3.50.1 (stable); fallback line 3.47.9 if SPK-004 finds a blocking package | [Verified: Flutter release notes and "What's new in Flutter 3.50", https://flutter.dev/blog/whats-new-in-flutter-3-50 and https://docs.flutter.dev/release/release-notes] |
| Dart | 3.14 (bundled with Flutter 3.50) | [Verified: same pages] |
| Android Gradle Plugin / Gradle / Kotlin Gradle Plugin | 9.3.1 / 9.5.0 / 2.4.20 | [Verified: Flutter 3.50 defaults, same pages] |
| Java | 17 | [Verified: same pages] |
| compileSdk / targetSdk | 36 / 36 | [Verified: same pages; the store requires target 36, exploration report §4.1] |
| minSdk | 31 | [Speculative: this spec's choice, AND-001; Flutter's own minimum is 24] |
| Material widgets | `material_ui` 1.11.1, not the in-SDK library | [Verified: the in-SDK Material and Cupertino libraries are deprecated in 3.50, same pages; https://pub.dev/packages/material_ui] |

Plugins must use the Kotlin support built into the Android Gradle Plugin; a plugin that still applies the separate Kotlin plugin will fail on the next major Gradle plugin version. [Verified: Flutter 3.50 release notes] SPK-004 checks each package below for this.

## 15.2 Packages used in Phase 1

| Package | Pin | Used for | Evidence |
|---|---|---|---|
| `drift` / `drift_dev` | 2.35.4 / 2.35.3 | App database | [Verified: https://pub.dev/packages/drift] |
| `sqlite3` | 3.9.2 | Bundled SQLite with full-text search; replaces the older `sqlite3_flutter_libs` | [Verified: https://drift.simonbinder.eu/platforms/] |
| `flutter_riverpod` / `riverpod_annotation` / `riverpod_generator` | 3.5.0 / 4.0.8 / 4.0.10 | State | [Verified: pub.dev pages, published 23 days before the read] |
| `go_router` | 18.1.4 | Navigation | [Verified: https://pub.dev/packages/go_router; "considered feature-complete", fixes continue] |
| `pigeon` | 30.0.4 | Generated Dart–Kotlin–Swift contract | [Verified: https://pub.dev/packages/pigeon] |
| `timezone` | 0.11.2 | Zone rules for REM-002 | [Verified: pub.dev page] |
| `rrule` | 0.2.18 | Recurrence expansion behind REC-008; supports Monday week start only | [Verified: https://pub.dev/packages/rrule] |
| `uuid` | 4.6.0 | Version 7 ids | [Verified: pub.dev page] |
| `intl` | 0.20.3 | Dates, numbers, translations | [Verified: pub.dev page] |
| `sodium` | 4.1.5+1 | Backup encryption | [Verified: https://pub.dev/packages/sodium] |
| `flutter_secure_storage` | 11.2.0 | Backup password | [Verified: pub.dev page] |
| `permission_handler` | 13.0.2 | Runtime permission requests | [Verified: pub.dev page] |
| `file_picker` | 13.4.1 | Choosing a backup file to restore, and the save dialog of an export | [Verified: pub.dev page] |
| `share_plus` | 13.3.1 | Handing an export to the share sheet | [Verified: pub.dev page] |
| `receive_sharing_intent` | 1.9.0 | Share target (M3) | [Verified: https://pub.dev/packages/receive_sharing_intent] |
| `quick_actions` | 1.1.1 | App icon shortcuts (M3) | [Verified: https://pub.dev/packages/quick_actions] |
| `flutter_markdown_plus` | 1.0.12 | Rendering notes (M3) | [Verified: pub.dev page; named as the replacement on the discontinued `flutter_markdown` page] |
| Jetpack Glance | 1.2.0 | Widget (M3), in Kotlin | [Verified: https://developer.android.com/jetpack/androidx/releases/glance, stable dated 2026-08-26] |
| androidx WorkManager | pinned during SPK-004 | Headless worker | [Unverified: version page not read on 2026-11-29] |

## 15.3 Considered and not used in Phase 1

| Package | Why not |
|---|---|
| `flutter_local_notifications` 23.0.4 | Notifications must be posted and re-armed with no Dart running; the plugin package does this in Kotlin (chapter 3). |
| `workmanager` 0.10.10 | The headless job is started from Kotlin, when no Dart is running to register it (AND-012). |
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
| Sync client | `powersync` 1.18.0 or later for raw tables; the drift bridge `drift_sqlite_async` is in beta | [Verified: https://docs.powersync.com/client-sdks/advanced/raw-tables.md and https://docs.powersync.com/client-sdks/orms/flutter-orm-support] |
| Server | Postgres 18 with an identity provider, self-hosted | [Verified: exploration report §7] |
| iPhone tools | Xcode 27.2 needs macOS Tahoe 26.6 or later | [Verified: https://developer.apple.com/support/xcode/] |
| iPhone alarms | AlarmKit, iOS 26.0 and later | [Verified: https://developer.apple.com/documentation/alarmkit/scheduling-an-alarm-with-alarmkit.md] |
