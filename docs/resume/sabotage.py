#!/usr/bin/env python3
"""Run each mutation on a throwaway copy of the spec and require the checker to fail for the stated reason."""
import pathlib, shutil, subprocess, sys, tempfile, re
REPO = pathlib.Path(sys.argv[1])

def sub(path, old, new, count=1):
    def apply(root):
        p = root / path; s = p.read_text(encoding="utf-8")
        assert old in s, "mutation target not found in %s: %r" % (path, old[:50])
        p.write_text(s.replace(old, new, count), encoding="utf-8")
    return apply

def drop_lines(path, predicate):
    def apply(root):
        p = root / path; lines = p.read_text(encoding="utf-8").split("\n")
        kept = [l for l in lines if not predicate(l)]
        assert len(kept) < len(lines), "no line dropped in %s" % path
        p.write_text("\n".join(kept), encoding="utf-8")
    return apply

C16 = "docs/spec/16-adaptive.md"; TSV = "docs/spec/corpus/adaptive.tsv"
CASES = [
 ("hosted model wording", sub("docs/spec/14-later-phases.md", "Optional on-phone model.", "Optional hosted model."), "paid AI wording (ruling R8): hosted model"),
 ("own key wording", sub("docs/spec/01-product.md", "Withdrawn on 2026-11-29", "Uses the user's own key; withdrawn on 2026-11-29"), "paid AI wording (ruling R8): the user's own key"),
 ("vendor name", sub(C16, "no AI model, no network, no cost per use", "no AI model except Anthropic, no network"), "AI vendor or model name"),
 ("AI in a paid option", sub("docs/spec/14-later-phases.md", "A paid option for hosted sync (decision D12)", "A paid option for hosted sync and AI (decision D12)"), "AI in a paid option"),
 ("expected value changed in a test row", sub(TSV, "rent=5/4:Home\tHome\t", "rent=5/4:Home\tnone\t"), "(AD44): expected result differs from tools/adapt_rules.py: Home"),
 ("threshold changed in the reference function", sub("tools/adapt_rules.py", "top * 5 >= total * 4", "top * 2 >= total"), "(AD43): expected result differs from tools/adapt_rules.py: Work"),
 ("level floor removed in the reference function", sub("tools/adapt_rules.py", 'LEVEL_DOWN = {"alarm": "nag", "nag": "nudge"}', 'LEVEL_DOWN = {"alarm": "nag", "nag": "nudge", "nudge": "whisper"}'), "(AD21): expected result differs from tools/adapt_rules.py: lower:whisper"),
 ("expected outcome changed in a test row", sub("docs/spec/corpus/outcomes.tsv", "12-03 09:00 kept/info, 12-04 09:00 kept", "12-03 09:00 late, 12-04 09:00 kept"), "(OC01): expected runs differ from tools/promises.py"),
 ("an early reminder makes a promise again", sub("tools/promises.py", "r.step0(due) >= instant(due)]", "True]"), "expected runs differ from tools/promises.py"),
 ("an ignored task no longer rings", sub("tools/promises.py", 'return self.repeat in ("daily", "weekly")', "return False"), "expected alerts differ from tools/promises.py"),
 ("one row of the outcomes removed", drop_lines("docs/spec/corpus/outcomes.tsv", lambda l: l.startswith("OC07\t")), "has 53 rows, but CORPUS_ROWS says 54"),
 ("all silent rows of one rule removed", drop_lines(TSV, lambda l: "\tduplicate\t" in l and "\tno\t" in l), "rule duplicate needs at least one row where it stays silent"),
 ("rule not named in the chapter", sub(C16, "`forgotten_list`", "forgotten list", 99), "rule `forgotten_list` of tools/adapt_rules.py is not named in the chapter"),
 ("unknown rule in a test row", sub(TSV, "AD74\tinbox_sort", "AD74\tinbox_guess"), "unknown rule 'inbox_guess'"),
 ("milestone M6 heading removed", sub("docs/spec/13-milestones.md", "## M6 — Adaptive rules", "## Adaptive rules"), "no heading for milestone M6"),
 ("requirement tagged with an unknown milestone", sub(C16, "**ADP-032** · M6 · both", "**ADP-032** · M7 · both"), "ADP-032 has unknown milestone 'M7'"),
 ("accept line removed", drop_lines(C16, lambda l: l.startswith("- Accept: the `inbox_sort` rows")), "ADP-032 has no '- Accept:' line"),
 ("reference to an undefined requirement", sub(C16, "(ADP-031), a level proposal", "(ADP-099), a level proposal"), "reference to undefined requirement ADP-099"),
 ("blocks link kind removed from the schema", sub("docs/spec/schema.sql", "'made_from','related','blocks'", "'made_from','related'"), "smoke test: a valid insert was rejected"),
 ("suggestions state rule removed from the schema", sub("docs/spec/schema.sql", "  CHECK ((state = 'shown') = (decided_at IS NULL))\n", "  CHECK (1)\n"), "the schema accepted an accepted suggestion with no decision time"),
 ("one-time rule removed from the schema", sub("docs/spec/schema.sql", "  CHECK (once = 0 OR kind = 'moment'),\n", ""), "the schema accepted a one-time reminder that is not a Moment reminder"),
 ("suggestions table not documented", drop_lines("docs/spec/02-data-model.md", lambda l: l.startswith("| `suggestions` |")), "table suggestions is not documented"),
 ("malformed input cell in a test row", sub(TSV, "ages=-;later=-", "ages=x;later=-"), "tools/adapt_rules.py cannot read the input"),
 ("column that does not exist", sub(C16, "`suggestions.evidence`", "`suggestions.reason`"), "suggestions.reason is not a column in schema.sql"),
 ("milestone scope names a requirement of another milestone", sub("docs/spec/13-milestones.md", "(ADP-010) and the content", "(ADP-011) and the content"), "the M2 section names ADP-011, which is tagged M6"),
 ("a setting with no milestone", sub("docs/spec/02-data-model.md", "| `backup_keep` | `14` | device | M4 |", "| `backup_keep` | `14` | device | - |"), "setting backup_keep has no milestone in its Since column"),
 ("a channel call with no milestone", sub("docs/spec/09-android.md", "`listBondedDevices()` | M4 |", "`listBondedDevices()` | later |"), "the AND-005 group 'Moments' has no milestone in its Since column"),
 ("a native setting that chapter 2 does not list", sub("docs/spec/schema-native.sql", "-- Keys: language, quiet_start", "-- Keys: language, quiet_begin"), "native_meta key quiet_begin is not a setting of chapter 2"),
 ("a table that would block the purge of an item", sub("docs/spec/schema.sql", "-- Ids of native action-inbox rows already applied", "CREATE TABLE extra (id TEXT NOT NULL PRIMARY KEY, item_id TEXT REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED);\nCREATE TRIGGER extra_fill AFTER INSERT ON item_events BEGIN INSERT INTO extra VALUES (new.id, new.item_id); END;\n-- Ids of native action-inbox rows already applied"), "smoke test: the purge of an item with all that hangs on it (DAT-005) was rejected"),
 ("a title that an emptied row cannot have", sub("docs/spec/schema.sql", "CHECK (length(trim(title)) BETWEEN 1 AND 500)", "CHECK (length(trim(title)) BETWEEN 2 AND 500)"), "smoke test: the emptied row of an item whose reminder still counts (DAT-005) was rejected"),
 ("a search that still finds the text of an emptied row", sub("docs/spec/schema.sql", "CREATE TRIGGER items_fts_update AFTER UPDATE OF title, body ON items", "CREATE TRIGGER items_fts_update AFTER UPDATE OF pinned ON items"), "after emptying a row, words found"),
 ("a run that can never go live again", sub("docs/spec/schema.sql", "CREATE INDEX reminder_runs_item ", "CREATE TRIGGER once AFTER UPDATE OF outcome ON reminder_runs WHEN old.outcome <> 'live' BEGIN SELECT RAISE(ABORT, 'ended'); END;\nCREATE INDEX reminder_runs_item "), "smoke test: a cancelled run going live again (REM-003) was rejected"),
 ("a Moment row before Moments ship", sub("docs/spec/corpus/quick-add.tsv", "QA20\tM4\t", "QA20\tM3\t"), "(QA20): expects a Moment, which ships in M4, but says M3"),
 ("a recurrence row before recurrence ships", sub("docs/spec/corpus/quick-add.tsv", "\tM2\t", "\tM1\t"), "which ships in M2, but says M1"),
 ("a recurrence row whose rule the spec forbids", sub("docs/spec/corpus/recurrence.tsv", "RR104\tFREQ=YEARLY\t", "RR104\tFREQ=HOURLY\t"), "(RR104): FREQ=HOURLY is not a rule of REC-002"),
 ("a recurrence row with a wrong instant", sub("docs/spec/corpus/recurrence.tsv", "2027-03-28T02:30\t2027-03-28T01:30Z\t[gap] fires", "2027-03-28T02:30\t2027-03-28T00:30Z\t[gap] fires"), "(RR108): the instant of 2027-03-28T02:30 is 2027-03-28T01:30Z (REM-002)"),
 ("a due date that does not exist", sub("docs/spec/corpus/quick-add.tsv", "\t2026-12-11\t", "\t2026-02-31\t"), "(QA04): due_date '2026-02-31' cannot be"),
 ("a repeat rule of another subset", sub("docs/spec/corpus/quick-add.tsv", "\tFREQ=DAILY;INTERVAL=3\t", "\tFREQ=HOURLY;INTERVAL=3\t"), "(QA09): rrule 'FREQ=HOURLY;INTERVAL=3' cannot be"),
 ("a level that does not exist", sub("docs/spec/corpus/quick-add.tsv", "\tnudge\t", "\tnudges\t"), "(QA01): level 'nudges' cannot be"),
 ("a commitment flag that says neither", sub("docs/spec/corpus/commitments.tsv", "\tyes\t", "\tmaybe\t"), "(CM01): flag 'maybe' cannot be"),
 ("a quick-add row deleted", drop_lines("docs/spec/corpus/quick-add.tsv", lambda l: l.startswith("QA05\t")), "quick-add.tsv: has 275 rows, but CORPUS_ROWS says 276"),
 ("a recurrence row deleted", drop_lines("docs/spec/corpus/recurrence.tsv", lambda l: l.startswith("RR105\t")), "recurrence.tsv: has 141 rows, but CORPUS_ROWS says 142"),
 ("a quick-add row added and not counted", sub("docs/spec/corpus/quick-add.tsv", "QA05\t", "QA005\tM1\ten\tmilk\tmilk\ttask\t-\t-\t-\t-\t-\t-\t4\tnudge\t-\t-\t-\t-\nQA05\t"), "quick-add.tsv: has 277 rows, but CORPUS_ROWS says 276"),
 ("a recurrence row used twice", sub("docs/spec/corpus/recurrence.tsv", "RR105\t", "RR104\t"), "recurrence.tsv: duplicate row id"),
 ("a requirement leans on a later milestone without saying so", sub("docs/spec/08-screens.md", "at most one adaptive card (ADP-007, from M6);", "at most one adaptive card (ADP-031);"), "UIX-003 (M1) relies on ADP-031 of the later milestone M6 without naming it"),
]
failed = 0
def run(root):
    r = subprocess.run([sys.executable, str(root / "tools" / "check-spec.py")], capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr
def listing_errors(root):
    """`--list` must print exactly the requirements the checker counts, one line each, for every milestone."""
    counted = dict(re.findall(r"\b([PM]\d)=(\d+)", run(root)[1]))
    errors = [] if counted else ["no per-milestone counts printed"]
    for milestone, count in counted.items():
        out = subprocess.run([sys.executable, str(root / "tools" / "check-spec.py"), "--list", milestone], capture_output=True, text=True).stdout
        if len(out.splitlines()) != int(count):
            errors.append("--list %s prints %d lines, the checker counts %s" % (milestone, len(out.splitlines()), count))
    return errors
with tempfile.TemporaryDirectory() as tmp:
    base = pathlib.Path(tmp) / "base"
    shutil.copytree(REPO / "docs", base / "docs"); shutil.copytree(REPO / "tools", base / "tools", ignore=shutil.ignore_patterns("__pycache__"))
    code, out = run(base)
    print("%-52s %s" % ("control: untouched copy", "PASS as expected" if code == 0 else "UNEXPECTED FAIL\n" + out)); failed += code != 0
    errors = listing_errors(base)
    print("%-52s %s" % ("control: --list matches the counts", "PASS as expected" if not errors else "FAIL " + "; ".join(errors))); failed_controls = bool(errors)
    for number, (name, mutate, expect) in enumerate(CASES, 1):
        root = pathlib.Path(tmp) / ("case%d" % number); shutil.copytree(base, root)
        mutate(root)
        code, out = run(root)
        ok = code == 1 and expect in out
        failed += not ok
        print("%2d %-49s %s" % (number, name, "caught" if ok else "NOT CAUGHT (exit %d)\n%s" % (code, out[-600:])))
print("sabotage result: %d of %d caught" % (len(CASES) - failed, len(CASES)))
sys.exit(1 if failed or failed_controls else 0)
