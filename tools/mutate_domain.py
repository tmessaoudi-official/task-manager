#!/usr/bin/env python3
"""Plants mechanical errors in one file of app/lib/domain and lists those that its test does not see.

tools/test_domain.py holds errors that somebody thought of; this one asks what nobody thought of. It turns comparisons, signs,
conditions and numbers around, drops entries of a list and alternatives of a pattern, one at a time. Not a gate: some survivors
change nothing that anybody can see. Read each one, then write the missing test or leave it.

Usage: python3 tools/mutate_domain.py FILE [every Nth error]        FILE without .dart, e.g. quick_add; needs Flutter
"""
import pathlib
import re
import shutil
import sys
import tempfile

import test_domain

SWAPS = [(" && ", " || "), (" || ", " && "), (" < ", " <= "), (" <= ", " < "), (" > ", " >= "), (" >= ", " > "), (" == ", " != "),
         (" != ", " == "), (" + ", " - "), (" - ", " + "), ("true", "false"), ("false", "true"), (".isBefore(", ".isAfter("),
         (".isAfter(", ".isBefore("), (".first", ".last"), (".last", ".first"), ("if (!", "if ("), ("_max(", "min(")]
STRING = re.compile(r"r?'(?:\\.|[^'\\])*'|r?\"(?:\\.|[^\"\\])*\"")


def mutants(text):
    """(line number, what changes, the whole text with the error) for every place."""
    lines, start = text.split("\n"), 0
    for number, line in enumerate(lines, 1):
        code = line.split(" // ")[0]
        here, start = start, start + len(line) + 1
        if not code.strip() or code.lstrip().startswith(("//", "import", "export", "part ")):
            continue
        strings = [match.span() for match in STRING.finditer(code)]
        outside = lambda at: all(not (a <= at < b) for a, b in strings)

        def change(at, old, new):
            return number, f"{old.strip()} -> {new.strip() or 'gone'} in {code.strip()[:110]}", text[:here + at] + new + text[here + at + len(old):]

        for old, new in SWAPS:
            at = code.find(old)
            while at >= 0:
                if outside(at) and (old.strip() not in ("true", "false") or re.fullmatch(r"\W?", code[at + len(old):at + len(old) + 1])):
                    yield change(at, old, new)
                at = code.find(old, at + 1)
        for match in re.finditer(r"(?<![\w.$])\d+(?![\w.])", code):
            if outside(match.start()):
                yield change(match.start(), match[0], str(int(match[0]) + 1))
        if re.fullmatch(r"\s+(\?_?\w+\(.*\)|if \(.*\) .*|\?\w+),", code):
            yield number, f"gone: {code.strip()[:110]}", text[:here] + text[here + len(line) + 1:]
        for a, b in strings:
            if code[a] != "r" and "|" not in code[a:b]:
                continue
            for match in re.finditer(r"\|[\w' .-]+(?=[|)'\"])", code[a:b]):
                if match.end() < b - a or code[b - 1] != match[0][-1]:
                    yield change(a + match.start(), match[0].rstrip("'\""), "")
            for match in re.finditer(r"(?<=[(])[\w' .-]+\|", code[a:b]):
                yield change(a + match.start(), match[0], "")


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    name, step = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 1
    text = (test_domain.ROOT / f"app/lib/domain/{name}.dart").read_text()
    chosen = list(mutants(text))[::step]
    seen = broken = 0
    for begin in range(0, len(chosen), 40):   # a few at a time, for verdicts() has a time limit
        part = list(enumerate(chosen))[begin:begin + 40]
        with tempfile.TemporaryDirectory() as tmp:
            app = pathlib.Path(tmp) / "app"
            shutil.copytree(test_domain.ROOT / "app", app, ignore=shutil.ignore_patterns("build", "android"), symlinks=True)
            for other in ("packages", "docs", "tools"):
                (app.parent / other).symlink_to(test_domain.ROOT / other)
            for number, (_, _, changed) in part:
                assert test_domain.plant(app, number, name, text, changed) is None
            found = test_domain.verdicts(app, [f"{name}_{number}_test.dart" for number, _ in part])
        for number, (line, what, _) in part:
            result = found[f"{name}_{number}_test.dart"]
            seen += result.startswith("caught")
            broken += "compile" in result
            if not result.startswith("caught") and "compile" not in result:
                print(f"{name}.dart:{line}: {what}: {result}", flush=True)
    print(f"{name}: {seen} of {len(chosen) - broken} errors seen, {broken} more did not compile")


if __name__ == "__main__":
    main()
