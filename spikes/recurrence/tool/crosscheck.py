"""Checks docs/spec/corpus/recurrence.tsv (or a random dump) with python-dateutil and zoneinfo. No Dart is involved.

    PYTHONTZPATH= var/recurrence/venv/bin/python spikes/recurrence/tool/crosscheck.py corpus docs/spec/corpus/recurrence.tsv
    PYTHONTZPATH= var/recurrence/venv/bin/python spikes/recurrence/tool/crosscheck.py random var/recurrence/random.tsv

An empty PYTHONTZPATH makes zoneinfo use the pinned tzdata package, not the files of the machine.

Every row is evaluated with the readings the spec wants, and again with each other reading alone. The rows whose result
changes under another reading must be exactly the rows that carry its tag.

In random mode a row that differs is evaluated once more with the clock changes stopped after 2037, as the Dart package
timezone 0.11.2 holds them. It is excused only when the whole result is then the same.
"""
import csv
import importlib.metadata
import re
import sys
from datetime import datetime, timedelta, timezone
from itertools import islice
from zoneinfo import ZoneInfo

from dateutil import rrule as du

SPEC = dict(anchor=True, until=True, gap=True, instant=True)
FREQ = dict(DAILY=du.DAILY, WEEKLY=du.WEEKLY, MONTHLY=du.MONTHLY, YEARLY=du.YEARLY)
DAYS = dict(MO=du.MO, TU=du.TU, WE=du.WE, TH=du.TH, FR=du.FR, SA=du.SA, SU=du.SU)


def parse_local(text):
    return datetime.fromisoformat(text)


def to_instant(wall, zone, frozen=False):
    """REM-002. PEP 495, fold=0: the first of two equal times; in a gap, the offset before it, which moves the time forward.

    With frozen, the offset at the end of 2037 stays in force for ever.
    """
    if frozen and wall.year > 2037:
        return wall - datetime(2037, 12, 31, tzinfo=ZoneInfo(zone)).utcoffset()
    return wall.replace(tzinfo=ZoneInfo(zone), fold=0).astimezone(timezone.utc).replace(tzinfo=None)


def in_gap(wall, zone):
    back = to_instant(wall, zone).replace(tzinfo=timezone.utc).astimezone(ZoneInfo(zone)).replace(tzinfo=None)
    return back != wall


def series(rule, anchor, reading):
    """All occurrences in order, as an iterator, by dateutil."""
    parts = dict(part.split("=") for part in rule.split(";"))
    kwargs = dict(freq=FREQ[parts["FREQ"]], dtstart=anchor, interval=int(parts.get("INTERVAL", 1)), wkst=du.MO)
    if "BYMONTHDAY" in parts:
        kwargs["bymonthday"] = [int(d) for d in parts["BYMONTHDAY"].split(",")]
    count = int(parts["COUNT"]) if "COUNT" in parts else None
    if "UNTIL" in parts:
        end = datetime.strptime(parts["UNTIL"], "%Y%m%d")
        kwargs["until"] = end + timedelta(hours=23, minutes=59) if reading["until"] else end
    plain, ordinal = [], []
    for code in filter(None, parts.get("BYDAY", "").split(",")):
        number, day = re.fullmatch(r"(-?\d*)(\w\w)", code).groups()
        (ordinal if number else plain).append(DAYS[day](int(number)) if number else DAYS[day])
    # dateutil wants a day to match both lists when plain and ordinal weekdays are mixed; RFC 5545 has one list. Take the union.
    lists = [days for days in (plain, ordinal) if days] or [None]
    rules = du.rruleset()
    for days in lists:
        rules.rrule(du.rrule(byweekday=days, **kwargs))
    if reading["anchor"] and ("until" not in kwargs or anchor <= kwargs["until"]):
        rules.rdate(anchor)
    return iter(rules), count


def evaluate(rule, anchor, after, zone, reading):
    start = parse_local(anchor)
    date_only = "T" not in anchor
    is_instant = after.endswith("Z")
    frozen = reading.get("frozen", False)
    limit = parse_local(after.rstrip("Z"))
    if is_instant and not reading["instant"]:
        limit = limit.replace(tzinfo=timezone.utc).astimezone(ZoneInfo(zone)).replace(tzinfo=None)
        is_instant = False
    occurrences, count = series(rule, start, reading)
    if not reading["gap"] and zone != "-":
        occurrences = (o for o in occurrences if not in_gap(o, zone))
    for occurrence in islice(occurrences, count):
        if (to_instant(occurrence, zone, frozen) if is_instant else occurrence) > limit:
            text = occurrence.strftime("%Y-%m-%d" if date_only else "%Y-%m-%dT%H:%M")
            text = text.rjust(10 if date_only else 16, "0")
            return text, "-" if zone == "-" else to_instant(occurrence, zone, frozen).strftime("%Y-%m-%dT%H:%MZ")
    return "none", "-"


def read(path):
    with open(path, encoding="utf-8", newline="") as handle:
        rows = [r for r in csv.reader(handle, delimiter="\t", quoting=csv.QUOTE_NONE) if r and not r[0].startswith("#")]
    return [dict(zip(rows[0], row, strict=True)) for row in rows[1:]]


def main(mode, path):
    print("python-dateutil", importlib.metadata.version("python-dateutil"), " tzdata", importlib.metadata.version("tzdata"))
    rows, wrong, tag_errors, changed, late = read(path), 0, 0, dict.fromkeys(SPEC, 0), 0
    for row in rows:
        args = row["rule"], row["anchor"], row["after"], row["zone"]
        want = row["expected"], row["instant"]
        got = evaluate(*args, SPEC)
        if got != want and mode == "random" and row["zone"] != "-" and evaluate(*args, {**SPEC, "frozen": True}) == want:
            late += 1
        elif got != want:
            wrong += 1
            print("DIFFERS", row["id"], *args, "expected", want, "dateutil", got)
        if mode != "corpus":
            continue
        for tag in SPEC:
            other = evaluate(*args, {**SPEC, tag: False})
            changed[tag] += other != got
            if (other != got) != ("[%s]" % tag in row["note"]):
                tag_errors += 1
                print("TAG", row["id"], tag, "other reading gives", other[0], "| note:", row["note"])
            elif other != got and other[0] not in row["note"]:
                tag_errors += 1
                print("NOTE", row["id"], tag, "other reading gives", other[0], "but the note does not say so:", row["note"])
    if late:
        print("%d rows differ, and agree when the clock changes stop after 2037 as in timezone 0.11.2" % late)
    print("rows %d  different %d" % (len(rows), wrong), " tag errors %d  rows per reading %s" % (tag_errors, changed) if mode == "corpus" else "")
    return 1 if wrong or tag_errors else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
