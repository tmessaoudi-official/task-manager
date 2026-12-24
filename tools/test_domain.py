#!/usr/bin/env python3
"""Proves the tests of app/lib/domain: with one planted error at a time, the tests of its file must fail.

Usage: python3 tools/test_domain.py [part of a file or error name]        needs Flutter and `flutter pub get` in app/
"""
import concurrent.futures
import pathlib
import shutil
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent

# file in app/lib/domain, name, the text to change, the error
CASES = [
    ("quick_add", "longest wins", "(b.end - b.start) - (a.end - a.start)", "(a.end - a.start) - (b.end - b.start)"),
    ("quick_add", "logical day", "today = logicalDay(now, zone, dayStart: settings.dayStart)", "today = dateOf(toWall(now, zone))"),
    ("quick_add", "today before day start", "date == null || date.today && today != calendar", "date == null"),
    ("quick_add", "night after", "nightAfter: small || late && (clock.midnight || minute < settings.dayStart)", "nightAfter: small"),
    ("quick_add", "today midnight", "time!.nightAfter || date.today && time.midnight", "time!.nightAfter"),
    ("quick_add", "one minute ahead", "now.add(const Duration(minutes: 1))) ?", "now) ?"),
    ("quick_add", "round up", "const Duration(minutes: 1) - const Duration(microseconds: 1)", "Duration.zero"),
    ("quick_add", "week start", "7 + (weekday - settings.weekStart) % 7", "8 + (weekday - settings.weekStart) % 7"),
    ("quick_add", "article a", "language == Language.fr || source.slice", "true || source.slice"),
    ("quick_add", "28 days", "minutes <= 28 * 1440", "minutes <= 60 * 1440"),
    ("quick_add", "short words of the other language", "if (!own && word.length <= 3) return null;", ""),
    ("quick_add", "small hours come after", "nightAfter: small || late", "nightAfter: late"),
    ("quick_add", "tonight at 12", "(hour == 12 || hour >= 1 && hour < 4)", "(hour >= 1 && hour < 4)"),
    ("quick_add", "tonight at 1:30", "(hour == 12 || hour >= 1 && hour < 4)", "(hour == 12)"),
    ("quick_add", "small hours only tonight", "part == _Part.night && !clock.half && (hour", "!clock.half && (hour"),
    ("quick_add", "du matin", "spoken, afterClock: true) ??", "spoken) ??"),
    ("quick_add", "du soir in an English app", "Language.values[1 - spoken.index], afterClock", "spoken, afterClock"),
    ("quick_add", "9 am", r"(\d{2}))?\s*(am|pm)", r"(\d{2}))?(am|pm)"),
    ("quick_add", "13 pm", "hour < 1 || hour > 12 ||", "hour < 1 ||"),
    ("quick_add", "ordinal ending", "if (!_isOrdinal(day, match.namedGroup('nth'))) return null;", ""),
    ("quick_add", "2000 steps", "int.parse(year!) < today.year", "false"),
    ("quick_add", "comma before the year", "[_dayMonthEn, _monthDayEn, _monthDayYearEn]", "[_dayMonthEn, _monthDayEn]"),
    ("nag_plan", "quiet end", "minute >= start || minute < end;", "minute >= start || minute <= end;"),
    ("nag_plan", "alarm ignores quiet", "if (level != NagLevel.alarm) at", "at"),
    ("nag_plan", "repeated hour", "held.isBefore(at) ?", "false ?"),
    ("zone", "first of two", "in {before, after}", "in {after, before}"),
    ("zone", "gap", "return wall.subtract(before);", "return wall.subtract(after);"),
    ("zone", "day start", "return instant.isBefore(start) ? date.subtract(const Duration(days: 1)) : date;", "return date;"),
    ("zone", "a day before", "due.add(Duration(days: offsetMin ~/ _day))", "due"),
    ("sort_key", "limit of a fraction", "number + _middle(fraction, after.substring(number.length))", "number + _middle(fraction, null)"),
    ("sort_key", "next number", "return next.compareTo(after) < 0 ? next : number + _middle(fraction, null);", "return next;"),
    ("sort_key", "carry", "digits[at--] = empty;", "at--;"),
    ("sort_key", "from Z to a", "'Z' when by > 0 => 'a',", ""),
    ("sort_key", "equal neighbours", "before.compareTo(after) >= 0", "before.compareTo(after) > 0"),
    ("sort_key", "room for a digit", "if (to - from > 1)", "if (to - from > 0)"),
]


def run(home, name, old, new):
    shutil.copytree(ROOT / "app", home / "app", ignore=shutil.ignore_patterns("build", "android"), symlinks=True)
    for part in ("packages", "docs", "tools"):
        (home / part).symlink_to(ROOT / part)
    path = home / "app/lib/domain" / f"{name}.dart"
    text = path.read_text()
    if text.count(old) != 1:
        return f"the text to change is there {text.count(old)} times"
    path.write_text(text.replace(old, new))
    command = ["timeout", "120", "flutter", "test", "--no-pub", "--reporter", "compact", f"test/domain/{name}_test.dart"]
    done = subprocess.run(command, cwd=home / "app", capture_output=True, text=True)
    log = done.stdout + done.stderr
    if done.returncode == 124:
        return "no result after 120 seconds"
    if "Compilation failed" in log or "[E]" not in log and done.returncode:
        return "the tests did not run:\n" + log[-800:]
    return "caught" if done.returncode else "MISSED"


def main():
    cases = [case for case in CASES if len(sys.argv) < 2 or sys.argv[1] in f"{case[0]}: {case[1]}"]
    if not cases:
        sys.exit(f"no planted error is called {sys.argv[1]}")
    with tempfile.TemporaryDirectory() as tmp, concurrent.futures.ThreadPoolExecutor(4) as pool:
        jobs = [pool.submit(run, pathlib.Path(tmp) / str(n), name, old, new) for n, (name, _, old, new) in enumerate(cases)]
        results = [job.result() for job in jobs]
    for (name, label, _, _), result in zip(cases, results):
        print(f"{name}: {label}: {result}")
    caught = results.count("caught")
    print(f"{caught} of {len(cases)} planted errors caught")
    sys.exit(0 if caught == len(cases) else 1)


if __name__ == "__main__":
    main()
