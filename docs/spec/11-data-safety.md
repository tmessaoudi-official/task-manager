# 11. Data safety and privacy

Phase 1 has no sync, so the phone holds the only copy of the user's data. Backup is therefore part of the product, not an extra.

## 11.1 Export and backup

**SAF-001** · M1 · both — The user can export all their data at any time from Settings → Data → Export. The export is one file, encrypted with a password the user chooses, handed to the system share sheet or saved where the user chooses in the system's save dialog. Export works with no network.
- Accept: exporting a database of 2,000 items produces one file in under 5 seconds on the reference phone, and that file restores to an identical database (SAF-005).

**SAF-002** · M1 · both — Backup file format, version 1. File name `nagdone-YYYYMMDD-HHMM.ndbak` (local time). Layout: the 4 bytes `NDBK`; 1 byte format version (`1`); 16 bytes salt; 4 bytes Argon2id operations limit and 4 bytes memory limit in KiB, little-endian; the 24-byte header of an XChaCha20-Poly1305 secret stream; then the stream in chunks of 64 KiB of plaintext, the last one tagged final; then, as the last 32 bytes of the file and not part of the stream, the unkeyed BLAKE2b-256 hash of everything before them. Each chunk is 17 bytes longer than its plaintext and has the ordinary message tag unless it is the last. The first chunk is bound to the 53 bytes before it, which are its additional data, so that nobody can change the version or the limits of a file unnoticed; the others carry none. The four letters at the start, the version byte and the hash at the end keep their place and meaning in every later version, so that an old app can always tell a newer file from a damaged one. The key is derived with Argon2id, using the stored salt and limits, from the UTF-8 bytes of the password exactly as typed (written by the app as 3 operations and 65,536 KiB). The plaintext is the gzip compression of one UTF-8 JSON document:

```json
{
  "format": 1,
  "schema_version": 1,
  "app_version": "1.0.0",
  "exported_at": 1796205600000,
  "tables": {
    "projects": [ { "id": "…", "name": "…" } ],
    "items": [],
    "reminder_runs": []
  }
}
```

`tables` holds every row, including soft-deleted ones, of every table marked "Exported: yes" in chapter 2, section 2.2, with column names as in `schema.sql`, plus the rows of `settings` whose scope is `user`. Nothing from the native store is exported. All tables are read in one read transaction; the rows of a table are ordered by `id`; every column is present, an empty one as `null`.
- Accept: a small command-line tool in `tools/` (written in M1) decrypts a backup with the password and prints the JSON, and its output for the seeded test database matches a stored reference file byte for byte after key sorting (the test fixes `exported_at` and `app_version`).
- Why a hash at the end: a wrong password and a damaged byte make the first chunk fail in the same way, so without it the app could not say which of the two happened (SAF-005). It is not a protection against tampering; the stream's own authentication is.
- Why these primitives: all are provided by the `sodium` package (libsodium) on Android and iOS. [Verified: https://pub.dev/packages/sodium, fetched 2026-11-29; its generic hash, `GenericHash`, 2026-12-21] The parameter values are this spec's choice. [Speculative: sized for a phone; revisited if key derivation exceeds 2 seconds on the reference phone]

**SAF-003** · M4 · differs — Automatic backup. When the `backup_enabled` setting is `true`, a daily background job writes a backup file to the folder the user chose, using the stored backup password. Setting it up takes three steps on one screen: choose a folder, choose a password (typed twice), confirm the warning of SAF-006. The folder is chosen with the system folder picker and the grant is persisted. A first backup is written immediately so that a wrong folder fails in front of the user.
- Accept: with backup enabled and the app not opened for two days, the folder contains a file dated each day; each restores correctly.
- iPhone: mechanism: a folder bookmark in Files and background refresh. Limit: timing at the system's discretion. Fallback: a backup on app launch whenever the last good one is older than 24 hours. [Unverified: Phase 2 spike LTR-006]
- Basis: persisted folder grants and creating files in a granted folder are documented for the Storage Access Framework. [Verified: https://developer.android.com/training/data-storage/shared/documents-files, fetched 2026-11-29] Whether the grant and the background write survive a reboot on the reference phone is settled by SPK-007.

**SAF-004** · M4 · both — Retention and warnings. After each successful automatic backup, automatic backup files beyond the newest `backup_keep` (default 14) are deleted; files not created by the automatic job are never deleted. Every attempt is recorded in `backup_log`. A banner on Today appears when backup is enabled and the last successful backup is more than 3 days old, or when the last attempt failed because the folder is no longer reachable; it names the cause and offers "Fix". When backup is not enabled and the database holds more than 20 items, the app suggests enabling it, once.
- Accept: revoking the folder grant makes the next attempt fail, writes a `backup_log` row with `backup_log.ok` = 0 and shows the banner; after 16 daily backups the folder holds 14 automatic files.

**SAF-005** · M1 · both — Restore. From Settings → Data → Restore, the user picks a backup file and types its password once. The app validates the file completely before touching anything, in this order: magic bytes; the hash at the end, where a difference or a file that is too short means "This file is damaged"; format version, where a higher one means "This file was made by a newer version of Nagdone"; the two key-derivation limits, refused above 10 operations or 1,048,576 KiB, so that a crafted file cannot exhaust the phone, and below the values that version 1 writes, with "This file is damaged"; authentication of every chunk, where a failure means "Wrong password"; JSON shape; `schema_version` not higher than the app's; every row against the schema's constraints in a temporary database, created at the file's own schema version and then migrated there with the ordinary migrations; a `settings` row of scope `device` is refused. Last, every migrated row is read through the domain layer, which refuses what the schema cannot see: a date or time that does not exist, from M2 a rule outside REC-002, a setting that DAT-011 rejects, a breach of DAT-010. Only then, after a confirmation that names how many items will be replaced, and with no other pass or drain running, it: (1) drains the action inbox into the old data and then empties the native store with `resetStore()`, so that no old action or alarm can touch the restored data; (2) writes the local copy of DAT-007, then in one transaction replaces the contents of all exported tables with the migrated rows, of `settings` only the rows of scope `user`, clears `applied_actions` and rebuilds the search index; (3) runs a full pass, from M3 `setWidgetRows()` and from M4 `setMomentIndex()`. If step 2 fails, the old data is still there and step 3 arms it again.
- Accept: a stored backup of every released version restores; a file that holds a due date of 31 February or, from M2, the rule `FREQ=HOURLY` is refused; restoring the export of a seeded database into a fresh install yields equal row counts and equal content hashes per table, compared before the pass of step 3; a file with one flipped byte, anywhere, is refused with "This file is damaged", an intact file with another password with "Wrong password", and in both cases the existing data is untouched; a restore made while a Done from a notification is still waiting to be drained does not complete the restored task.

**SAF-006** · M1 · both — The backup password is at least 8 characters and not one of the 10,000 most common passwords, a list that ships with the app: whoever holds the file can try those in minutes. [Verified: 0.056 s per try with the limits of SAF-002 on a build machine] A refusal says why and offers a password of five random words. Every password that will encrypt a file is typed twice, with a control that shows it, because a slip would only be noticed when the backup is needed. The app states, before the first export and when automatic backup is set up: "If you forget this password, the backup cannot be opened. Nobody can recover it." For automatic backup the password is stored on the phone in the platform's hardware-backed secure storage, through `flutter_secure_storage`; for manual export it is asked each time and not stored unless automatic backup is on.
- Accept: the password never appears in the app database, the native store, logs or the "Copy details" report; two different entries are refused, and so is `12345678`; from M4, changing the stored password affects only later files.

**SAF-007** · M1 · both — After a restore, device-scope settings keep this phone's values, which are the defaults on a fresh install; permissions are checked again, and the user is taken through the permission and self-test screens of onboarding (UIX-013), whatever `onboarding_done` says, because a new phone may not have granted them. A permission that is already granted is shown as granted.
- Accept: restoring on a fresh install ends on the permission screen, and after granting, every reminder due in the next 14 days has a `run_state` row and the alarms are those REM-005 prescribes.
- Basis: on Android 14 and later a fresh install starts with the exact-alarm permission denied, and so does a phone set up from another phone's backup. [Verified: exploration report §4.1, citing https://developer.android.com/about/versions/14/changes/schedule-exact-alarms]

**SAF-008** · M3 · both — Readable export. Settings → Data also offers "Export as readable files (not encrypted)": a zip holding `data.json` (the same JSON document as SAF-002) and one Markdown file per note. It shows a warning that the files are not protected. This is for moving to another tool, not for backup.
- Accept: the zip of a database with three notes holds `data.json` and three `.md` files whose content equals the note bodies.

## 11.2 Protection on the phone

**SAF-009** · M1 · differs — Both database files live in the app's private storage, which other apps cannot read and which the system encrypts at rest when the phone has a screen lock. The app adds no database encryption of its own in Phase 1. System backup of app data is switched off (AND-002) so that the only copies are the ones the user makes.
- Accept: `adb backup` and device-to-device transfer carry no app data; on a non-rooted phone `run-as` from another package cannot read the files.
- iPhone: files are stored with the "complete until first user authentication" protection class so that reminders can be handled while the phone is locked. [Unverified: protection class behaviour from recall; Phase 2 spike LTR-002]

**SAF-010** · M1 · both — Notification privacy. Reminder notifications show their title and text by default, also on the lock screen, where the phone's own setting can hide them. The app's setting "Hide titles in notifications" replaces the title with "Reminder" and the text with the due time alone (from M3 followed by "Note attached" where ADP-040 applies), whether or not the phone is locked. It does not depend on the lock, because the system hides a private notification only when the user has chosen so in the phone's settings, and a notification posted before the phone was locked would keep its title. [Verified: `NotificationLockscreenUserManagerImpl.needsRedaction`, Android 14 source, read 2026-12-21]
- Accept: with the setting on, a fired reminder shows "Reminder" and the due time, no project and no title, both on the lock screen and in the open shade, and the Done button still works.

**SAF-011** · M1 · both — The app collects nothing. No analytics, no crash reporting, no advertising identifier, no remote configuration. Diagnostic information leaves the phone only when the user copies and sends it (UIX-018), and it contains no item titles or bodies.
- Accept: a dependency audit in CI fails when a package that declares `android.permission.INTERNET` or an analytics SDK is added; the "Copy details" text of a forced error contains no seeded title.

**SAF-012** · M1 · both — Ready for end-to-end encrypted sync later (decision D9) without a data migration: ids are random and carry no meaning, ordering uses opaque sort keys, and search is a local index. Nothing in Phase 1 implements encryption for sync.
- Accept: a review checklist item in the Phase 1 exit report confirms that no column other than ids, timestamps, foreign keys and enumerated values would have to be readable by a server, apart from the three that the sync rules of LTR-007 compare, which Phase 4 must replace by keyed hashes: `tags.name`, `moments.label` and `note_suggestions.line_hash`.
