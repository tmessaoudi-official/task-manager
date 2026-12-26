#!/usr/bin/env python3
"""Reference implementation of the adaptive rules of docs/spec/16-adaptive.md.

Every rule is a pure function of its input text: no clock, no database, no network.
Dates and ages are passed in. The Dart implementation must return the same result for
every row of docs/spec/corpus/adaptive.tsv (requirement ADP-001); tools/check-spec.py
verifies that this file does.

Input cells are 'key=value;key=value' unless stated otherwise; lists are comma-separated;
'-' means none.

Usage: python3 tools/adapt_rules.py <rule> '<input>'
"""
import datetime
import re
import sys
import unicodedata

SNOOZE_DEFAULT = ["10m", "1h", "evening"]
LEVEL_DOWN = {"alarm": "nag", "nag": "nudge"}
WEEKDAYS = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
STOP_WORDS = set(
    "a an the to of for and or in on at my with "
    "le la les un une des de du au aux et ou en pour mon ma mes avec".split())


def pairs(text):
    result = {}
    for part in text.split(";"):
        key, value = part.split("=", 1)
        result[key.strip()] = value.strip()
    return result


def items(text):
    return [] if text == "-" else [cell.strip() for cell in text.split(",")]


def days_ago(text):
    return None if text == "-" else int(text)


def within(text, limit):
    """True when something happened fewer than `limit` days ago."""
    value = days_ago(text)
    return value is not None and value < limit


def snooze_order(text):
    """ADP-011. Input: uses/done per choice over the last 90 days. Output: the order of the three same-day choices."""
    fields = pairs(text)
    rates = {}
    for choice in SNOOZE_DEFAULT:
        uses, done = (int(number) for number in fields[choice].split("/"))
        if uses >= 5:
            rates[choice] = (done, uses)
    best = None
    for choice in SNOOZE_DEFAULT:  # a tie keeps the earlier choice of the default order
        if choice in rates and (best is None or rates[choice][0] * rates[best][1] > rates[best][0] * rates[choice][1]):
            best = choice
    default = ",".join(SNOOZE_DEFAULT)
    if best is None or best == SNOOZE_DEFAULT[0]:
        return default
    done, uses = rates[best]
    if done * 2 < uses:  # the best choice still ends in "done" less than half the time
        return default
    return ",".join([best] + [choice for choice in SNOOZE_DEFAULT if choice != best])


def level(text):
    """ADP-013 and ADP-014. Input: the level of a recurring task, the outcomes (K kept, L late, B broken) and
    snooze counts of its counting runs at that level, newest first, and days since a level proposal for this
    task was last accepted ('changed') and last dismissed."""
    fields = pairs(text)
    current = fields["level"]
    runs = items(fields["runs"])
    snoozes = [int(number) for number in items(fields["snoozes"])]
    if within(fields["changed"], 30) or within(fields["dismissed"], 30):
        return "none"
    if current == "nudge" and runs[:5].count("B") >= 3:
        return "raise:nag"
    if current in LEVEL_DOWN and len(runs) >= 8 and all(run == "K" for run in runs[:8]) and not any(snoozes[:8]):
        return "lower:" + LEVEL_DOWN[current]
    return "none"


def significant_words(title):
    text = title.lower().replace("œ", "oe").replace("æ", "ae")
    text = "".join(ch for ch in unicodedata.normalize("NFD", text) if unicodedata.category(ch) != "Mn")
    return {word for word in re.split(r"[^a-z0-9]+", text) if (len(word) >= 2 or word.isdigit()) and word not in STOP_WORDS}


def duplicate(text):
    """ADP-020. Input: 'draft title | existing title'."""
    draft, existing = text.split(" | ")
    first, second = significant_words(draft), significant_words(existing)
    if not first or not second:
        return "no"
    if first == second:
        return "yes"
    return "yes" if len(first & second) * 4 >= len(first | second) * 3 else "no"


def label(text):
    """ADP-021. Input: per significant word of the draft, 'word=total/top:name': how many tasks of the last
    180 days contain the word, how many of those carry the most frequent project (or tag), and its name."""
    best = {}
    for word, value in pairs(text).items():
        if word.isdigit():
            continue
        counts, name = value.split(":", 1)
        total, top = (int(number) for number in counts.split("/"))
        if total >= 3 and top * 5 >= total * 4:
            best[name] = max(best.get(name, 0), top)
    ranked = sorted(best.items(), key=lambda entry: -entry[1])
    if not ranked or (len(ranked) > 1 and ranked[0][1] == ranked[1][1]):
        return "none"
    return ranked[0][0]


def last_day_of_month(day):
    return (day + datetime.timedelta(days=1)).month != day.month


def month_index(day):
    return day.year * 12 + day.month


def repeat(text):
    """ADP-022. Input: the dates of the three most recent tasks with the same title, oldest first."""
    dates = [datetime.date.fromisoformat(cell) for cell in items(text)]
    if len(dates) != 3:
        return "none"
    first, second, third = dates
    gaps = ((second - first).days, (third - second).days)
    if gaps == (1, 1):
        return "FREQ=DAILY"
    if gaps == (7, 7):
        return "FREQ=WEEKLY;BYDAY=" + WEEKDAYS[third.weekday()]
    if gaps == (14, 14):
        return "FREQ=WEEKLY;INTERVAL=2;BYDAY=" + WEEKDAYS[third.weekday()]
    months = (month_index(second) - month_index(first), month_index(third) - month_index(second))
    if months == (1, 1):
        if first.day == second.day == third.day:
            return "FREQ=MONTHLY;BYMONTHDAY=%d" % third.day
        if all(last_day_of_month(day) for day in dates):
            return "FREQ=MONTHLY;BYMONTHDAY=-1"
    if months == (12, 12) and first.day == second.day == third.day:
        return "FREQ=YEARLY"
    return "none"


def day_fit(text):
    """ADP-030. Input: the task's minutes (estimate times ratio) and, for each following day starting tomorrow,
    'planned load/capacity' in minutes, the load without this task, then '-minutes' when the calendar takes some. A day whose
    capacity is 0 before the calendar has no working hours and no label. Output: 'first day with room|label per day'."""
    fields = pairs(text)
    task = int(fields["task"])
    labels = []
    first = "none"
    for index, cell in enumerate(items(fields["days"]), 1):
        load, hours = cell.split("/")
        capacity, _, busy = hours.partition("-")
        if int(capacity) == 0:
            labels.append("-")
            continue
        capacity = max(int(capacity) - int(busy or 0), 0)
        total = int(load) + task
        if total * 10 <= capacity * 8:
            labels.append("fits")
            if first == "none":
                first = str(index)
        elif total <= capacity:
            labels.append("tight")
        else:
            labels.append("over")
    return first + "|" + ",".join(labels)


def inbox_sort(text):
    """ADP-032. Input: the age in days of each open Inbox task without a due and without a reminder, days since
    Later was last chosen on the card, and days since a round of Sort now last ended."""
    fields = pairs(text)
    waiting = sum(1 for age in items(fields["ages"]) if int(age) > 7)
    if waiting < 5 or within(fields["later"], 7) or within(fields["round"], 7):
        return "none"
    return "show:%d" % waiting


def forgotten_list(text):
    """ADP-042. Input: unchecked checkbox lines that are not task links, days since the note was edited,
    whether it is archived, and days since this proposal was last dismissed for the note."""
    fields = pairs(text)
    if int(fields["unchecked"]) < 1 or int(fields["idle"]) < 14 or fields["archived"] == "1":
        return "no"
    return "no" if within(fields["dismissed"], 30) else "yes"


def fatigue(text):
    """ADP-006. Input: the states of one rule's decided proposals, newest first (A accepted, D dismissed),
    and days since the user was last asked whether to turn the rule off."""
    fields = pairs(text)
    states = items(fields["states"])
    if len(states) < 10 or within(fields["asked"], 60):
        return "none"
    return "ask" if states[:10].count("D") >= 6 else "none"


# rule name -> (function, the result that means "the rule stays silent")
RULES = {
    "snooze_order": (snooze_order, ",".join(SNOOZE_DEFAULT)),
    "level": (level, "none"),
    "duplicate": (duplicate, "no"),
    "label": (label, "none"),
    "repeat": (repeat, "none"),
    "day_fit": (day_fit, "none"),
    "inbox_sort": (inbox_sort, "none"),
    "forgotten_list": (forgotten_list, "no"),
    "fatigue": (fatigue, "none"),
}


def run(rule, text):
    return RULES[rule][0](text)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in RULES:
        sys.exit("usage: adapt_rules.py <%s> '<input>'" % "|".join(sorted(RULES)))
    print(run(sys.argv[1], sys.argv[2]))
