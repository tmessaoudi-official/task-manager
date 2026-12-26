# 7. Insight: the honest mirror

Insight in Phase 1 is arithmetic over the user's own history, computed on the phone. No AI model, no network. Every figure states the data it rests on, and nothing is shown before there is enough data to mean something. The tone is a mirror, not a coach: it reports, the user decides.

All periods are counted in logical days (DAT-008). "Ended runs" means rows of `reminder_runs` with `reminder_runs.in_ledger` = 1 and an outcome other than `live` or `cancelled`.

## 7.1 Promise ledger

**INS-001** · M5 · both — The ledger is the list of ended runs, newest first, each showing the task, the scheduled time, the outcome and the slip reason when there is one. It can be filtered by outcome and by project.
- Accept: a seeded history with one run per outcome lists five rows (cancelled runs are absent) with the right labels in English and French.

**INS-002** · M5 · both — The kept rate over a period is `kept / (kept + late + broken)`, shown as a whole percentage together with the three counts. `moved` and `released` runs are shown beside it as "renegotiated" and "let go" and do not enter the rate: changing one's mind openly is not a broken promise. The default period is the last 28 logical days. The rate is not shown until the period holds at least 10 runs that count; before that the card reads "Not enough history yet (N of 10)".
- Accept: 12 kept, 3 late, 5 broken, 4 moved, 1 released displays "60% kept · 12 kept, 3 late, 5 broken · 4 renegotiated, 1 let go"; with 9 counting runs the percentage is absent.

**INS-003** · M5 · both — No streaks. The app never shows a count of consecutive days, never resets a counter to zero, and never celebrates or reproaches. Trend is shown as this period's rate next to the previous period's rate, nothing more.
- Accept: the Mirror tab contains no consecutive-day figure; the trend line reads "60% (previous 28 days: 52%)".

**INS-004** · M5 · both — Slip reasons collected by NAG-012 and on the Decide card are totalled over the period and shown as four counts. When one reason accounts for at least half of at least 6 reasons, one line of plain advice is shown for it: no time → "Your days are fuller than your plans. See the capacity meter."; blocked → "Consider adding the blocker as its own task."; don't want to → "Consider dropping or shrinking these."; forgot → "Consider a stronger nag level for these." From M6, ADP-031 follows blocked tasks one by one and ADP-013 proposes the stronger level task by task.
- Accept: 4 "no time" out of 6 reasons shows the capacity line; 2 out of 6 shows no advice.

## 7.2 Estimates and capacity

**INS-005** · M5 · both — The personal estimate ratio says how long tasks really take compared with their estimate. A sample is a completed task with an estimate and at least one minute of tracked time; its value is tracked minutes divided by estimated minutes. A repeating task gives one sample per completed occurrence, from the time tracked since the completion or skip before it. The ratio for a project is the median of its last 20 samples when it has at least 5; otherwise the median of the last 20 samples overall when there are at least 5; otherwise 1.0. The result is limited to the range 0.5 to 3.0.
- Accept: samples 1.0, 1.2, 1.5, 2.0, 4.0 in one project give 1.5; a project with 3 samples uses the overall ratio; no samples gives 1.0; a daily task of 30 minutes tracked at 30 minutes on 20 days gives 20 samples of 1.0, not one of 20.

**INS-006** · M5 · both — When a ratio rests on at least 5 samples and differs from 1.0 by 0.2 or more, the estimate field of the task editor shows a hint: "Tasks like this usually take you about N min", where N is the estimate times the ratio, rounded to 5 minutes. The hint never changes the estimate by itself.
- Accept: with a ratio of 1.5, typing an estimate of 30 shows "about 45 min"; with a ratio of 1.1 no hint is shown.

**INS-007** · M5 · both — Planned load for a day is the sum, over open tasks due that day (overdue tasks count for today) and, for a later day, over the occurrences of repeating tasks that fall on it, of estimate times the applicable ratio, using the `default_est_min` setting for tasks without an estimate. Sub-tasks count; a parent with open sub-tasks counts as zero.
- Accept: three tasks of 30, 60 and no estimate with ratio 1.0 and default 30 give a load of 120 minutes.

**INS-008** · M5 · both — Capacity for a day is the working window from the `work_start` to the `work_end` setting, minus the `work_break_min` setting, on days listed in the `work_days` setting; zero on other days. For today, only the part of the window still ahead counts, with the break removed in proportion.
- Accept: default settings give 480 minutes on a Tuesday and 0 on a Sunday; at 13:30 on a Tuesday the remaining capacity is 240 minutes.

**INS-009** · M5 · differs — When the `calendar_busy` setting is `true` and the calendar read permission is granted, events from the phone's calendars that fall inside the working window are subtracted from capacity. All-day events and events the user declined are ignored; overlapping events count once; what is left is never less than zero. The app reads start, end and status only, stores nothing, and never writes to the calendar.
- Accept: two overlapping one-hour meetings 10:00 to 11:00 and 10:30 to 11:30 reduce capacity by 90 minutes; with the permission denied the meter works without calendar data and says so.
- iPhone: mechanism: EventKit read access to events, same rule. Limit: full-access permission prompt. Fallback: meter without calendar data. [Unverified: EventKit permission model from recall; Phase 2 spike LTR-006]

**INS-010** · M5 · both — The capacity meter on Today shows planned load against remaining capacity as a bar and one sentence. Load up to 80% of capacity: "Fits." Between 80% and 100%: "Tight." Above 100%: "Over by H h M min. Something will slip: choose what." with a button that opens the day's tasks sorted by priority for rescheduling. The meter is hidden on days with zero capacity and no tasks.
- Accept: load 300 against capacity 240 shows "Over by 1 h 0 min" and the button; load 180 shows "Fits."

## 7.3 Forecast and patterns

**INS-011** · M5 · both — Time buckets. Each run belongs to one of eight buckets by its scheduled local time: weekday or weekend (Saturday and Sunday), crossed with morning (05:00 to 11:59), afternoon (12:00 to 16:59), evening (17:00 to 21:59) and night (22:00 to 04:59). A bucket's kept rate is computed as in INS-002 over the last 90 logical days and exists only when the bucket holds at least 8 counting runs.
- Accept: a run scheduled Saturday 23:10 falls in weekend-night; a bucket with 7 runs reports no rate.

**INS-012** · M5 · both — Slip forecast. When the user sets or changes a reminder time, the app looks up the bucket of that time. If the bucket's kept rate is below 50% and another bucket of the same day type has a rate at least 25 points higher, the editor shows: "You keep N% of reminders at this time of day, and M% in the <other bucket>. Move it?" with one-tap buttons that move the time into the better bucket: to its day-part setting when that time lies inside the bucket, otherwise to the median time of the kept runs in it. The day stays the one of the reminder; when that time is already past, it is the next day of the same day type. (The default night time, 20:00, belongs to the evening bucket.) The suggestion is shown once per edit and never applied without a tap.
- Accept: with weekday-evening at 30% and weekday-morning at 70%, setting a reminder for 19:00 today, on a Tuesday afternoon, shows the suggestion offering tomorrow morning, and on a Friday afternoon Monday morning; with weekday-morning at 50% it does not; when the night is better, the time offered lies in the night bucket.

**INS-013** · M5 · both — Zombies. An open task that does not repeat is a zombie when it has been rescheduled at least 4 times, or has been open for more than 30 days with at least 2 broken runs. The Mirror tab lists zombies, oldest first, each with three buttons: Make it smaller, Schedule it, Drop it. A task handled this way leaves the list until it meets the rule again with new events.
- Accept: a task with 4 `rescheduled` events appears; after "Schedule it" it disappears, and reappears after 4 further reschedules; a daily task that is a year old with 5 broken runs is not listed.

**INS-014** · M5 · both — Reliability report. Settings → Reliability shows, from `deliveries`, for the last 30 days: number of fires, share on time (REM-014), median and worst lateness, and the last self-test result. Below 99% on time, the fix-it steps of REM-016 are offered.
- Accept: 200 seeded fires with 3 late ones display "98.5% on time" and the fix-it link.

## 7.4 Shutdown review

**INS-015** · M5 · both — At the `shutdown_time` setting, on days listed in `work_days` and when the `shutdown_enabled` setting is `true`, one quiet notification invites the user to close the day. It is also reachable at any time from Today. It is skipped when nothing was due today and nothing is overdue.
- Accept: at the configured time on a working day with open tasks, the notification appears on the `review_v1` channel; on a day with no due or overdue task it does not.

**INS-016** · M5 · both — The review is one screen in four steps and takes under two minutes. (1) Today in numbers: completed, kept rate for the day, time tracked. (2) Leftovers: each task still open and due today or earlier, one at a time, with Tomorrow, Pick a date, Drop and Leave as is; choosing Tomorrow or a date records a slip reason only if the task had a run that broke today. (3) Tomorrow: the planned load against capacity (INS-010) with the list of tasks. (4) First step: the user picks one task for tomorrow as the first thing to do; it is stored in `items.first_step_for` and shown at the top of tomorrow's Today with a marker. From M6 the leftovers step shows for each day whether it has room (ADP-030) and ends with the forgotten-lists line of ADP-042, which adds no decision. Finishing writes a row in `reviews`.
- Accept: a review over a day with 3 done and 2 leftovers (one moved, one dropped) writes a `reviews` row with done 3, carried 1, dropped 1 and the chosen first-step task.

**INS-017** · M5 · both — Leaving the review midway keeps what was already decided and stores the row with `reviews.finished_at` empty; reopening it the same logical day resumes at the first undecided step.
- Accept: quitting after step 2 and reopening lands on step 3 with step 2's decisions intact.

**INS-018** · M5 · both — Insight never blocks. Every card on the Mirror tab is computed in the background, shows a placeholder until ready, and the tab opens within 300 ms with 2 years of seeded history (20,000 runs).
- Accept: the benchmark with the seeded history measures first frame at or under 300 ms and all cards filled within 2 seconds.
