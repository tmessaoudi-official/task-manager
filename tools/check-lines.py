#!/usr/bin/env python3
"""Which share of the lines of app/lib/domain the tests run (QLT-002). It says nothing about what the tests would notice: test_domain.py does.

Usage: python3 tools/check-lines.py [--prove]        after `flutter test --coverage` in app/
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FLOOR = 90
NO_LINES = {"lib/domain/clock.dart"}   # an interface: nothing in it can run


def findings(report, files):
    run, lines, name = {}, {}, None
    for line in report.splitlines():
        if line.startswith("SF:"):
            name = line[3:]
        elif line.startswith("DA:") and name.startswith("lib/domain/"):
            lines[name] = lines.get(name, 0) + 1
            run[name] = run.get(name, 0) + (int(line.split(",")[1]) > 0)
    found = [f"{name}: no test loads it" for name in sorted(files - NO_LINES - set(lines))]
    share = 100 * sum(run.values()) / max(sum(lines.values()), 1)
    if share < FLOOR:
        found.append(f"tests run {share:.1f}% of the lines of the domain, not {FLOOR}%")
    return found, f"tests run {sum(run.values())} of {sum(lines.values())} lines of the domain, {share:.1f}%"


def prove(report, files):
    planted = {
        "a file that no test loads": (report, files | {"lib/domain/new.dart"}),
        "a report without the domain": ("", files),
        "too few lines": ("\n".join(line.split(",")[0] + ",0" if line.startswith("DA:") and n % 5 == 0 else line for n, line in enumerate(report.splitlines())), files),
    }
    missed = [name for name, case in planted.items() if not findings(*case)[0]]
    print(f"{len(planted) - len(missed)} of {len(planted)} planted errors caught", *missed, sep="\n")
    return bool(missed)


def main():
    app = ROOT / "app"
    report = (app / "coverage/lcov.info").read_text()
    files = {file.relative_to(app).as_posix() for file in (app / "lib/domain").rglob("*.dart")}
    if "--prove" in sys.argv:
        sys.exit(prove(report, files))
    found, summary = findings(report, files)
    print(*found, summary, sep="\n")
    sys.exit(bool(found))


if __name__ == "__main__":
    main()
