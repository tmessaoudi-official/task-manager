#!/usr/bin/env python3
"""Nagdone spec checker. Exit status 0 means the spec under docs/spec/ is internally consistent.

It proves form, not product quality:
  1. every chapter listed in REQUIRED exists;
  2. every requirement has a unique ID, a known milestone, a platform tag and an `- Accept:` line,
     plus an `- iPhone:` line when the platform tag is `differs` or `android`;
  3. every requirement ID mentioned anywhere is defined somewhere, and one named in the scope line of
     a milestone section of chapter 13 is tagged with that milestone; a sentence that cites a
     requirement of a later milestone says from which milestone it applies;
  4. no placeholder wording is left;
  5. relative Markdown links resolve;
  6. docs/spec/schema.sql executes in SQLite, follows the sync-readiness rules, and passes a smoke test;
  7. every `table.column` named in a chapter exists in the schema, and every table is documented;
  8. the corpus files are well formed, the nag-plan vectors match tools/nag_plan.py, the outcome rows match
     tools/promises.py, and the
     adaptive-rule vectors match tools/adapt_rules.py, with every rule named in chapter 16;
     the recurrence rows use rules of REC-002 and carry the instants of REM-002;
  9. no chapter plans a paid or hosted AI service (ruling R8);
 10. every setting of chapter 2 and every group of channel calls of AND-005 names the milestone it
     starts in, and the native store's copy of the settings only uses keys that chapter 2 lists.

Usage: python3 tools/check-spec.py
"""
import csv
import importlib.util
import pathlib
import re
import sqlite3
import sys
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

ROOT = pathlib.Path(__file__).resolve().parent.parent
SPEC = ROOT / "docs" / "spec"

REQUIRED = [
    "README.md", "01-product.md", "02-data-model.md", "03-reminders-nag.md", "04-capture.md",
    "05-tasks-notes.md", "06-moments.md", "07-insight.md", "08-screens.md", "09-android.md",
    "10-iphone.md", "11-data-safety.md", "12-quality.md", "13-milestones.md", "14-later-phases.md",
    "15-pins.md", "16-adaptive.md", "schema.sql", "schema-native.sql",
    "corpus/quick-add.tsv", "corpus/commitments.tsv", "corpus/nag-plan.tsv", "corpus/adaptive.tsv", "corpus/outcomes.tsv",
    "corpus/recurrence.tsv",
]
PREFIXES = "PRD DAT REM NAG CAP TSK NTE REC MOM INS UIX AND IOS SAF QLT SPK LTR ADP".split()
MILESTONES = "P0 M1 M2 M3 M4 M5 M6 P2 P3 P4".split()
BUILD_MILESTONES = "P0 M1 M2 M3 M4 M5 M6".split()
PLATFORMS = ("both", "differs", "android")

ID = r"(?:%s)-\d{3}" % "|".join(PREFIXES)
DEFINITION = re.compile(r"^\*\*(%s)\*\* · (\S+) · (\S+) — (.+)$" % ID)
LOOKS_LIKE_DEFINITION = re.compile(r"^\*\*(%s)\*\*" % ID)
REFERENCE = re.compile(r"\b(%s)\b" % ID)
LINK = re.compile(r"\[[^\]]*\]\(([^)\s]+)\)")
COLUMN_REF = re.compile(r"`([a-z_]+)\.([a-z_]+)`")
BANNED = [
    (re.compile(r"\bTBD\b"), "TBD"),
    (re.compile(r"\bTODO\b"), "TODO"),
    (re.compile(r"\bFIXME\b"), "FIXME"),
    (re.compile(r"\?\?\?"), "???"),
    (re.compile(r"holdfast", re.I), "old working name"),
    (re.compile(r"\be\.g\."), "e.g."),
    (re.compile(r"\betc\b"), "etc"),
    (re.compile(r"\band so on\b", re.I), "and so on"),
    (re.compile(r"\bto be (defined|decided|determined)\b", re.I), "to be defined"),
]
# Ruling R8 (2026-11-29): no paid or hosted AI service in any phase. The word "AI" itself is allowed
# ("no AI model", the optional on-phone model of LTR-011); what is banned is planning a paid one.
PAID_AI = [
    (re.compile(r"\bhosted (AI )?model\b", re.I), "hosted model"),
    (re.compile(r"\bown (API )?key\b", re.I), "the user's own key"),
    (re.compile(r"\bBYOK\b"), "BYOK"),
    (re.compile(r"\b(Anthropic|OpenAI|ChatGPT|Claude|Haiku)\b"), "AI vendor or model name"),
    (re.compile(r"paid option for [^.]*\bAI\b"), "AI in a paid option"),
]
OUTCOMES_HEADER = "id since repeat due reminders level start actions until alerts runs card note".split()
ADAPTIVE_HEADER = ["id", "rule", "since", "input", "expected", "note"]
# One owner per database file (DAT-006): the app database is opened by Dart only, the native store by native code only.
APP_REQUIRED_TABLES = {"backup_log", "applied_actions"}
NATIVE_REQUIRED_TABLES = {"run_state", "deliveries", "action_inbox", "widget_rows", "moment_index", "native_meta"}

findings = []


def fail(where, message):
    findings.append("%s: %s" % (where, message))


def rel(path):
    return str(path.relative_to(ROOT))


def check_files():
    missing = [name for name in REQUIRED if not (SPEC / name).is_file()]
    for name in missing:
        fail("docs/spec/" + name, "required file is missing")
    return not missing


def check_requirements(chapters):
    defined = {}
    tagged = {}
    bodies = []
    per_milestone = {m: 0 for m in MILESTONES}
    for path in chapters:
        lines = path.read_text(encoding="utf-8").split("\n")
        in_fence = False
        for number, line in enumerate(lines, 1):
            where = "%s:%d" % (rel(path), number)
            if line.startswith("```"):
                in_fence = not in_fence
            if in_fence or not LOOKS_LIKE_DEFINITION.match(line):
                continue
            match = DEFINITION.match(line)
            if not match:
                fail(where, "requirement line is not in the form '**ID** · milestone · platform — statement'")
                continue
            req_id, milestone, platform, _ = match.groups()
            if req_id in defined:
                fail(where, "%s is already defined at %s" % (req_id, defined[req_id]))
            defined[req_id] = where
            tagged[req_id] = milestone
            if milestone not in MILESTONES:
                fail(where, "%s has unknown milestone '%s'" % (req_id, milestone))
            else:
                per_milestone[milestone] += 1
            if platform not in PLATFORMS:
                fail(where, "%s has unknown platform tag '%s'" % (req_id, platform))
            block = []
            for follower in lines[number:]:
                if follower.startswith("#") or LOOKS_LIKE_DEFINITION.match(follower):
                    break
                block.append(follower.strip())
            bodies.append((path, number, req_id, [line] + block))
            if not any(b.startswith("- Accept:") and len(b) > 20 for b in block):
                fail(where, "%s has no '- Accept:' line" % req_id)
            if platform in ("differs", "android") and not any(b.startswith("- iPhone:") and len(b) > 20 for b in block):
                fail(where, "%s is tagged '%s' but has no '- iPhone:' line" % (req_id, platform))
    for path in chapters:
        for number, line in enumerate(path.read_text(encoding="utf-8").split("\n"), 1):
            for req_id in REFERENCE.findall(line):
                if req_id not in defined:
                    fail("%s:%d" % (rel(path), number), "reference to undefined requirement %s" % req_id)
    milestones_text = (SPEC / "13-milestones.md").read_text(encoding="utf-8")
    for milestone in BUILD_MILESTONES:
        if not re.search(r"^#{2,3} %s\b" % milestone, milestones_text, re.M):
            fail("docs/spec/13-milestones.md", "no heading for milestone %s" % milestone)
        if per_milestone[milestone] == 0:
            fail("docs/spec", "milestone %s has no requirement" % milestone)
    check_milestone_scopes(milestones_text, tagged)
    check_forward_references(bodies, tagged)
    return defined, per_milestone


def check_milestone_scopes(milestones_text, tagged):
    """A requirement named in the scope line of a milestone section must carry that milestone's tag.

    SPK ids are exempt: they name the Phase 0 experiment a milestone depends on, not work inside it."""
    section = None
    for number, line in enumerate(milestones_text.split("\n"), 1):
        heading = re.match(r"^#{2,3} (\S+)", line)
        if heading:
            section = heading.group(1) if heading.group(1) in BUILD_MILESTONES else None
        elif section and line.startswith("Scope"):
            for req_id in REFERENCE.findall(line):
                if not req_id.startswith("SPK-") and tagged.get(req_id, section) != section:
                    fail("docs/spec/13-milestones.md:%d" % number, "the %s section names %s, which is tagged %s" % (section, req_id, tagged[req_id]))


def check_forward_references(bodies, tagged):
    """A sentence that cites a requirement of a later build milestone must name a later milestone ("from M3").

    Otherwise the reader cannot tell what to build now from what comes later. Exempt: Phase 0 experiments
    (they test ahead by design), iPhone lines, and SPK, LTR and IOS ids (experiments and later phases).
    """
    order = {milestone: rank for rank, milestone in enumerate(BUILD_MILESTONES)}
    for path, number, req_id, block in bodies:
        own = tagged[req_id]
        if own not in order or own == "P0":
            continue
        for offset, line in enumerate(block):
            if line.startswith("- iPhone:"):
                continue
            for sentence in re.split(r"(?<=[.;])\s+", line):
                for cited in REFERENCE.findall(sentence):
                    later = tagged.get(cited)
                    if later in order and order[later] > order[own] and not cited.startswith(("SPK-", "LTR-", "IOS-")):
                        if not any(order[named] > order[own] for named in re.findall(r"\bM[1-6]\b", sentence)):
                            fail("%s:%d" % (rel(path), number + offset), "%s (%s) relies on %s of the later milestone %s without naming it" % (req_id, own, cited, later))


def check_wording_and_links(chapters):
    for path in chapters:
        in_fence = False
        for number, line in enumerate(path.read_text(encoding="utf-8").split("\n"), 1):
            where = "%s:%d" % (rel(path), number)
            if line.startswith("```"):
                in_fence = not in_fence
            for pattern, label in BANNED:
                if pattern.search(line):
                    fail(where, "placeholder wording: %s" % label)
            for pattern, label in PAID_AI:
                if pattern.search(line):
                    fail(where, "paid AI wording (ruling R8): %s" % label)
            if in_fence:
                continue
            for target in LINK.findall(line):
                if re.match(r"^[a-z][a-z0-9+.-]*:", target) or target.startswith("#"):
                    continue
                file_part = target.split("#", 1)[0]
                if not (path.parent / file_part).exists():
                    fail(where, "broken link: %s" % target)


def check_schema(chapters):
    sql = (SPEC / "schema.sql").read_text(encoding="utf-8")
    db = sqlite3.connect(":memory:")
    db.execute("PRAGMA foreign_keys = ON")
    try:
        db.executescript(sql)
    except sqlite3.Error as error:
        fail("docs/spec/schema.sql", "does not execute: %s" % error)
        return {}
    tables = {}
    for (name,) in db.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'items_fts%'"):
        info = db.execute("PRAGMA table_info(%s)" % name).fetchall()
        tables[name] = {row[1] for row in info}
        keys = [row for row in info if row[5]]
        if len(keys) != 1 or keys[0][1] != "id" or keys[0][2].upper() != "TEXT":
            fail("docs/spec/schema.sql", "table %s must have a single TEXT primary key named id" % name)
    references = len(re.findall(r"\bREFERENCES\b", sql))
    deferrable = len(re.findall(r"\bDEFERRABLE INITIALLY DEFERRED\b", sql))
    if references != deferrable:
        fail("docs/spec/schema.sql", "%d REFERENCES but %d DEFERRABLE INITIALLY DEFERRED" % (references, deferrable))
    for table in APP_REQUIRED_TABLES:
        if table not in tables:
            fail("docs/spec/schema.sql", "table %s is missing" % table)
    for table in NATIVE_REQUIRED_TABLES:
        if table in tables:
            fail("docs/spec/schema.sql", "table %s belongs to the native store, not to the app database" % table)
    native = check_native_schema()
    for name in set(native) & set(tables):
        fail("docs/spec/schema-native.sql", "table %s is defined in both database files" % name)
    if not db.execute("PRAGMA user_version").fetchone()[0]:
        fail("docs/spec/schema.sql", "PRAGMA user_version is not set")
    smoke(db)
    model = (SPEC / "02-data-model.md").read_text(encoding="utf-8")
    tables = dict(tables, **native)
    for name in tables:
        # the table's own row in section 2.2 or 2.4, not a mention of its name elsewhere in the chapter
        if not re.search(r"^\| `%s` \|" % re.escape(name), model, re.M):
            fail("docs/spec/02-data-model.md", "table %s is not documented" % name)
    for path in chapters:
        for number, line in enumerate(path.read_text(encoding="utf-8").split("\n"), 1):
            for table, column in COLUMN_REF.findall(line):
                if table in tables and column not in tables[table]:
                    fail("%s:%d" % (rel(path), number), "%s.%s is not a column in schema.sql" % (table, column))
    return tables


def check_native_schema():
    where = "docs/spec/schema-native.sql"
    sql = (SPEC / "schema-native.sql").read_text(encoding="utf-8")
    db = sqlite3.connect(":memory:")
    try:
        db.executescript(sql)
    except sqlite3.Error as error:
        fail(where, "does not execute: %s" % error)
        return {}
    tables = {}
    for (name,) in db.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'"):
        info = db.execute("PRAGMA table_info(%s)" % name).fetchall()
        tables[name] = {row[1] for row in info}
        keys = [row for row in info if row[5]]
        if len(keys) != 1 or keys[0][1] != "id" or keys[0][2].upper() != "TEXT":
            fail(where, "table %s must have a single TEXT primary key named id" % name)
    for table in NATIVE_REQUIRED_TABLES:
        if table not in tables:
            fail(where, "table %s is missing" % table)
    if re.search(r"\bfts5\b|\bREFERENCES\b", sql, re.I):
        fail(where, "the native store must not use fts5 or foreign keys (it runs on the system SQLite and stands alone)")
    if not db.execute("PRAGMA user_version").fetchone()[0]:
        fail(where, "PRAGMA user_version is not set")
    return tables


def check_since_columns():
    """A developer of one milestone must be able to tell which settings and channel calls are already due."""
    model = (SPEC / "02-data-model.md").read_text(encoding="utf-8")
    settings = re.findall(r"^\| `([a-z_]+)` \| [^|]+ \| (?:user|device) \| ([^|]*) \|", model, re.M)
    if len(settings) < 20:
        fail("docs/spec/02-data-model.md", "the settings table is missing or has lost its Since column (%d rows read)" % len(settings))
    for key, since in settings:
        if since not in BUILD_MILESTONES:
            fail("docs/spec/02-data-model.md", "setting %s has no milestone in its Since column" % key)
    android = (SPEC / "09-android.md").read_text(encoding="utf-8")
    contract = android.split("**AND-005**", 1)[-1].split("**AND-006**", 1)[0]
    groups = re.findall(r"^\| ([^|`]+) \| (`[^|]+) \| ([^|]*) \|$", contract, re.M)
    if len(groups) < 4:
        fail("docs/spec/09-android.md", "the call table of AND-005 is missing or has lost its Since column (%d rows read)" % len(groups))
    for group, _, since in groups:
        if since not in BUILD_MILESTONES:
            fail("docs/spec/09-android.md", "the AND-005 group '%s' has no milestone in its Since column" % group)
    native = (SPEC / "schema-native.sql").read_text(encoding="utf-8")
    keys = re.search(r"^-- Keys: ([a-z_, ]+)\.$", native, re.M)
    if not keys:
        fail("docs/spec/schema-native.sql", "the '-- Keys:' line of native_meta is missing")
    for key in keys.group(1).split(", ") if keys else []:
        if key not in dict(settings):
            fail("docs/spec/schema-native.sql", "native_meta key %s is not a setting of chapter 2" % key)


def smoke(db):
    """A few inserts that must succeed and a few that the constraints must reject."""
    now = 1796000000000
    good = [
        ("INSERT INTO projects (id, name, sort_key, created_at, updated_at) VALUES ('p1', 'Home', 'a0', ?, ?)", (now, now)),
        ("INSERT INTO items (id, kind, project_id, title, sort_key, due_kind, due_date, due_time, created_at, updated_at)"
         " VALUES ('t1', 'task', 'p1', 'Call the dentist', 'a0', 'datetime', '2026-12-03', '15:00', ?, ?)", (now, now)),
        ("INSERT INTO items (id, kind, title, body, sort_key, created_at, updated_at)"
         " VALUES ('n1', 'note', 'Ideas', 'call Sam friday', 'a1', ?, ?)", (now, now)),
        ("INSERT INTO reminders (id, item_id, kind, offset_min, created_at, updated_at) VALUES ('r1', 't1', 'relative', 0, ?, ?)", (now, now)),
        ("INSERT INTO reminder_runs (id, reminder_id, item_id, occurrence_key, scheduled_at, level, created_at, updated_at)"
         " VALUES ('u1', 'r1', 't1', '2026-12-03T15:00', ?, 'nudge', ?, ?)", (now, now, now)),
        ("INSERT INTO items (id, kind, title, sort_key, created_at, updated_at) VALUES ('t2', 'task', 'Find the insurance number', 'a5', ?, ?)", (now, now)),
        ("INSERT INTO item_links (id, from_item_id, to_item_id, kind, created_at) VALUES ('l1', 't2', 't1', 'blocks', ?)", (now,)),
        ("INSERT INTO suggestions (id, rule, subject_id, proposal, evidence, shown_at, created_at, updated_at)"
         " VALUES ('s1', 'level_raise', 't1', 'nag', '{\"broken\":3,\"of\":5}', ?, ?, ?)", (now, now, now)),
    ]
    bad = [
        ("a note with a due date", "INSERT INTO items (id, kind, title, sort_key, due_kind, due_date, created_at, updated_at)"
         " VALUES ('x1', 'note', 'n', 'a2', 'date', '2026-12-03', 1, 1)"),
        ("a task with status archived", "INSERT INTO items (id, kind, title, sort_key, status, created_at, updated_at)"
         " VALUES ('x2', 'task', 't', 'a3', 'archived', 1, 1)"),
        ("a datetime due without a time", "INSERT INTO items (id, kind, title, sort_key, due_kind, due_date, created_at, updated_at)"
         " VALUES ('x3', 'task', 't', 'a4', 'datetime', '2026-12-03', 1, 1)"),
        ("a relative reminder with an absolute time", "INSERT INTO reminders (id, item_id, kind, offset_min, at_date, at_time, created_at, updated_at)"
         " VALUES ('x4', 't1', 'relative', 0, '2026-12-03', '15:00', 1, 1)"),
        ("a second run for the same occurrence", "INSERT INTO reminder_runs (id, reminder_id, item_id, occurrence_key, scheduled_at, level, created_at, updated_at)"
         " VALUES ('x5', 'r1', 't1', '2026-12-03T15:00', 1, 'nudge', 1, 1)"),
        ("a suggestion with an unknown rule", "INSERT INTO suggestions (id, rule, proposal, evidence, shown_at, created_at, updated_at)"
         " VALUES ('x6', 'guess', 'p', '{}', 1, 1, 1)"),
        ("a one-time reminder that is not a Moment reminder", "INSERT INTO reminders (id, item_id, kind, offset_min, once, created_at, updated_at)"
         " VALUES ('x8', 't1', 'relative', 0, 1, 1, 1)"),
        ("an accepted suggestion with no decision time", "INSERT INTO suggestions (id, rule, state, proposal, evidence, shown_at, created_at, updated_at)"
         " VALUES ('x7', 'repeat', 'accepted', 'FREQ=WEEKLY', '{}', 1, 1, 1)"),
    ]
    try:
        for statement, values in good:
            db.execute(statement, values)
        db.commit()
        hit = db.execute("SELECT count(*) FROM items_fts WHERE items_fts MATCH 'dentist'").fetchone()[0]
        if hit != 1:
            fail("docs/spec/schema.sql", "smoke test: full-text search did not find the inserted task")
    except sqlite3.Error as error:
        fail("docs/spec/schema.sql", "smoke test: a valid insert was rejected: %s" % error)
        return
    for label, statement in bad:
        try:
            db.execute(statement)
            db.commit()
            fail("docs/spec/schema.sql", "smoke test: the schema accepted %s" % label)
        except sqlite3.Error:
            db.rollback()
    # Sequences the chapters rely on: REM-003 (a cancelled run goes live again) and DAT-005 (what a purge empties and removes).
    sequences = [
        ("a cancelled run going live again (REM-003)", [
            "UPDATE reminder_runs SET outcome = 'cancelled', ended_at = 5 WHERE id = 'u1'",
            "UPDATE reminder_runs SET outcome = 'live', ended_at = NULL, chain_start_at = NULL, hour_from_at = NULL, snooze_count = 0 WHERE id = 'u1'"]),
        ("the emptied row of an item whose reminder still counts (DAT-005)", [
            "INSERT INTO items (id, kind, title, body, sort_key, future_self_msg, created_at, updated_at) VALUES ('t4', 'task', 'Clinic', 'private', 'a7', 'm', 1, 1)",
            "INSERT INTO reminders (id, item_id, kind, offset_min, created_at, updated_at) VALUES ('r4', 't4', 'relative', 0, 1, 1), ('r5', 't4', 'relative', -5, 1, 1)",
            "INSERT INTO reminder_runs (id, reminder_id, item_id, occurrence_key, scheduled_at, level, outcome, in_ledger, ended_at, created_at, updated_at)"
            " VALUES ('u4', 'r4', 't4', '2026-12-03T15:00', 1, 'nudge', 'broken', 1, 2, 1, 1), ('u5', 'r5', 't4', '2026-12-03T14:55', 1, 'nudge', 'cancelled', 0, 2, 1, 1)",
            "INSERT INTO item_events (id, item_id, at, kind) VALUES ('e4', 't4', 1, 'created')",
            "DELETE FROM item_events WHERE item_id = 't4'", "DELETE FROM reminder_runs WHERE id = 'u5'", "DELETE FROM reminders WHERE id = 'r5'",
            "UPDATE items SET title = '-', body = '', project_id = NULL, parent_id = NULL, future_self_msg = NULL, first_step_for = NULL,"
            " rrule = NULL, rrule_mode = NULL, rrule_anchor = NULL, occurrence_key = NULL, deleted_at = 0 WHERE id = 't4'"]),
        ("the purge of an item with all that hangs on it (DAT-005)", [
            "INSERT INTO items (id, kind, title, sort_key, parent_id, created_at, updated_at) VALUES ('t3', 'task', 'sub', 'a6', 't1', 1, 1)",
            "INSERT INTO reviews (id, kind, day, started_at, first_step_item_id) VALUES ('w1', 'shutdown', '2026-12-03', 1, 't1')",
            "INSERT INTO item_events (id, item_id, at, kind) VALUES ('e1', 't1', 1, 'created')",
            "INSERT INTO note_suggestions (id, note_id, line_hash, state, task_id, created_at) VALUES ('g1', 'n1', 'h', 'accepted', 't1', 1)",
            "UPDATE items SET parent_id = NULL WHERE parent_id = 't1'",
            "UPDATE reviews SET first_step_item_id = NULL WHERE first_step_item_id = 't1'",
            "DELETE FROM item_tags WHERE item_id = 't1'", "DELETE FROM item_links WHERE 't1' IN (from_item_id, to_item_id)",
            "DELETE FROM item_events WHERE item_id = 't1'", "DELETE FROM time_entries WHERE item_id = 't1'",
            "DELETE FROM reminder_runs WHERE item_id = 't1'", "DELETE FROM reminders WHERE item_id = 't1'",
            "DELETE FROM note_suggestions WHERE 't1' IN (note_id, task_id)", "DELETE FROM suggestions WHERE subject_id = 't1'",
            "DELETE FROM items WHERE id = 't1'"]),
    ]
    for label, statements in sequences:
        try:
            db.execute("BEGIN")
            for statement in statements:
                db.execute(statement)
            db.commit()
        except sqlite3.Error as error:
            db.rollback()
            fail("docs/spec/schema.sql", "smoke test: %s was rejected: %s" % (label, error))
    left = [db.execute(query).fetchone()[0] for query in (
        "SELECT count(*) FROM items_fts WHERE items_fts MATCH 'clinic OR private'",
        "SELECT count(*) FROM reminder_runs WHERE item_id = 't4' AND in_ledger = 1",
        "SELECT count(*) FROM pragma_foreign_key_check")]
    if left != [0, 1, 0]:
        fail("docs/spec/schema.sql", "smoke test: after emptying a row, words found, runs left and broken references are %s, not [0, 1, 0]" % left)


# The number of rows each corpus is known to have. Raise it with every added row, so that a lost one is noticed.
CORPUS_ROWS = {"quick-add.tsv": 276, "commitments.tsv": 36, "nag-plan.tsv": 14, "outcomes.tsv": 54, "adaptive.tsv": 86, "recurrence.tsv": 142}


def is_date(text):
    try:
        return len(text) == 10 and bool(datetime.strptime(text, "%Y-%m-%d"))
    except ValueError:
        return False


def is_one_of(*values):
    return lambda text: text in values


def matches(pattern):
    return lambda text: re.fullmatch(pattern, text) is not None


CLOCK = r"(?:[01]\d|2[0-3]):[0-5]\d"
# What a cell of quick-add.tsv can hold; "-" is allowed besides, except where a value is always there.
QUICK_ADD = {
    "lang": is_one_of("en", "fr"), "kind": is_one_of("task", "note"), "due_date": is_date, "due_time": matches(CLOCK),
    "rrule": lambda text: RULE.fullmatch(text) is not None, "mode": is_one_of("fixed", "after_completion"),
    "priority": is_one_of("1", "2", "3", "4"), "level": is_one_of("whisper", "nudge", "nag", "alarm"),
    "est_min": matches(r"[1-9]\d*"), "reminders": matches(r"(?:0|-[1-9]\d*)(?:,-[1-9]\d*)*"),
    "now": lambda text: is_date(text[:10]) and re.fullmatch("[ T]" + CLOCK, text[10:]) is not None,
}
ALWAYS_THERE = {"lang", "kind"}


def read_tsv(name):
    path = SPEC / "corpus" / name
    with path.open(encoding="utf-8", newline="") as handle:
        rows = [row for row in csv.reader(handle, delimiter="\t", quoting=csv.QUOTE_NONE) if row and not row[0].startswith("#")]
    header, body = rows[0], rows[1:]
    for number, row in enumerate(body, 2):
        if len(row) != len(header):
            fail("docs/spec/corpus/%s row %d" % (name, number), "%d cells, header has %d" % (len(row), len(header)))
        elif any(not cell.strip() for cell in row):
            fail("docs/spec/corpus/%s row %d" % (name, number), "empty cell (write '-' for none)")
    if len(body) != CORPUS_ROWS[name]:   # exactly: a lowest number would fall behind the rows without a word
        fail("docs/spec/corpus/" + name, "has %d rows, but CORPUS_ROWS says %d" % (len(body), CORPUS_ROWS[name]))
    return header, [row for row in body if len(row) == len(header)]


# The subset of REC-002, in the property order of CAP-007.
WEEKDAY, MONTHDAY = r"(?:MO|TU|WE|TH|FR|SA|SU)", r"(?:[1-9]|[12]\d|3[01]|-1)"
RULE = re.compile(
    r"(?:FREQ=WEEKLY(?:;INTERVAL=[1-9]\d{0,2})?(?:;BYDAY=%s(?:,%s)*)?|"
    r"FREQ=MONTHLY(?:;INTERVAL=[1-9]\d{0,2})?(?:;BYDAY=(?:[1-4]|-1)?%s(?:,(?:[1-4]|-1)?%s)*)?(?:;BYMONTHDAY=%s(?:,%s)*)?|"
    r"FREQ=(?:DAILY|YEARLY)(?:;INTERVAL=[1-9]\d{0,2})?(?:;BYDAY=%s(?:,%s)*)?(?:;BYMONTHDAY=%s(?:,%s)*)?)"
    r"(?:;UNTIL=\d{8}|;COUNT=[1-9]\d*)?" % ((WEEKDAY,) * 4 + (MONTHDAY,) * 2 + (WEEKDAY,) * 2 + (MONTHDAY,) * 2))


def check_recurrence():
    """Form of the rows, and the instants. That the dates are right is checked in spikes/recurrence."""
    where = "docs/spec/corpus/recurrence.tsv"
    header, rows = read_tsv("recurrence.tsv")
    if len({row[0] for row in rows}) != len(rows):
        fail(where, "duplicate row id")
    for row in rows:
        cell = dict(zip(header, row))
        here = "%s (%s)" % (where, row[0])
        if not RULE.fullmatch(cell["rule"]):
            fail(here, "%s is not a rule of REC-002" % cell["rule"])
        try:
            anchor = datetime.fromisoformat(cell["anchor"])
            expected = None if cell["expected"] == "none" else datetime.fromisoformat(cell["expected"])
            datetime.fromisoformat(cell["after"].removesuffix("Z"))
            zone = None if cell["zone"] == "-" else ZoneInfo(cell["zone"])
        except (ValueError, KeyError) as error:
            fail(here, "cannot be read: %s" % error)
            continue
        if expected and (expected < anchor or len(cell["expected"]) != len(cell["anchor"])):
            fail(here, "expected must be written like the anchor and not lie before it")
        # Python's fold=0 is the rule of REM-002: forward over a gap, the first of two equal times.
        instant = "-"
        if zone and expected:
            instant = expected.replace(tzinfo=zone).astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%MZ")
        if cell["instant"] != instant:
            fail(here, "the instant of %s is %s (REM-002)" % (cell["expected"], instant))
    return len(rows)


def check_corpus():
    counts = {}
    header, rows = read_tsv("quick-add.tsv")
    counts["quick-add"] = len(rows)
    languages = {row[header.index("lang")] for row in rows} if "lang" in header else set()
    if not {"en", "fr"} <= languages:
        fail("docs/spec/corpus/quick-add.tsv", "needs rows for both en and fr")
    ids = [row[0] for row in rows]
    if len(ids) != len(set(ids)):
        fail("docs/spec/corpus/quick-add.tsv", "duplicate row id")
    # A row cannot expect what a later milestone ships (the token table of CAP-003).
    ships = (("rrule", lambda v: v != "-", "a recurrence", "M2"),
             ("moment", lambda v: v != "-", "a Moment", "M4"))
    for number, row in enumerate(rows, 2):
        cell = dict(zip(header, row))
        where = "docs/spec/corpus/quick-add.tsv row %d (%s)" % (number, row[0])
        if cell.get("since") not in BUILD_MILESTONES:
            fail(where, "unknown milestone '%s'" % cell.get("since"))
            continue
        for column, allowed in QUICK_ADD.items():
            if not allowed(cell[column]) and (cell[column] != "-" or column in ALWAYS_THERE):
                fail(where, "%s '%s' cannot be" % (column, cell[column]))
        for column, expects, what, needs in ships:
            if expects(cell.get(column, "-")) and BUILD_MILESTONES.index(cell["since"]) < BUILD_MILESTONES.index(needs):
                fail(where, "expects %s, which ships in %s, but says %s" % (what, needs, cell["since"]))

    header, rows = read_tsv("commitments.tsv")
    counts["commitments"] = len(rows)
    expected = [row[header.index("flag")] for row in rows] if "flag" in header else []
    for row, flag in zip(rows, expected):
        if flag not in ("yes", "no"):
            fail("docs/spec/corpus/commitments.tsv (%s)" % row[0], "flag '%s' cannot be" % flag)
    if expected.count("no") < 10 or expected.count("yes") < 10:
        fail("docs/spec/corpus/commitments.tsv", "needs at least 10 'yes' rows and 10 'no' rows")

    header, rows = read_tsv("nag-plan.tsv")
    counts["nag-plan"] = len(rows)
    spec = importlib.util.spec_from_file_location("nag_plan", ROOT / "tools" / "nag_plan.py")
    nag_plan = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(nag_plan)
    levels = set()
    for number, row in enumerate(rows, 2):
        row_id, level, t0, quiet_start, quiet_end, expected_plan = row
        levels.add(level)
        actual = nag_plan.render(level, nag_plan.parse_clock(t0), nag_plan.parse_clock(quiet_start), nag_plan.parse_clock(quiet_end))
        if actual != expected_plan:
            fail("docs/spec/corpus/nag-plan.tsv row %d (%s)" % (number, row_id), "expected plan differs from tools/nag_plan.py: %s" % actual)
    if levels != set(nag_plan.OFFSETS):
        fail("docs/spec/corpus/nag-plan.tsv", "must cover every level: %s" % ", ".join(sorted(nag_plan.OFFSETS)))
    counts["outcomes"] = check_outcomes()
    counts["adaptive"] = check_adaptive()
    counts["recurrence"] = check_recurrence()
    return counts


def check_outcomes():
    """Every row of outcomes.tsv must equal the reference, and every outcome must appear with and without a promise."""
    where = "docs/spec/corpus/outcomes.tsv"
    header, rows = read_tsv("outcomes.tsv")
    if header != OUTCOMES_HEADER:
        fail(where, "header must be: %s" % " ".join(OUTCOMES_HEADER))
        return len(rows)
    spec = importlib.util.spec_from_file_location("promises", ROOT / "tools" / "promises.py")
    promises = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(promises)
    if len({row[0] for row in rows}) != len(rows):
        fail(where, "duplicate row id")
    seen = set()
    for number, row in enumerate(rows, 2):
        at = "%s row %d (%s)" % (where, number, row[0])
        if row[1] not in ("M1", "M2"):
            fail(at, "unknown milestone '%s'" % row[1])
        try:
            actual = promises.play(*row[1:9])
        except Exception as error:  # a malformed input cell is a finding, not a crash
            fail(at, "tools/promises.py cannot read the input: %s" % error)
            continue
        for name, expected, found in zip(OUTCOMES_HEADER[9:12], row[9:12], actual):
            if expected != found:
                fail(at, "expected %s differ from tools/promises.py: %s" % (name, found))
        seen.update(re.findall(r"[a-z]+(?:/info)?(?=,|$)", row[10]))
    for outcome in ("kept", "late", "broken", "moved", "released", "cancelled"):
        if outcome not in {result.split("/")[0] for result in seen}:
            fail(where, "no row ends as '%s'" % outcome)
    return len(rows)


def check_adaptive():
    """Every row of adaptive.tsv must equal the reference function, and every rule must be exercised and documented."""
    where = "docs/spec/corpus/adaptive.tsv"
    header, rows = read_tsv("adaptive.tsv")
    if header != ADAPTIVE_HEADER:
        fail(where, "header must be: %s" % " ".join(ADAPTIVE_HEADER))
        return len(rows)
    spec = importlib.util.spec_from_file_location("adapt_rules", ROOT / "tools" / "adapt_rules.py")
    adapt_rules = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(adapt_rules)
    ids = [row[0] for row in rows]
    if len(ids) != len(set(ids)):
        fail(where, "duplicate row id")
    seen = {}
    for number, row in enumerate(rows, 2):
        row_id, rule, since, given, expected, _ = row
        at = "%s row %d (%s)" % (where, number, row_id)
        if rule not in adapt_rules.RULES:
            fail(at, "unknown rule '%s'" % rule)
            continue
        if since not in BUILD_MILESTONES:
            fail(at, "unknown milestone '%s'" % since)
        try:
            actual = adapt_rules.run(rule, given)
        except Exception as error:  # a malformed input cell is a finding, not a crash
            fail(at, "tools/adapt_rules.py cannot read the input: %s" % error)
            continue
        if actual != expected:
            fail(at, "expected result differs from tools/adapt_rules.py: %s" % actual)
        seen.setdefault(rule, []).append(expected)
    chapter = (SPEC / "16-adaptive.md").read_text(encoding="utf-8")
    for rule, (_, silent) in sorted(adapt_rules.RULES.items()):
        results = seen.get(rule, [])
        if len(results) < 4:
            fail(where, "rule %s needs at least 4 rows, has %d" % (rule, len(results)))
        if not any(result.split("|")[0] == silent for result in results):
            fail(where, "rule %s needs at least one row where it stays silent ('%s')" % (rule, silent))
        if not any(result.split("|")[0] != silent for result in results):
            fail(where, "rule %s needs at least one row where it speaks" % rule)
        if "`%s`" % rule not in chapter:
            fail("docs/spec/16-adaptive.md", "rule `%s` of tools/adapt_rules.py is not named in the chapter" % rule)
    return len(rows)


def list_milestone(milestone):
    """Print the requirements tagged with one milestone: the scope list chapter 13 points to."""
    for path in sorted(SPEC.glob("*.md")):
        in_fence = False
        for line in path.read_text(encoding="utf-8").split("\n"):
            if line.startswith("```"):
                in_fence = not in_fence
            match = None if in_fence else DEFINITION.match(line)
            if match and match.group(2) == milestone:
                statement = match.group(4)
                print("%s  %-8s %s" % (match.group(1), match.group(3), statement if len(statement) <= 110 else statement[:107] + "..."))


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--list":
        list_milestone(sys.argv[2])
        return
    if not check_files():
        report({}, {}, {}, {})
        return
    chapters = sorted(SPEC.glob("*.md"))
    defined, per_milestone = check_requirements(chapters)
    check_wording_and_links(chapters)
    tables = check_schema(chapters)
    check_since_columns()
    counts = check_corpus()
    report(defined, per_milestone, tables, counts)


def report(defined, per_milestone, tables, counts):
    for finding in findings:
        print("FAIL  " + finding)
    print("requirements: %d   tables: %d   corpus rows: %s" % (
        len(defined), len(tables), ", ".join("%s=%d" % item for item in sorted(counts.items())) or "-"))
    if per_milestone:
        print("per milestone: " + "  ".join("%s=%d" % (m, per_milestone[m]) for m in MILESTONES))
    print("RESULT: %s (%d finding%s)" % ("FAIL" if findings else "PASS", len(findings), "" if len(findings) == 1 else "s"))
    sys.exit(1 if findings else 0)


if __name__ == "__main__":
    main()
