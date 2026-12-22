"""Puts deliberate errors into a copy of the prototype, one at a time, and runs the corpus test on each.

    python3 spikes/recurrence/tool/deliberate_errors.py var/recurrence        (after `dart pub get` in spikes/recurrence)

The copy is a new directory under the one given and is removed at the end. The delivered files are only read.

Each error gets one line:
  RED      at least one corpus row failed, so a test went red
  STOPPED  the test did not end within the time limit; the line says which row was running and whether any row had failed
  GREEN    no test went red: the corpus does not find this error
  BROKEN   the changed code did not load, so nothing was tested
The unchanged copy is tested first and last and must pass. The exit code is 0 when that holds and every line is RED or
STOPPED.
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

LIMIT = 45  # seconds for one run; the unchanged code needs a few
SPIKE = Path(__file__).resolve().parent.parent
CORPUS = SPIKE.parent.parent / "docs/spec/corpus/recurrence.tsv"

# What the error does, the file under lib/src, the delivered code, the code put in its place.
ERRORS = [
    ("ordinal weekday counted from day 0 of the month", "direct_engine.dart", "(day.day - 1) ~/ 7", "day.day ~/ 7"),
    ("last weekday found one day too early", "direct_engine.dart", "day.day + 7 > daysInMonth", "day.day + 7 >= daysInMonth"),
    ("week starts on Sunday", "direct_engine.dart", "day.day - (day.weekday - 1) + 7", "day.day - day.weekday % 7 + 7"),
    ("anchor not counted by COUNT", "direct_engine.dart", "var seen = 1;", "var seen = 0;"),
    ("UNTIL excludes its own day", "direct_engine.dart", "day.isAfter(until)", "!day.isBefore(until)"),
    ("an occurrence equal to `after` is returned", "direct_engine.dart", "occurrence.isAfter(after)", "!occurrence.isBefore(after)"),
    ("a day must match every BYDAY entry", "direct_engine.dart", "rule.byDay.any(weekday)", "rule.byDay.every(weekday)"),
    ("COUNT starts at the period of `after`", "direct_engine.dart", "count != null ? 0 :", "false ? 0 :"),
    ("the search ends at the year 2500", "direct_engine.dart", "if (start.year > _lastYear) return null;", "if (start.year > 2500) return null;"),
    ("the second of two equal local times", "zone.dart", "{before, after}", "{after, before}"),
    ("a removed local time is moved back, not forward", "zone.dart", "return wall.subtract(before);", "return wall.subtract(after);"),
    (
        "a completion is compared on the wall clock",
        "engine.dart",
        "while (next != null && !toInstant(next, zone).isAfter(limit))",
        "while (next != null && !next.isAfter(toWall(limit, zone)))",
    ),
    ("an anchor after UNTIL is returned", "engine.dart", "dayOf(anchor).isAfter(until) ? null : anchor", "false ? null : anchor"),
    ("package: UNTIL is midnight", "package_engine.dart", "?.add(const Duration(hours: 23, minutes: 59))", ""),
    ("package: an anchor off the pattern is not counted", "package_engine.dart", "when !_matches(series, anchor)", "when false"),
]


def run_corpus_test(spike):
    """Returns (ended in time, exit code, names of the failed rows, name of the running row, passed rows, loaded)."""
    process = subprocess.Popen(
        ["dart", "test", "-r", "json", "test/corpus_test.dart"],
        cwd=spike, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, start_new_session=True,
    )
    try:
        output, _ = process.communicate(timeout=LIMIT)
        ended = True
    except subprocess.TimeoutExpired:
        # The test runs in a child process of `dart`, so the whole group is ended.
        os.killpg(process.pid, signal.SIGKILL)
        output, _ = process.communicate()
        ended = False
    names, failed, passed, running, loaded = {}, [], 0, None, True
    for line in output.splitlines():
        if not line.startswith("{"):
            continue
        try:
            event = json.loads(line)
        except json.JSONDecodeError:  # the last line of a stopped run can be cut
            continue
        if event["type"] == "testStart":
            names[event["test"]["id"]] = running = event["test"]["name"]
        elif event["type"] == "testDone":
            name = names[event["testID"]]
            running = None
            if name.startswith("loading "):
                loaded = loaded and event["result"] == "success"
            elif event["result"] == "success":
                passed += 1
            else:
                failed.append(" ".join(name.split()[:2]))
    return ended, process.returncode, failed, running, passed, loaded


def main(parent):
    before = {path: path.read_bytes() for path in sorted((SPIKE / "lib").rglob("*.dart"))}
    good = True
    with tempfile.TemporaryDirectory(prefix="deliberate-errors-", dir=parent) as root:
        spike = Path(root) / "spikes/recurrence"
        shutil.copytree(SPIKE, spike, ignore=shutil.ignore_patterns(".dart_tool", "__pycache__"))
        corpus = Path(root) / "docs/spec/corpus/recurrence.tsv"
        corpus.parent.mkdir(parents=True)
        shutil.copyfile(CORPUS, corpus)
        subprocess.run(["dart", "pub", "get", "--offline", "--enforce-lockfile"], cwd=spike, check=True, stdout=subprocess.DEVNULL)

        def control():
            start = time.monotonic()
            ended, code, failed, _, passed, _ = run_corpus_test(spike)
            fine = ended and code == 0 and not failed and passed > 0
            print("unchanged copy: %s, %d tests passed, %.0f s" % ("GREEN" if fine else "NOT GREEN", passed, time.monotonic() - start), flush=True)
            return fine

        good &= control()
        tally = dict.fromkeys(("RED", "STOPPED", "GREEN", "BROKEN"), 0)
        for number, (what, name, old, new) in enumerate(ERRORS, 1):
            path = spike / "lib/src" / name
            source = path.read_text(encoding="utf-8")
            if source.count(old) != 1:
                sys.exit("%s: %r stands there %d times, expected once" % (name, old, source.count(old)))
            path.write_text(source.replace(old, new), encoding="utf-8")
            ended, code, failed, running, _, loaded = run_corpus_test(spike)
            path.write_text(source, encoding="utf-8")
            rows = "%d failed: %s%s" % (len(failed), ", ".join(failed[:4]), ", ..." if len(failed) > 4 else "")
            if not ended:
                verdict, detail = "STOPPED", "after %d s in %s; %s" % (LIMIT, running or "no test", rows if failed else "no test went red")
            elif not loaded:
                verdict, detail = "BROKEN", "the changed code did not load"
            elif failed:
                verdict, detail = "RED", rows
            else:
                verdict, detail = "GREEN" if code == 0 else "BROKEN", "exit code %d, no failed test" % code
            tally[verdict] += 1
            print("%2d %-7s  %-52s %-19s | %s" % (number, verdict, what, name, detail), flush=True)
        good &= control()
    if before != {path: path.read_bytes() for path in sorted((SPIKE / "lib").rglob("*.dart"))}:
        print("the delivered files changed during the run")
        good = False
    print("%d errors: " % len(ERRORS) + ", ".join("%d %s" % (n, verdict) for verdict, n in tally.items()))
    return 0 if good and not tally["GREEN"] and not tally["BROKEN"] else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
