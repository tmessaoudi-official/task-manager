#!/usr/bin/env python3
"""Proves corpus/outcomes.tsv: with one planted error at a time in tools/promises.py, at least one row must differ.

Usage: python3 tools/test_promises.py
"""
import csv
import pathlib
import sys
import types

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "tools/promises.py"

# name, the text to change, the error
CASES = [
    ("early ledger", "r.step0(due) >= instant(due)]", "True]"),
    ("whisper promise", "if self.level_of(reminder) == \"whisper\":", "if False:"),
    ("whisper blocks", "if self.level_of(r) != \"whisper\" and", "if"),
    ("first promise", "min(able, key", "max(able, key"),
    ("no due", "if due is None:\n            return True", "if due is None:\n            return False"),
    ("ring reminder", "return max(relative", "return min(relative"),
    ("alone early", "or (run.early and not run.reminder.own_level)", ""),
    ("alone ring", "alone = run.ring or", "alone = False or"),
    ("cut", "if end is None or step[0] < end", ""),
    ("cut inclusive", "step[0] < end", "step[0] <= end"),
    ("early close", "if run.early and (run.start is None or run.start < end):", "if False:"),
    ("early snooze", "(run.start is None or run.start < end)", "True"),
    ("chain hour", "(run.last or run.at) + HOUR, run.plan[-1][0] + HOUR", "run.at"),
    ("ring close", "return close if end is None or run.early else min(close, end)", "return close"),
    ("early outcome", "\"cancelled\" if run.early else \"broken\"", "\"broken\""),
    ("revive kept", "or (run.outcome == \"kept\" and run.ended < run.at)", ""),
    ("revive cancelled", "run.outcome == \"cancelled\" or", ""),
    ("safety", "if not self.passes and self.safety", "if False and self.safety"),
    ("all-day", "and not isinstance(run.due, datetime.datetime):", "and False:"),
    ("60 min", "return now <= run.hour + HOUR", "return now < run.hour + HOUR"),
    ("snooze is no new hour", "run.hour = run.start", "pass"),
    ("any snooze is a new hour", "if now <= run.at + HOUR:", "if True:"),
    ("hour after hour", "if now <= run.at + HOUR:", "if now <= run.hour + HOUR:"),
    ("snooze in the last minute", "if now <= run.at + HOUR:", "if now < run.at + HOUR:"),
    ("hour of a snoozed whole day", "run.hour + HOUR + MINUTE)", "run.at + HOUR + MINUTE)"),
    ("early done", "or run.early else \"late\"", "else \"late\""),
    ("asked", "run.asked = run.asked or run.outcome == \"broken\"", "pass"),
    ("abs move", "run.reminder.offset is not None", "True"),
    ("move due", "self.occurrence if self.repeat else self.due", "self.due"),
    ("due follows", "run.due = run.due if run.ring else self.due", "pass"),
    ("ring not before due", "or self.ringing.step0(due) < instant(self.due)", ""),
    ("card promise", "and r.promise and not r.asked", "and not r.asked"),
    ("card newest", "(r for r in waiting if r.promise), key=lambda r: r.at), \"late\"", "(r for r in waiting if r.promise), key=lambda r: r.at), \"kept\""),
    ("late capture", "now <= at <=", "at <="),
    ("after compl", "return self.repeat in (\"daily\", \"weekly\")", "return self.repeat is not None"),
    ("day start", "datetime.time(4)", "datetime.time(5)"),
    ("ring early min", "(run.ring or not run.early)", "(not run.early)"),
    ("promise refresh", "run.promise = self.makes_promise(run.reminder, run.due)", "pass"),
    ("snoozed skip", "else \"moved\") if run.fired or run.start", "else \"moved\") if run.fired"),
    ("snoozed close", "self.closes_at(run) if run.fired or run.start else None", "self.closes_at(run) if run.fired else None"),
    ("card latest", "self.finish(max((r", "self.finish(min((r"),
    ("M1 step", "or self.milestone == \"M1\":", "or False:"),
]


def differing(source, rows):
    """The rows whose alerts, runs or card differ when [source] is the reference; an error in it counts as a difference."""
    module = types.ModuleType("promises")
    module.__file__ = str(SOURCE)
    exec(compile(source, "promises", "exec"), module.__dict__)
    result = []
    for row in rows:
        try:
            found = list(module.play(*row[1:9]))
        except Exception as error:
            found = [repr(error)]
        if found != row[9:12]:
            result.append(row[0])
    return result


def main():
    source = SOURCE.read_text()
    with (ROOT / "docs/spec/corpus/outcomes.tsv").open(encoding="utf-8") as file:
        rows = [row for row in csv.reader(file, delimiter="\t", quoting=csv.QUOTE_NONE) if not row[0].startswith("#")][1:]
    if differing(source, rows):
        sys.exit("the reference and the corpus already differ: run tools/check-spec.py")
    missed = 0
    for name, text, error in CASES:
        assert source.count(text) == 1, f"{name}: {source.count(text)} places instead of 1"
        if not differing(source.replace(text, error), rows):
            print(f"{name}: MISSED")
            missed += 1
    print(f"{len(CASES) - missed} of {len(CASES)} planted errors caught by {len(rows)} rows")
    sys.exit(missed > 0)


main()
