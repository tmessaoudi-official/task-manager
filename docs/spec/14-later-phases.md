# 14. Later phases

Phases 2 to 4 are described at interface level only: what each will add, what Phase 1 already guarantees so that it can be added, and which questions must be answered first. Each gets its own full spec before it is built. Nothing here is a commitment to dates.

## 14.1 Phase 2: iPhone, sync, desktop

**LTR-001** · P2 · differs — The iPhone app is the first milestone of Phase 2. It reuses all Dart code and adds the Swift side of the plugin package. It is done when the parity rule of IOS-004 holds.
- Accept: the Phase 2 spec opens with the results of spikes LTR-002 to LTR-006 and a parity table covering every Phase 1 requirement ID.
- iPhone: prerequisites in IOS-003; build chain in IOS-002. [Verified: user ruling 2026-11-29, iPhone built first in Phase 2]

**LTR-002** · P2 · differs — Spike: sharing the native store between the iPhone app and its widget extension, and file protection while the phone is locked.
- Accept: a written result states the storage location, the locking rule between the two processes, and the protection class, each demonstrated on the test iPhone.
- iPhone: this spike is iPhone-only. [Unverified: App Group containers and protection classes from recall]

**LTR-003** · P2 · differs — Spike: iPhone notification behaviour. Handling an action in the background, including after the user force-quit the app; scheduling and removing notifications from the action handler; a different sound per notification; reading delivered notifications on launch; calendar-based triggers across a zone change; which blocked-delivery conditions the app can detect; a chain of seven pre-scheduled fires within the 64 budget.
- Accept: a written result answers each of the seven points with a test on the test iPhone, and every iPhone line in chapter 3 marked Unverified is updated to Verified or rewritten.
- iPhone: this spike is iPhone-only. [Inferred: the questions are the gaps listed in chapter 10, section 10.4]

**LTR-004** · P2 · differs — Spike: iPhone capture surfaces. Share extension limits, Control Center and Lock Screen controls, the Action button.
- Accept: a written result states for each surface whether it can open quick-add, and the share extension's fallback is confirmed or replaced.
- iPhone: this spike is iPhone-only. [Unverified: not researched]

**LTR-005** · P2 · differs — Spike: Moments on iPhone. A Shortcuts personal automation on Bluetooth connect running an app action in the background without confirmation; whether disconnect can be a trigger; whether the setup can be offered as a ready-made shortcut link.
- Accept: a written result with a recording of a Moment firing with the app closed, or a statement that it cannot and what replaces it.
- iPhone: this spike is iPhone-only. [Verified: Bluetooth automations can run automatically, https://support.apple.com/guide/shortcuts/apdfbdbd7123/ios; the rest is open]

**LTR-006** · P2 · differs — Spike: background backup to a Files folder, and read access to calendar events.
- Accept: a written result with a backup written by a background task on the test iPhone, and the permission prompt shown for calendar access.
- iPhone: this spike is iPhone-only. [Unverified: not researched]

**LTR-007** · P2 · both — Sync between the user's devices through a self-hosted server on a private network (decision D3). Interface that Phase 1 guarantees: every exported table of `schema.sql` has a text id, soft deletes, an `updated_at` instant and deferrable foreign keys (DAT-002); native code never writes the app database (DAT-006); the result of SPK-006 says whether a one-time re-write of existing rows is needed. The Phase 2 spec defines the conflict rule per table, the server schema, authentication and what happens to `reminder_runs` created on two devices for the same occurrence.
- Accept: the Phase 2 spec contains a table-by-table conflict rule and a migration test that switches a populated Phase 1 database to sync without data loss.

**LTR-008** · P2 · both — Desktop app for Ubuntu, packaged as `.deb` (decision D13), sharing the Dart code and the data through sync. Reminders on the desktop need a resident scheduler because the desktop has no store of scheduled notifications.
- Accept: the Phase 2 spec contains the desktop reminder design and a statement of which phone-only features (Moments, widget, tile) have no desktop counterpart.
- Basis: resident scheduler need. [Verified: exploration report §4.2]

**LTR-009** · P2 · both — A local tool server on the desktop that lets an AI assistant on the same machine read and add tasks, with no cloud service involved. The assistant is whatever the user already runs on that machine; Nagdone ships none and pays for none (ruling R8).
- Accept: the Phase 2 spec lists the tools exposed, each mapped to a domain operation of Phase 1, and the confirmation rule for writes.

**LTR-010** · P2 · both — Two-way calendar sync with one provider. Decision D4, which provider comes first, is open and is taken when the Phase 2 spec is written. Phase 1 only reads busy time from the phone's own calendar (INS-009).
- Accept: decision D4 is recorded in the plan's decisions log before the Phase 2 calendar chapter is written.

## 14.2 Phase 3: assistance

**LTR-011** · P3 · differs — Optional on-phone model. No feature of any phase sends the user's data to a paid or remote AI service, and no feature requires a model (ruling R8). Phase 3 may add a model that runs on the phone itself, at no cost per use, on phones that provide one, for three things: free-text capture beyond the grammar of chapter 4, breaking a task into steps, and a weekly summary in words. Each of them is off by default, absent on a phone without a suitable model, and never the only way to do something: the deterministic parser and the rules of chapter 16 stay the default and the offline path. Interface that Phase 1 guarantees: every such feature produces the same `Draft` object as the quick-add parser, or a list of them, and nothing is saved without the user's confirmation.
- Accept: the Phase 3 spec opens with a research result that names the on-phone model interface, the phones that have it, its licence terms and its cost, each with a source; if the cost is not zero or no such interface qualifies, this requirement is dropped and nothing else in the spec changes. Phase 1 code has no dependency on it.
- iPhone: mechanism: the platform's own on-phone model, if one is offered to apps at no cost. Limit: not researched. Fallback: the feature is absent. [Unverified: on-phone model availability on Android and on iPhone is from recall, not from a source read for this spec; the research result above settles it]

**LTR-012** · P3 · both — A paid option for hosted sync (decision D12), with the app itself remaining free and open source. No assistance feature is ever part of a paid option (ruling R8).
- Accept: the Phase 3 spec states what is paid, what stays free, and that self-hosting remains possible.

**LTR-013** · P3 · both — Voice capture: speech to text feeding the quick-add field.
- Accept: the Phase 3 spec states whether recognition runs on the phone and what happens offline.

**LTR-014** · P3 · both — Attachments and images on tasks and notes.
- Accept: the Phase 3 spec defines storage, size limits and how attachments travel in backup and sync.

## 14.3 Phase 4: reach

**LTR-015** · P4 · both — End-to-end encrypted sync (decision D9), building on SAF-012.
- Accept: the Phase 4 spec defines key handling, device enrolment and recovery.

**LTR-016** · P4 · both — Flatpak packaging for the desktop app, location-based Moments, hard deadlines distinct from due dates, and sharing a project with another person are candidates for Phase 4, ranked when Phase 3 ends.
- Accept: each candidate has a one-page proposal with its cost and its effect on the data model before any is scheduled.
