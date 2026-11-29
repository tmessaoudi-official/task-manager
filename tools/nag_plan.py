#!/usr/bin/env python3
"""Reference implementation of the nag chain plan (spec: docs/spec/03-reminders-nag.md, NAG-003..NAG-006).

This is the executable definition of `planChain`. The Dart, Kotlin and Swift
implementations must produce the same output for every row of
docs/spec/corpus/nag-plan.tsv. Times are wall-clock minutes counted from local
midnight of the day the reminder is scheduled (day 0), so 1500 means day 1, 01:00.
"""

# Minutes after the scheduled time at which each fire would happen with no quiet hours.
OFFSETS = {
    "whisper": [0],
    "nudge": [0, 10, 30],
    "nag": [0, 5, 15, 30, 60, 120, 240],
    "alarm": [0, 2, 5, 10, 15, 20, 30],
}

# Notification channel used by each fire. Consecutive fires change channel so the alert varies.
CHANNELS = {
    "whisper": ["quiet"],
    "nudge": ["gentle", "firm", "firm"],
    "nag": ["gentle", "firm", "firm", "insistent", "insistent", "urgent", "urgent"],
    "alarm": ["alarm"] * 7,
}

DAY = 1440


def in_quiet(minute, quiet_start, quiet_end):
    """True when wall-clock `minute` (any day) falls inside [quiet_start, quiet_end)."""
    if quiet_start == quiet_end:
        return False
    m = minute % DAY
    if quiet_start < quiet_end:
        return quiet_start <= m < quiet_end
    return m >= quiet_start or m < quiet_end


def defer(minute, quiet_start, quiet_end):
    """Move a fire that falls inside quiet hours to the moment quiet hours end."""
    if not in_quiet(minute, quiet_start, quiet_end):
        return minute
    day_start = minute - (minute % DAY)
    end = day_start + quiet_end
    if end <= minute:
        end += DAY
    return end


def plan_chain(level, t0, quiet_start, quiet_end):
    """Return [(step, fire_minute, channel)] for one reminder run.

    Rules:
    - step 0 always fires at t0, even inside quiet hours: the user chose that time.
    - each later step fires one gap after the previous fire; a fire that would land
      inside quiet hours is held until quiet hours end, and the chain continues from there.
    - the alarm level ignores quiet hours.
    """
    offsets = OFFSETS[level]
    channels = CHANNELS[level]
    fires = [(0, t0, channels[0])]
    previous = t0
    for step in range(1, len(offsets)):
        candidate = previous + (offsets[step] - offsets[step - 1])
        if level != "alarm":
            candidate = defer(candidate, quiet_start, quiet_end)
        fires.append((step, candidate, channels[step]))
        previous = candidate
    return fires


def fmt(minute):
    return "d%d %02d:%02d" % (minute // DAY, (minute % DAY) // 60, minute % 60)


def parse_clock(text):
    """'21:50' -> 1310 ; 'd1 07:00' -> 1860."""
    day = 0
    text = text.strip()
    if text.startswith("d"):
        head, text = text.split(" ", 1)
        day = int(head[1:])
    hours, minutes = text.split(":")
    return day * DAY + int(hours) * 60 + int(minutes)


def render(level, t0, quiet_start, quiet_end):
    return ", ".join("%s/%s" % (fmt(m), c) for _, m, c in plan_chain(level, t0, quiet_start, quiet_end))


if __name__ == "__main__":
    import sys

    if len(sys.argv) != 5:
        sys.exit("usage: nag_plan.py <level> <t0 HH:MM> <quiet_start HH:MM> <quiet_end HH:MM>")
    print(render(sys.argv[1], parse_clock(sys.argv[2]), parse_clock(sys.argv[3]), parse_clock(sys.argv[4])))
