# 5. Tasks, notes and recurrence

## 5.1 Tasks

**TSK-001** · M1 · both — A task has a title (required), a Markdown body, a project or the Inbox, tags, a priority, a due (none, a date, or a date and time), an estimate, a nag level, reminders and an optional future-self message. Only the title is required.
- Accept: a task saved with only a title has status `open`, priority 4, no due, the default nag level and no reminder.

**TSK-002** · M1 · both — Completing a task sets its status to `done`, stamps `items.completed_at`, records a `completed` event and ends its live runs (REM-020). An "Undo" is offered for 5 seconds; undo restores the task and its runs exactly as they were and records nothing. Reopening a done task later sets it back to `open`, clears `items.completed_at` and records a `reopened` event; the ended runs keep their outcome until the pass that follows, which makes live again, or creates, what REM-003 asks for.
- Accept: complete then undo leaves the task open, its run `live` and no event recorded; completing it after its reminder has fired and reopening it an hour later records `completed` and `reopened` events and leaves the ended run as it was; completing it before the reminder and reopening it, still before, makes the same run live again; if its reminder was removed or its due cleared or moved into the past in between, nothing fires.

**TSK-003** · M1 · both — Dropping a task sets its status to `dropped` and records a `dropped` event. Dropped tasks are hidden from Today, Inbox and Upcoming, listed under Browse → Dropped, and can be reopened; completed tasks are listed the same way under Browse → Done, newest first. Dropping is distinct from deleting: a dropped task stays in history and in insight.
- Accept: a dropped task is absent from Today, present under Dropped, and its live run ends as `released` if its reminder had already fired, otherwise as `cancelled` (NAG-013).

**TSK-004** · M1 · both — A task can have sub-tasks one level deep. A sub-task is a full task with its own due and reminders, shown indented under its parent and in Today on its own due date. Completing or dropping a parent that has open sub-tasks asks "Complete the N open sub-tasks too?", or "Drop …", with Yes and No. After No, and after a completion that has no screen to ask on (a notification button, from M3 the widget), the sub-tasks stay open and are listed as ordinary rows that name their parent. Deleting a parent, or moving it to another project, takes all its sub-tasks along, whatever their status, in one undoable action; restoring it brings back those deleted with it (the same `items.deleted_at`). Moving a sub-task alone to another project, or restoring one whose parent is still deleted, detaches it from its parent. A sub-task cannot have sub-tasks.
- Accept: the sub-task editor has no "add sub-task" control; completing a parent with two open sub-tasks and answering Yes completes all three in one undoable action, answering No leaves two open rows that name it; Done from the parent's notification behaves as No; deleting a parent with one open and one done sub-task and restoring it brings back all three.

**TSK-005** · M1 · both — Projects are a flat list with a name, compared as tag names are (TSK-006), and one of nine colours. The project screen lists its open tasks in manual order. A project can be archived: it disappears from pickers and its open tasks and its notes stay visible only under Browse → Archived projects; their reminders still fire, because only a decision on the task ends them (PRD-002). `#name` in quick-add that matches an archived project brings it back on save; the preview says so, and Undo archives it again. Deleting a project asks whether to move its items to the Inbox or delete them with it.
- Accept: archiving a project with three open tasks removes them from Today and Upcoming; unarchiving brings them back; a reminder of one of them, due while the project is archived, fires; capturing "paint wall #garden" with "Garden" archived shows "Garden will be unarchived" and does so on save.

**TSK-006** · M1 · both — Tags are single words, unique without regard to case, `É` and `é` included; accents count. Names are compared in Dart after `toLowerCase()`, because the database only folds unaccented letters; its unique index is a second net. Giving a tag a name that is in use is refused with a message. Renaming a tag renames it everywhere. Deleting a tag removes it from all items after confirmation.
The tag screen lists its open tasks in manual order.
- Accept: creating `@Urgent` when `@urgent` exists, or `@École` when `@école` exists, reuses the existing tag.

**TSK-007** · M1 · both — Changing a task's due date or time records a `rescheduled` event with the old and new values, moves its relative reminders with it, and ends and recreates the affected runs (REM-020, REM-003). If step 0 of a live run had already fired, that run ends as `moved`; otherwise as `cancelled`.
- Accept: moving a task from today 15:00 to tomorrow 15:00 before 15:00 yields a `cancelled` run and a new live run; doing it at 15:20 yields a `moved` run.

**TSK-008** · M1 · both — Today lists, in this order: overdue tasks (due before today, oldest first), tasks due today with a time (by time), tasks due today all day (by priority, then manual order), tasks with an unanswered reminder (not due, or due later, with a live run whose `reminder_runs.scheduled_at` is past; oldest first), and tasks completed today (collapsed). A task appears once, in the first group that fits. "Today" is the logical day of DAT-008: a timed due belongs to the logical day that contains its instant, an all-day due to its date. Every list and count that sorts by day uses the same rule. A task whose reminder has fired and whose run is live is marked with a bell.
- Accept: a seeded database with one task per group renders the five groups in that order; at 02:00 with the default day start, yesterday's tasks are still under "today"; a task due tomorrow at 00:30 is listed this evening.

**TSK-009** · M1 · both — Inbox lists open tasks and notes that have no project, newest first. Upcoming lists open tasks with a due date after today, grouped by day for the next 7 days and then by week, with recurring tasks shown once at their current occurrence.
- Accept: a new capture with no project appears at the top of Inbox; assigning a project removes it from Inbox.

**TSK-010** · M1 · both — Swipe actions on a task row: swipe right completes; swipe left opens Reschedule with one-tap choices Today, Tomorrow, This weekend (the coming Saturday; hidden on Saturday and Sunday), Next week (the first day of next week, as in CAP-004) and Pick a date. Each changes the date and keeps the time of day; when the new due time has already passed, the confirmation says "This time has passed: no reminder will come". From M6 each day shows whether it has room (ADP-030). Long-press starts multi-select with Complete, Reschedule, Move to project and Delete.
- Accept: rescheduling five selected tasks to Tomorrow records five `rescheduled` events and one Undo restores all five.

**TSK-011** · M1 · both — Within a group that has no natural order, the user can drag a row by its handle to reorder; the order is stored in `items.sort_key` (DAT-009). Where a group is sorted by priority first (TSK-008), a row moves only among rows of the same priority.
- Accept: dragging the third of three all-day tasks of equal priority to the top changes only that row's key.

**TSK-012** · M3 · both — Search matches titles and bodies of tasks and notes through the full-text index, ignoring case and accents, with prefix matching on the last word typed. Results show tasks and notes in separate sections, open items first. Filters: project, tag, kind, status. Results for a 10,000-item database appear within 100 ms on the reference phone.
- Accept: searching "cafe" finds an item titled "Café avec Léa"; the benchmark over 10,000 seeded items reports a 95th percentile at or under 100 ms.

**TSK-013** · M5 · both — A task has a start/stop timer. Starting a timer on one task stops the timer running on any other. A running timer shows a persistent notification with Stop and Done. Time can also be added or corrected by hand as start and end. The task screen shows total time spent next to the estimate.
- Accept: starting B while A runs closes A's entry at that instant; the total of a task with entries of 20 and 25 minutes reads 45 min.

**TSK-014** · M1 · both — Deleting an item moves it to Trash (DAT-005). Trash lists deleted items with the days left before purge, and offers Restore and Delete forever. Restoring records a `restored` event and re-creates runs for reminders still in the future (REM-003). An item whose project is deleted comes back in the Inbox.
- Accept: a task deleted with a reminder two days ahead and restored the same day fires that reminder.

## 5.2 Notes

**NTE-001** · M1 · both — A note is an item of kind `note`: a title, a body, a project or the Inbox, tags, and from M3 an optional pin and optional reminders. The body is Markdown source: in M1 it is edited and shown as the plain text it is, and from M3 rendered (NTE-002), so nothing written in M1 has to be converted. A note is created with `//` in quick-add (CAP-003). Notes have no due, no priority shown, no estimate, no recurrence and no sub-items. There are no notebooks or folders beyond projects.
- Accept: the note editor shows none of the task-only fields; the schema rejects a note with a due date.

**NTE-002** · M3 · both — The note editor is a plain-text field with a toolbar that inserts Markdown for heading, bold, italic, bullet, numbered list, checkbox, quote, code and link. A read view renders that Markdown; tapping a rendered checkbox toggles `[ ]` and `[x]` in the text. Supported syntax is CommonMark plus task-list checkboxes; HTML in the text is shown as text, never interpreted.
- Accept: a note containing each toolbar element renders as expected; a `<script>` tag in the body appears as literal text.

**NTE-003** · M1 · both — Notes save automatically 500 ms after the last keystroke and when the editor loses focus or the app goes to the background. There is no save button. Phase 1 keeps no version history; undo and redo work within the editing session only. An empty title is not saved: the last title stays. A change that would take the title over 500 or the body over 100,000 characters is refused with a message; the text already there stays and nothing is cut.
- Accept: killing the app 1 second after typing loses no text; pasting 120,000 characters into a note changes nothing and shows the message.

**NTE-004** · M1 · both — Browse → Notes lists notes by last edit, from M3 with pinned ones first, with the first line of the body as preview. A project screen and a tag screen show their tasks and their notes in two sections, the notes in the same order as in this list. A note row has the title and that preview, no checkbox and no swipe action; tapping it opens the note. A selection that contains a note offers only Move to project and Delete.
- Accept: editing the older of two notes moves it to the top; selecting a task and a note together offers no Complete. From M3 pinning a note moves it above newer unpinned notes.

**NTE-005** · M3 · both — A note can link to other items. Typing `[[` opens a picker of items by title; choosing one inserts `[[Title]]` and records a `related` link. The linked item shows the note under "Mentioned in". Renaming the target updates the text between the brackets in every note that links to it. Deleting the target leaves the text and removes the link. A note linked to a task is named in that task's reminder and listed on Today (ADP-040, ADP-041).
- Accept: linking note A to task B shows A under B's "Mentioned in"; renaming B changes the bracket text in A.

**NTE-006** · M3 · both — Any line of a note can be turned into a task: from the line's context menu, or from a commitment suggestion. The line's text, minus list or checkbox markers, is run through the quick-add parser and opened in quick-add for confirmation. On save, the task is created with source `note_line`, a `made_from` link from the task to the note is recorded, and the line in the note is rewritten as `- [ ] [[Task title]]`. Completing the task changes that line to `- [x] [[Task title]]`.
- Accept: converting "call Sam friday" in a note creates a task due Friday, replaces the line with the checkbox link, and ticking the task off updates the note text.

**NTE-007** · M3 · both — Commitment detection. When a note is saved and the `detect_commitments` setting is `true`, each line is tested and a "Make it a task" suggestion is shown beside lines that pass. A line passes when (a) it is an unchecked checkbox line (`- [ ]` or `* [ ]`) that is not already a task link, or (b) it contains at least one date or time token as defined by CAP-004 and CAP-005 and a cue. A cue is a cue verb as the first word of the line (after list markers), or an obligation phrase anywhere in the line. Lines never tested: headings, block quotes, code blocks and inline code, checked checkboxes, lines ending with a question mark, lines longer than 200 characters, and lines already accepted or dismissed.

| | English | French |
|---|---|---|
| Cue verbs | call, email, send, pay, buy, book, renew, cancel, submit, schedule, finish, write, review, fix, update, check, ask, tell, remind, order, return, pick, bring, prepare, reply, confirm, sign, file, register, pack | appeler, rappeler, envoyer, payer, acheter, réserver, renouveler, annuler, rendre, planifier, finir, terminer, écrire, relire, corriger, vérifier, demander, dire, commander, retourner, apporter, préparer, répondre, confirmer, signer, déposer, inscrire, prendre |
| Obligation phrases | need to, needs to, have to, has to, must, should, don't forget, do not forget, remember to, todo:, to do: | il faut, je dois, on doit, nous devons, à faire, ne pas oublier, n'oublie pas, penser à, pense à |

Both languages are tested on every line. Matching ignores case and accents.
- Accept: every row of `corpus/commitments.tsv` gets the expected flag, including the documented false positive CM11.

**NTE-008** · M3 · both — A suggestion is only ever a suggestion: nothing is created without a tap. Accepting runs NTE-006. Dismissing hides it for that line for good. Both are recorded in `note_suggestions` keyed by a hash of the line, so editing other lines does not bring a dismissed suggestion back; editing the line itself makes it eligible again.
- Accept: dismissing a suggestion, editing another line and reopening the note shows no suggestion on the dismissed line.

**NTE-009** · M3 · both — If, over the last 20 suggestions shown, more than half were dismissed, the app asks once: "These suggestions don't seem useful. Turn them off?" with Turn off and Keep. It does not ask again for 60 days.
- Accept: dismissing 11 of 20 suggestions triggers the prompt exactly once.

**NTE-010** · M3 · both — A note can carry reminders of kind `absolute` or `moment`. They fire once at `whisper` level, are not part of the promise ledger, and open the note when tapped.
- Accept: a note with a reminder at 18:00 produces one silent notification and a run with `reminder_runs.in_ledger` = 0.

**NTE-011** · M4 · both — A note pinned to a Moment (a `moment` reminder on a note) is shown as a notification each time that Moment fires, until the pin is removed. This is how "the shopping list appears when I get in the car" works.
- Accept: a note pinned to the "car" Moment notifies on two successive connections that are further apart than the Moment's cooldown.

## 5.3 Recurrence

**REC-001** · M2 · both — A recurring task is a single task whose due moves forward. Completing or skipping it does not create a new row: it records an event, advances `items.due_date`, `items.due_time` and `items.occurrence_key` to the next occurrence, deletes the absolute reminders that lie before the new due time, because they belonged to the occurrence that is over, and leaves the status `open`. The series ends, and the task becomes `done`, when the rule has no further occurrence or the user chooses "Complete and stop repeating".
- Accept: completing a daily task three days in a row leaves one row in `items`, three `completed` events and three ended runs.

**REC-002** · M2 · both — Supported rules are this subset of RFC 5545: `FREQ` of `DAILY`, `WEEKLY`, `MONTHLY` or `YEARLY`; `INTERVAL` from 1 to 999; `BYDAY`, a list of weekday codes, each with an optional ordinal of 1 to 4 or -1 under `MONTHLY` only; `BYMONTHDAY`, a list of days from 1 to 31 or -1, not under `WEEKLY`; and at most one of `UNTIL`, a date written `YYYYMMDD`, and `COUNT`, at least 1. A day matches a list when it matches one entry; when both lists are given, it must match both. The week always starts on Monday for rule evaluation. Any other property makes the rule invalid, and it is rejected on save and on restore.
- Accept: `FREQ=HOURLY`, `BYSETPOS=1` and `WKST=SU` are each rejected with a typed error naming the property.

**REC-003** · M2 · both — In `fixed` mode the series follows the calendar from `items.rrule_anchor`. After completion or skip, the next occurrence is the first occurrence of the rule strictly later than both the current `items.occurrence_key` and the instant of the completion or skip (for a Done pressed on a notification, the moment it was pressed, not the moment it is drained). Occurrences missed while the task sat overdue are not replayed one by one. The completion is compared as an instant with the instant of each occurrence, which follows the gap and overlap rule of REM-002. For an all-day task, dates are compared, and the completion counts as its logical day (DAT-008).
- Accept: a daily 09:00 task left untouched for three days and completed at 10:00 on the fourth day moves to 09:00 on the fifth day, with one `completed` event; a daily all-day task due on 2 December and ticked at 00:30 on 3 December is next due on 3 December.

**REC-004** · M2 · both — In `after_completion` mode the next occurrence is counted from the day of completion: the logical day of the completion (DAT-008) plus `INTERVAL` units of `FREQ` is the logical day of the next occurrence, which keeps the original time of day; a time before `day_start` therefore falls on the calendar day after it. When that day does not exist, the last day of that month is used, so that "every! month" completed on 31 January is next due on 28 or 29 February. Only `FREQ` and `INTERVAL` are allowed in this mode.
- Accept: "water plants every! 3 days" completed on 5 December is next due on 8 December, whatever its previous due date was; "every! day" at 01:00, due and completed on 3 December at 01:05, is next due on 4 December at 01:00.

**REC-005** · M2 · both — In `fixed` mode, days that do not exist are skipped, as RFC 5545 specifies: a monthly rule on the 31st has no occurrence in a 30-day month, and a yearly rule on 29 February occurs only in leap years. Skipped days do not use up `COUNT`. A local time that a clock change removes is not such a case: it is moved, not skipped, and it counts (REM-002). RFC 5545 contradicts itself here (sections 3.3.5 and 3.3.10); this spec follows 3.3.5. When a rule is saved with a month day of 29, 30 or 31, the editor shows the hint "Some months are shorter. Use 'last day' to repeat on the final day of every month" with a one-tap switch to `BYMONTHDAY=-1`.
- Accept: `FREQ=MONTHLY;BYMONTHDAY=31` anchored on 31 January next occurs on 31 March; the hint appears in the editor.

**REC-006** · M2 · both — "Skip this one" advances the series like a completion but records a `skipped` event, and its live run ends as `moved` if it had fired, otherwise as `cancelled` (NAG-013).
- Accept: skipping a weekly task leaves it open, due one week later, with a `skipped` event.

**REC-007** · M2 · both — Editing a recurring task's due date or time moves only the current occurrence and asks "Also change the repeat pattern?". Answering yes re-anchors the series at the new date and time and makes the rule fit it: the `BYDAY` or `BYMONTHDAY` entry that stood for the date of `items.occurrence_key` is replaced by the one for the new date. An entry counted from the end of the month (-1) stays one when the new date is also the last of its kind; otherwise the ordinal 1 to 4 or the day number is used, and -1 for a fifth weekday. When the series is re-anchored by moving an occurrence, `COUNT` is lowered by the number of occurrences before the current one (`items.occurrence_key`), so that the moved occurrence is the first of those that remain. `items.occurrence_key` then becomes the new anchor. When the rule itself is edited, the editor shows the number of occurrences that remain, the current one included, and `COUNT` is what the user leaves there. Editing the rule re-anchors at the current occurrence.
- Accept: moving one occurrence of a Monday task to Tuesday and answering No leaves the following occurrence on Monday. A weekly Monday task with `COUNT=10` from 7 December 2026, whose fifth occurrence (4 January 2027) is moved to Tuesday 5 January and answered yes, has `BYDAY=TU;COUNT=6` and ends on 9 February.

**REC-008** · M2 · both — Recurrence expansion sits behind one Dart interface, `nextOccurrence(rule, anchor, after, zone) → local date-time or none`, implemented directly in the domain layer and verified against `corpus/recurrence.tsv`. `after` is either a local value, compared on the wall clock, or an instant, compared with the instant of the occurrence. REC-003 asks twice, once with `items.occurrence_key` and once with the instant of the completion (for an all-day task, with the date of its logical day), and takes the later answer; when either is none, the series is over. Occurrence times are wall-clock times in the task's zone or floating; they are converted to instants only for this comparison and when a run is planned (REM-002). The search has a limit, so that a rule that matches no day cannot hold up the app.
- Accept: every row of `corpus/recurrence.tsv` passes (month ends, leap years, clock changes in three zones, ordinals, `UNTIL` and `COUNT` boundaries); a daily 02:30 task fires once on each clock-change day.
- Basis: the `rrule` package gives the same dates behind this interface, but everything around the dates is our code either way, and the package slows down with the age of a series. [Verified: [SPK-005](../spikes/SPK-005.md)]

**REC-009** · M2 · both — The bounds of a series. The anchor is always the first occurrence, also when it does not match the rule, and `COUNT` counts it. `COUNT` counts occurrences, not completions: missed ones use it up. `UNTIL` includes the whole of its day on the calendar of the task's zone; when it lies before the anchor, the series has no occurrence. `INTERVAL` is counted from the day, week, month or year of the anchor. A rule that finds no further day up to the year 9999 has no further occurrence.
- Accept: rows RR18, RR66, RR72, RR80, RR90 and RR92 of `corpus/recurrence.tsv` pass.
