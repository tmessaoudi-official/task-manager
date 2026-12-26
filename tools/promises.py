#!/usr/bin/env python3
"""Reference implementation of what one task sounds like and how its reminders end.

The rules are those of docs/spec/03-reminders-nag.md (REM-003, REM-012, NAG-012 to NAG-014, NAG-018) and
docs/spec/05-tasks-notes.md (REC-001, REC-003, REC-006, REC-010). A row of docs/spec/corpus/outcomes.tsv is one task,
its reminders and what the user did; the result is every alert heard, how each run ended, and whether the Decide card
asks about the task. tools/check-spec.py compares the two, and the Dart implementation must agree with every row.

A pass runs whenever something changes, unless the row says `nopass`. Settings are the defaults, except that the day starts at 04:00:
all-day reminders come at 09:00, quiet hours are 22:00 to 07:00. Times are wall-clock times of one zone without a clock
change; those are the subject of recurrence.tsv.

Cells, '-' for none:
  repeat     daily, weekly, or 'every! day' (counted from completion)
  due        2026-12-07 09:00, or 2026-12-07 for a whole day
  reminders  comma-separated: minutes relative to the due (0, -1440) or a date and time; '!nag' behind it is its own level
  actions    ';'-separated: done, skip, drop, snooze (10 minutes) or snooze=<minutes>, card (Did it on the Decide card),
             move=<due>, nopass, each '@<when>'
  alerts     when and on which channel
  runs       one for each reminder that came due or was ended: its time, its outcome, '/info' when it made no promise
"""
import datetime
import importlib.util
import pathlib
import sys

_spec = importlib.util.spec_from_file_location("nag_plan", pathlib.Path(__file__).with_name("nag_plan.py"))
nag_plan = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(nag_plan)

MINUTE, HOUR, DAY = datetime.timedelta(minutes=1), datetime.timedelta(hours=1), datetime.timedelta(days=1)
DAY_START, ALL_DAY = datetime.time(4), datetime.time(9)
QUIET = (22 * 60, 7 * 60)
AHEAD = 14 * DAY
STEPS = {"daily": 1, "weekly": 7, "every! day": 1}


def moment(text):
    """A due or an occurrence: a date for a whole day, otherwise a date with a time."""
    return datetime.datetime.strptime(text, "%Y-%m-%d %H:%M") if " " in text else datetime.date.fromisoformat(text)


def instant(due):
    return due if isinstance(due, datetime.datetime) else datetime.datetime.combine(due, ALL_DAY)


def next_day_start(at):
    start = datetime.datetime.combine(at.date(), DAY_START)
    return start if start > at else start + DAY


def logical_day(at):
    return (next_day_start(at) - DAY).date()


class Reminder:
    def __init__(self, text):
        when, _, self.own_level = text.partition("!")
        self.offset = int(when) if when.lstrip("-").isdigit() else None
        self.at = None if self.offset is not None else moment(when)

    def step0(self, due):
        if self.offset is None:
            return self.at
        return None if due is None else instant(due) + self.offset * MINUTE


class Run:
    def __init__(self, reminder, at, due, ring):
        self.reminder, self.at, self.due, self.ring = reminder, at, due, ring
        self.outcome, self.ended, self.start, self.promise, self.level = "live", None, None, True, None
        self.hour = at  # when the 60 minutes for a kept promise start (NAG-013, rule 1)
        self.plan, self.posted, self.last, self.asked = [], 0, None, False

    @property
    def fired(self):
        return self.posted > 0

    @property
    def early(self):
        """It made no promise and its time lies before the due it belongs to (NAG-018)."""
        return not self.promise and self.due is not None and self.at < instant(self.due)


class Task:
    def __init__(self, repeat, due, reminders, level, milestone="M2"):
        self.repeat = None if repeat == "-" else repeat
        self.due = None if due == "-" else moment(due)
        self.occurrence = self.anchor = self.due
        self.reminders = [] if reminders == "-" else [Reminder(r) for r in reminders.split(",")]
        self.level, self.milestone, self.open = level, milestone, True
        self.runs, self.alerts, self.passes = [], [], True

    # The series -----------------------------------------------------------------------------------------------------
    @property
    def follows_calendar(self):
        return self.repeat in ("daily", "weekly")

    def occurrence_after(self, *bounds):
        """REC-003: the first occurrence later than every bound; a whole day is compared by its date."""
        found = self.anchor
        whole = not isinstance(self.anchor, datetime.datetime)
        limits = [b if not isinstance(b, datetime.datetime) else logical_day(b) if whole else b for b in bounds]
        limits = [b if whole or isinstance(b, datetime.datetime) else instant(b) for b in limits]
        while any(found <= limit for limit in limits):
            found += STEPS[self.repeat] * DAY
        return found

    def advance(self, now):
        if self.follows_calendar:
            self.due = self.occurrence = self.occurrence_after(self.occurrence, now)
        else:
            day = logical_day(now) + STEPS[self.repeat] * DAY
            timed = isinstance(self.anchor, datetime.datetime)
            self.due = self.occurrence = datetime.datetime.combine(day, self.anchor.time()) if timed else day

    # What a reminder is ---------------------------------------------------------------------------------------------
    def level_of(self, reminder):
        return reminder.own_level or self.level

    def makes_promise(self, reminder, due):
        """NAG-018: one promise for each due, made by the first reminder that is neither early nor a whisper."""
        if self.level_of(reminder) == "whisper":
            return False
        if due is None:
            return True
        able = [r for r in self.reminders if self.level_of(r) != "whisper" and r.step0(due) >= instant(due)]
        return bool(able) and min(able, key=lambda r: r.step0(due)) is reminder

    @property
    def ringing(self):
        """REC-010: the one reminder that rings again, the last of those that count from the due."""
        relative = [r for r in self.reminders if r.offset is not None]
        return max(relative, key=lambda r: r.offset) if self.follows_calendar and relative else None

    def ring_after(self, bound):
        """The first ring later than `bound`: of an occurrence after the current one, and not before the current due."""
        due = self.occurrence_after(self.occurrence)
        while self.ringing.step0(due) <= bound or self.ringing.step0(due) < instant(self.due):
            due = self.occurrence_after(due)
        return self.ringing.step0(due), due

    def replan(self, run):
        """The plan from the start of the chain; what was posted stays posted."""
        start = run.start or run.at
        midnight = datetime.datetime.combine(start.date(), datetime.time())
        minutes = int((start - midnight) / MINUTE)
        plan = [(midnight + m * MINUTE, channel) for _, m, channel in nag_plan.plan_chain(run.level, minutes, *QUIET)]
        alone = run.ring or (run.early and not run.reminder.own_level)
        if alone or self.milestone == "M1":
            plan = plan[:1]
        end = self.ending_before(run)
        run.plan = plan[:1] + [step for step in plan[1:] if end is None or step[0] < end]

    def ending_before(self, run):
        """The instant that takes the place of this run: the due after an early one, the next ring of a series."""
        ends = [instant(run.due)] if run.early else []
        if run.reminder is self.ringing and self.milestone != "M1" and (run.ring or not run.early):
            ends.append(self.ring_after(run.at)[0])
        return min(ends, default=None)

    def closes_at(self, run):
        """NAG-013: when an unanswered run is closed, or None while it waits for ever."""
        end = self.ending_before(run)
        if run.early and (run.start is None or run.start < end):
            return end
        if self.milestone == "M1":
            return None
        close = max(next_day_start(run.start or run.at), (run.last or run.at) + HOUR, run.plan[-1][0] + HOUR)
        return close if end is None or run.early else min(close, end)

    # A pass ---------------------------------------------------------------------------------------------------------
    def live(self, reminder=None):
        return [r for r in self.runs if r.outcome == "live" and reminder in (None, r.reminder)]

    def finish(self, run, outcome, now):
        run.outcome, run.ended = outcome, now

    def scheduler_pass(self, now):
        if not self.passes:
            return
        for run in self.live():
            run.due = run.due if run.ring else self.due
            close = self.closes_at(run) if run.fired or run.start else None
            if close is not None and close <= now:
                self.finish(run, "cancelled" if run.early else "broken", now)
        if not self.open:
            return
        for reminder in self.reminders:
            at = reminder.step0(self.due)
            for run in self.live(reminder):
                if not run.fired and not run.ring and run.at != at:
                    self.finish(run, "cancelled", now)
            if not self.live(reminder) and at is not None and now <= at <= now + AHEAD:
                self.make(reminder, at, self.due, False)
            elif not self.live(reminder) and reminder is self.ringing and self.milestone != "M1" and instant(self.due) <= now:
                at, due = self.ring_after(now - MINUTE)
                if at <= now + AHEAD:
                    self.make(reminder, at, due, True)
        for run in self.live():
            if not run.fired:
                run.level = self.level_of(run.reminder)
                run.promise = self.makes_promise(run.reminder, run.due)
            self.replan(run)

    def make(self, reminder, at, due, ring):
        """REM-003: one row for each reminder and time; what ended before its time goes live again."""
        for run in self.runs:
            if run.reminder is reminder and run.at == at:
                if run.outcome == "cancelled" or (run.outcome == "kept" and run.ended < run.at):
                    run.outcome, run.ended, run.start, run.ring, run.due, run.posted = "live", None, None, ring, due, 0
                    run.hour = run.at
                return
        self.runs.append(Run(reminder, at, due, ring))

    # What happens ---------------------------------------------------------------------------------------------------
    def fire(self, now):
        for run in self.live():
            if not self.passes and self.safety(run) == now:
                self.alerts.append((now, run.plan[0][1]))  # REM-012: once, from what the phone already holds
                run.posted, run.last = len(run.plan), now
            elif run.posted < len(run.plan) and run.plan[run.posted][0] == now:
                self.alerts.append((now, run.plan[run.posted][1]))
                run.posted, run.last = run.posted + 1, now

    def safety(self, run):
        ring = self.ring_after(run.at)[0] if run.reminder is self.ringing and run.last else None
        return ring if ring and run.last < ring else None

    def in_time(self, run, now):
        """NAG-013, rule 1."""
        if run.due is not None and run.promise and not isinstance(run.due, datetime.datetime):
            return now < max(next_day_start(instant(run.due)), run.hour + HOUR + MINUTE)
        return now <= run.hour + HOUR

    def act(self, action, now):
        verb, _, value = action.partition("=")
        if verb == "nopass":
            self.passes = False
        elif verb == "snooze":
            run = max((r for r in self.live() if r.fired), key=lambda r: r.last)
            run.start, run.posted = now + int(value or 10) * MINUTE, 0
            if now <= run.at + HOUR:
                run.hour = run.start
            run.plan = []
            self.replan(run)
        elif verb in ("done", "card"):
            waiting = [r for r in self.runs if r.outcome == "broken" and not r.asked]
            if verb == "card":
                self.finish(max((r for r in waiting if r.promise), key=lambda r: r.at), "late", now)
            for run in self.live():
                self.finish(run, "kept" if self.in_time(run, now) or run.early else "late", now)
        elif verb in ("skip", "drop", "move"):
            for run in self.live():
                if verb != "move" or run.reminder.offset is not None:
                    self.finish(run, ("released" if verb == "drop" else "moved") if run.fired or run.start else "cancelled", now)
        else:
            raise ValueError("unknown action '%s'" % verb)
        if verb in ("done", "card", "skip", "drop", "move"):
            for run in self.runs:
                run.asked = run.asked or run.outcome == "broken"
            if verb == "move":
                self.due = moment(value)
                self.occurrence = self.occurrence if self.repeat else self.due
            elif verb == "drop" or not self.repeat:
                self.open = False
            else:
                self.advance(now)

    def next_event(self, now):
        times = []
        for run in self.live():
            times += [run.plan[run.posted][0]] if run.posted < len(run.plan) else []
            if self.passes:
                times += [self.closes_at(run)] if (run.fired or run.start) and self.closes_at(run) else []
            else:
                times += [self.safety(run)] if self.safety(run) else []
        if self.passes and self.open:
            times += [next_day_start(now)]
        return min((t for t in times if t > now), default=None)

    def play(self, actions, now, until):
        self.scheduler_pass(now)
        pending = sorted(actions, key=lambda a: a[1])
        while True:
            upcoming = [t for t in (self.next_event(now), pending[0][1] if pending else None) if t is not None]
            if not upcoming or min(upcoming) > until:
                return
            now = min(upcoming)
            self.scheduler_pass(now)
            self.fire(now)
            while pending and pending[0][1] == now:
                self.act(pending.pop(0)[0], now)
            self.scheduler_pass(now)


def short(at):
    return at.strftime("%m-%d %H:%M")


def play(milestone, repeat, due, reminders, level, start, actions, until):
    task = Task(repeat, due, reminders, level, milestone)
    steps = [] if actions == "-" else [tuple(a.strip().rsplit("@", 1)) for a in actions.split(";")]
    end = moment(until)
    task.play([(verb, moment(when)) for verb, when in steps], moment(start), end)
    alerts = ", ".join("%s %s" % (short(at), channel) for at, channel in task.alerts)
    seen = sorted((r for r in task.runs if r.at <= end or r.outcome not in ("live", "cancelled")), key=lambda r: r.at)
    runs = ", ".join("%s %s%s" % (short(r.at), r.outcome, "" if r.promise else "/info") for r in seen)
    asks = task.open and any(r.outcome == "broken" and r.promise and not r.asked for r in task.runs)
    return alerts or "-", runs or "-", "yes" if asks else "no"


if __name__ == "__main__":
    print("\t".join(play(*sys.argv[1:])))
