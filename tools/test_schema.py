#!/usr/bin/env python3
"""Rows that both database files must accept or refuse, and the proof that these rows watch every rule of the schemas.

The lists below were written by hand after reading both files: they show that every rule in the files is watched, not that the
files hold all that chapter 2 asks for. Then each rule of docs/spec/schema.sql and
schema-native.sql is weakened, one at a time: a value left out, a bound moved, a condition dropped. A weaker schema must
accept or refuse at least one row differently. Plain indexes are not watched: they change the speed, not the content.

Usage: python3 tools/test_schema.py [--list]        --list also prints each weakened rule and what noticed it
"""
import pathlib
import re
import sqlite3
import sys

SPEC = pathlib.Path(__file__).resolve().parent.parent / "docs/spec"
DAY, LONG = "2026-12-04", "x" * 500

# One row for each table that it must accept, with the columns that have no default. These rows are there before each case.
APP = {
    "projects": dict(id="p", name="Garden", sort_key="a0", created_at=1, updated_at=1),
    "tags": dict(id="g", name="home", created_at=1, updated_at=1),
    "items": dict(id="t", kind="task", title="Pay the rent", sort_key="a0", created_at=1, updated_at=1),
    "item_tags": dict(id="x", item_id="t", tag_id="g", created_at=1),
    "item_links": dict(id="x", from_item_id="t", to_item_id="n", kind="related", created_at=1),
    "item_events": dict(id="x", item_id="t", at=1, kind="created"),
    "time_entries": dict(id="x", item_id="t", started_at=5, source="timer", created_at=1, updated_at=1),
    "moments": dict(id="m", label="car", kind="bt_connect", device_address="00:11", device_name="Car", created_at=1, updated_at=1),
    "reminders": dict(id="r", item_id="t", kind="relative", offset_min=0, created_at=1, updated_at=1),
    "reminder_runs": dict(id="x", reminder_id="r", item_id="t", occurrence_key="2026-12-04T09:00", scheduled_at=1, level="nudge", created_at=1, updated_at=1),
    "note_suggestions": dict(id="x", note_id="n", line_hash="h", state="dismissed", created_at=1),
    "suggestions": dict(id="x", rule="repeat", proposal="FREQ=DAILY", evidence="{}", shown_at=1, created_at=1, updated_at=1),
    "reviews": dict(id="x", kind="shutdown", day=DAY, started_at=1),
    "settings": dict(id="language", value="fr", scope="user", updated_at=1),
    "applied_actions": dict(id="x", action="done", applied_at=1),
    "backup_log": dict(id="x", at=1, trigger="auto", ok=1),
}
NATIVE = {
    "run_state": dict(id="x", item_id="t", item_kind="task", title="Pay", level="nudge", plan_json="[]", planned_zone="Europe/Paris", updated_at=1),
    "deliveries": dict(id="x", run_id="r", step=0, planned_at=1, fired_at=1, late_by_ms=0, channel="gentle", exact=1),
    "action_inbox": dict(id="x", at=1, source="notification", action="done"),
    "widget_rows": dict(id="x", day=DAY, position=0, title="Pay"),
    "moment_index": dict(id="x", device_address="00:11", kind="bt_connect"),
    "diag_log": dict(id="x", at=1, side="dart", kind="pass"),
    "native_meta": dict(id="language", value="fr"),
}

# The columns that may be empty; every other one must refuse NULL.
EMPTY = {
    "projects": "archived_at deleted_at", "tags": "deleted_at",
    "items": "project_id parent_id due_date due_time due_tz est_min rrule rrule_mode rrule_anchor occurrence_key future_self_msg first_step_for completed_at deleted_at",
    "item_tags": "deleted_at", "item_links": "deleted_at", "item_events": "from_value to_value", "time_entries": "ended_at deleted_at",
    "moments": "last_fired_at deleted_at", "reminders": "at_date at_time at_tz offset_min moment_id nag_level deleted_at",
    "reminder_runs": "chain_start_at hour_from_at slip_reason decided_at ended_at", "note_suggestions": "task_id", "suggestions": "subject_id decided_at",
    "reviews": "finished_at first_step_item_id", "backup_log": "file_name bytes error",
    "run_state": "future_msg next_fire_at snoozed_until safety_fire_at decided", "action_inbox": "run_id item_id payload acked_at",
}
DEFAULTS = {
    "projects": dict(color="slate"),
    "items": dict(body="", status="open", priority=4, nag_level="nudge", pinned=0, due_kind="none", source="app"),
    "moments": dict(cooldown_min=10, enabled=1), "reminders": dict(enabled=1, once=0),
    "reminder_runs": dict(outcome="live", in_ledger=1, snooze_count=0), "suggestions": dict(state="shown"),
    "reviews": dict(done_count=0, carried_count=0, dropped_count=0),
    "run_state": dict(detail="", next_step=0, snooze_count=0, floating=1, armed=0, exact=1), "deliveries": dict(self_test=0, catch_up=0),
    "widget_rows": dict(detail="", priority=4, done=0), "moment_index": dict(enabled=1), "diag_log": dict(detail=""),
}

DONE, NOTE = dict(status="done", completed_at=1), dict(kind="note")
SERIES = dict(due_kind="date", due_date=DAY, rrule="FREQ=DAILY", rrule_mode="fixed", rrule_anchor=DAY, occurrence_key=DAY)
OWN, MOMENT = dict(kind="absolute", offset_min=None, at_date=DAY, at_time="09:00"), dict(kind="moment", offset_min=None, moment_id="m")
ENDED = dict(outcome="kept", ended_at=1)
LEVELS, FLAG = "whisper nudge nag alarm", [0, 1]

# What each column takes: a list of values, or of whole rows when a value needs others beside it. "other" and 2 are always refused.
VALUES = {
    "projects": dict(color="slate red orange amber green teal blue violet pink"),
    "items": dict(
        kind="task note", nag_level=LEVELS, priority=[1, 2, 3, 4], due_kind=["none", dict(due_kind="date", due_date=DAY), dict(due_kind="datetime", due_date=DAY, due_time="09:00")],
        status=["open", DONE, "dropped", dict(NOTE, status="open"), dict(NOTE, status="archived")], pinned=[0, dict(NOTE, pinned=1)],
        rrule_mode=[SERIES, dict(SERIES, rrule_mode="after_completion")], source="app quick_add share widget tile shortcut note_line restore",
    ),
    "item_links": dict(kind="made_from related blocks"),
    "item_events": dict(kind="created completed reopened dropped rescheduled skipped snoozed converted restored"),
    "time_entries": dict(source="timer manual"),
    "moments": dict(kind="bt_connect bt_disconnect", enabled=FLAG),
    "reminders": dict(kind=["relative", OWN, MOMENT], nag_level=LEVELS, enabled=FLAG, once=[0, dict(MOMENT, once=1)]),
    "reminder_runs": dict(level=LEVELS, in_ledger=FLAG, slip_reason="no_time blocked dont_want forgot",
                          outcome=["live", *(dict(ENDED, outcome=o) for o in "kept late broken moved released cancelled".split())]),
    "note_suggestions": dict(state=["dismissed", dict(state="accepted", task_id="t")]),
    "suggestions": dict(rule="level_raise level_lower repeat inbox_sort forgotten_list unblocked rule_off",
                        state=["shown", dict(state="accepted", decided_at=1), dict(state="dismissed", decided_at=1)]),
    "reviews": dict(kind="shutdown"), "settings": dict(scope="user device"), "backup_log": dict(trigger="auto manual", ok=FLAG),
    "run_state": dict(item_kind="task note", level=LEVELS, floating=FLAG, armed=FLAG, exact=FLAG, decided="done"),
    "deliveries": dict(exact=FLAG, self_test=FLAG, catch_up=FLAG),
    "action_inbox": dict(source="notification widget tile moment system", action="done snooze stop_timer moment_fired chain_ended pass_needed"),
    "widget_rows": dict(done=FLAG), "moment_index": dict(kind="bt_connect bt_disconnect", enabled=FLAG), "diag_log": dict(side="dart native"),
}

# (table, rows accepted, rows refused); a row is a change to the first list, and a list of rows is written together.
CASES = [
    ("projects", [dict(name="x"), dict(name="x" * 80), dict(archived_at=1, deleted_at=1)], [dict(name="x" * 81), dict(name="  "), dict(name="")]),
    ("tags", [dict(name="x"), dict(name="x" * 40), [dict(), dict(name="HOMES")], [dict(), dict(name="Home", deleted_at=1)], [dict(deleted_at=1), dict()]],
     [dict(name="x" * 41), dict(name="  "), dict(name=""), dict(name="two words"), [dict(name="new"), dict(name="NEW")]]),
    ("items", [
        dict(title="x"), dict(title=LONG), dict(body="x" * 100000), dict(est_min=1), dict(est_min=1440), dict(future_self_msg="x" * 280),
        dict(project_id="p", parent_id="t"), dict(due_kind="datetime", due_date=DAY, due_time="23:59", due_tz="Europe/Paris"), dict(first_step_for=DAY),
        dict(SERIES, due_kind="datetime", due_time="09:00"), dict(NOTE, project_id="p"), dict(deleted_at=1)],
     [dict(title=LONG + "x"), dict(title="  "), dict(title=""), dict(body="x" * 100001), dict(est_min=0), dict(est_min=1441), dict(future_self_msg="x" * 281),
      dict(priority=0), dict(priority=5), dict(project_id="gone"), dict(parent_id="gone"),
      dict(due_kind="date", due_date="4 December"), dict(due_kind="datetime", due_date=DAY, due_time="9:00"), dict(first_step_for="tomorrow"),
      dict(due_date=DAY), dict(due_time="09:00"), dict(due_kind="date"), dict(due_kind="date", due_date=DAY, due_time="09:00"),
      dict(due_kind="datetime", due_date=DAY), dict(due_kind="datetime", due_time="09:00"),
      dict(status="archived"), dict(NOTE, status="dropped"), dict(NOTE, **DONE), dict(status="done"), dict(completed_at=1), dict(status="dropped", completed_at=1),
      dict(NOTE, due_kind="date", due_date=DAY), dict(NOTE, parent_id="t"), dict(NOTE, est_min=5), dict(NOTE, first_step_for=DAY), dict(NOTE, **SERIES), dict(pinned=1), dict(NOTE, pinned=2), dict(SERIES, rrule_mode="other"),
      *(dict(SERIES, **{column: None}) for column in ("rrule", "rrule_mode", "rrule_anchor", "occurrence_key")),
      *({column: SERIES[column]} for column in ("rrule", "rrule_mode", "rrule_anchor", "occurrence_key")),
      dict(SERIES, due_kind="none", due_date=None)]),
    ("item_tags", [[dict(deleted_at=1), dict()]], [[dict(), dict()], dict(item_id="gone"), dict(tag_id="gone")]),
    ("item_links", [dict(deleted_at=1)], [dict(from_item_id="gone"), dict(to_item_id="gone"), dict(to_item_id="t")]),
    ("item_events", [dict(from_value="a", to_value="b")], [dict(item_id="gone")]),
    ("time_entries", [dict(ended_at=5), dict(ended_at=6), [dict(), dict(ended_at=6)], [dict(), dict(deleted_at=1)], [dict(source="manual"), dict(source="manual")], [dict(source="manual"), dict()]],
     [dict(ended_at=4), dict(item_id="gone"), [dict(), dict()]]),
    ("moments", [dict(label="x"), dict(label="x" * 30), dict(cooldown_min=0), dict(cooldown_min=1440), dict(last_fired_at=1), [dict(), dict(label="CAR", deleted_at=1)], [dict(deleted_at=1), dict()]],
     [dict(label="x" * 31), dict(label="  "), dict(label=""), dict(label="my car"), dict(cooldown_min=-1), dict(cooldown_min=1441), [dict(label="gym"), dict(label="GYM")]]),
    ("reminders", [dict(offset_min=-40320), dict(OWN, at_tz="Europe/Paris"), dict(deleted_at=1)],
     [dict(offset_min=1), dict(offset_min=-40321), dict(item_id="gone"), dict(MOMENT, moment_id="gone"), dict(once=1), dict(OWN, once=1),
      dict(offset_min=None), dict(at_date=DAY), dict(at_time="09:00"), dict(at_tz="UTC"), dict(moment_id="m"),
      dict(OWN, at_date=None), dict(OWN, at_time=None), dict(OWN, offset_min=0), dict(OWN, moment_id="m"), dict(OWN, at_date="tomorrow"), dict(OWN, at_time="9:00"),
      dict(OWN, kind="relative"), dict(OWN, kind="moment"), dict(kind="absolute"), dict(kind="moment"), dict(MOMENT, kind="absolute"), dict(MOMENT, kind="relative"),
      dict(MOMENT, once=2), dict(MOMENT, moment_id=None), dict(MOMENT, at_date=DAY), dict(MOMENT, at_time="09:00"), dict(MOMENT, at_tz="UTC"), dict(MOMENT, offset_min=0)]),
    ("reminder_runs", [dict(snooze_count=3), dict(chain_start_at=1), dict(hour_from_at=1), dict(ENDED, decided_at=1), [dict(), dict(occurrence_key="2026-12-05T09:00")]],
     [dict(snooze_count=-1), dict(ended_at=1), dict(outcome="kept"), dict(ENDED, outcome="other"), dict(reminder_id="gone"), dict(item_id="gone"), [dict(), dict()], [dict(), dict(ENDED)]]),
    ("note_suggestions", [[dict(), dict(line_hash="other")]],
     [dict(state="accepted"), dict(task_id="t"), dict(state="accepted", task_id="gone"), dict(note_id="gone"), [dict(), dict()]]),
    ("suggestions", [dict(subject_id="t")], [dict(decided_at=1), dict(state="accepted"), dict(state="other", decided_at=1)]),
    ("reviews", [dict(finished_at=1, first_step_item_id="t"), [dict(), dict(day="2026-12-05")]], [dict(day="Friday"), dict(first_step_item_id="gone"), [dict(), dict()]]),
    ("backup_log", [dict(file_name="a", bytes=1, error="e")], []),
    ("run_state", [dict(future_msg="m", next_fire_at=1, snoozed_until=1, safety_fire_at=1)], []),
    ("action_inbox", [dict(run_id="r", item_id="t", payload="{}", acked_at=1)], []),
]


def all_cases(base):
    """(name, table, rows, whether they are accepted)"""
    for table, row in base.items():
        yield f"{table}: the plain row", table, [{}], True
        for column in row | DEFAULTS.get(table, {}):
            if column not in EMPTY.get(table, "").split():
                yield f"{table}: no {column}", table, [{column: None}], False
        for column, values in VALUES.get(table, {}).items():
            for value in values.split() if isinstance(values, str) else values:
                yield f"{table}: {column} {value}", table, [value if isinstance(value, dict) else {column: value}], True
            yield f"{table}: another {column}", table, [{column: "other"}], False
            if values == FLAG:
                yield f"{table}: {column} 2", table, [{column: 2}], False
    for table, accepted, refused in CASES:
        for rows, good in [(rows, True) for rows in accepted] + [(rows, False) for rows in refused]:
            if table in base:
                yield f"{table}: {str(rows)[:90]}", table, rows if isinstance(rows, list) else [rows], good


class Store:
    def __init__(self, sql, base):
        self.base = base
        self.db = sqlite3.connect(":memory:", isolation_level=None)
        self.db.executescript(sql)
        if base is APP:
            for table in ("projects", "tags", "items", "moments", "reminders"):
                self.write(table, base[table])
            self.write("items", dict(base["items"], id="n", kind="note"))

    def write(self, table, row):
        self.db.execute(f"INSERT INTO {table} ({', '.join(row)}) VALUES ({', '.join('?' * len(row))})", list(row.values()))

    def accepts(self, table, rows):
        self.db.execute("SAVEPOINT one")
        try:
            if table in ("tags", "moments"):   # their own row is there already, and its name is taken
                self.db.execute(f"DELETE FROM {'reminders' if table == 'moments' else 'item_tags'}")
                self.db.execute(f"DELETE FROM {table}")
            for number, row in enumerate(rows):
                self.write(table, {**self.base[table], "id": f"new{number}", **row})
            return not self.db.execute(f"PRAGMA foreign_key_check({table})").fetchall()   # they are deferred
        except sqlite3.IntegrityError:
            return False
        finally:
            self.db.execute("ROLLBACK TO one")
            self.db.execute("RELEASE one")

    def difference(self):
        """The first thing that is not as the lists say, or None."""
        tables = {name for name, sql in self.db.execute("SELECT name, sql FROM sqlite_master WHERE type = 'table'") if "fts" not in name}
        if tables != set(self.base):
            return f"tables: {sorted(tables ^ set(self.base))}"
        if self.db.execute("PRAGMA user_version").fetchone() != (1,):
            return "the version is not 1"
        if self.base is APP and self.db.execute("PRAGMA foreign_keys").fetchone() != (1,):
            return "foreign keys are off"
        for table, row in self.base.items():
            columns = self.db.execute(f"PRAGMA table_info({table})").fetchall()
            known = set(row) | set(DEFAULTS.get(table, {})) | set(EMPTY.get(table, "").split())
            if {column[1] for column in columns} != known:
                return f"{table}: columns {sorted({column[1] for column in columns} ^ known)}"
            defaults = {column[1]: self.db.execute(f"SELECT {column[4]}").fetchone()[0] for column in columns if column[4] is not None}
            if defaults != DEFAULTS.get(table, {}):
                return f"{table}: defaults {defaults}"
        for name, table, rows, good in all_cases(self.base):
            if self.accepts(table, rows) != good:
                return f"{name}: {'refused' if good else 'accepted'}"
        return self.search() if self.base is APP else None

    def search(self):
        def found(word):
            return self.db.execute("SELECT count(*) FROM items_fts WHERE items_fts MATCH ?", (word,)).fetchone()[0]
        self.write("items", dict(APP["items"], id="s", title="Réserver", body="une table"))
        seen = [found("reserver"), found("table")]
        self.db.execute("UPDATE items SET title = 'Annuler', body = 'la soirée' WHERE id = 's'")
        seen += [found("reserver"), found("table"), found("annuler"), found("soiree")]
        self.db.execute("DELETE FROM items WHERE id = 's'")
        seen += [found("annuler"), found("soiree")]
        return None if seen == [1, 1, 0, 0, 1, 1, 0, 0] else f"search finds {seen}"


def closing(sql, start):
    """The position after the bracket that closes the one at start."""
    depth = 0
    for at in range(start, len(sql)):
        depth += (sql[at] == "(") - (sql[at] == ")")
        if depth == 0:
            return at + 1


def weaker(sql):
    """(what was weakened, the schema with that one change)"""
    def swap(start, end, new):
        where = re.findall(r"CREATE (?:TABLE|UNIQUE INDEX|TRIGGER|VIRTUAL TABLE) (\w+)", sql[:end])
        return f"{where[-1]}: {' '.join(sql[start:end].split())[:70]} -> {new.strip() or 'nothing'}", sql[:start] + new + sql[end:]
    for match in re.finditer(r"(?<!IS )NOT NULL", sql):
        yield swap(*match.span(), "")
    for match in re.finditer(r"DEFAULT ('[^']*'|\d+)", sql):
        yield swap(*match.span(), "DEFAULT 'changed'")
    for match in re.finditer(r"REFERENCES \w+ \(id\) DEFERRABLE INITIALLY DEFERRED", sql):
        yield swap(*match.span(), "")
    for match in re.finditer(r"CREATE UNIQUE INDEX [^;]*;", sql):
        yield swap(match.start(), match.start() + len("CREATE UNIQUE"), "CREATE")
        if "WHERE" in match[0]:
            start = match.start() + match[0].index("WHERE")
            yield swap(start, match.end() - 1, "")
            for part in re.finditer(r"\w+ IS NULL|\w+ = '\w+'", sql[start:match.end()]):
                yield swap(start + part.start(), start + part.end(), "1")
        for part in re.finditer(r"lower\((\w+)\)", match[0]):
            yield swap(match.start() + part.start(), match.start() + part.end(), part[1])
    for match in re.finditer(r"CREATE TRIGGER.*?END;", sql, re.S):
        yield swap(*match.span(), "")
    for match in re.finditer(r" remove_diacritics 2", sql):
        yield swap(*match.span(), " remove_diacritics 0")
    for match in re.finditer(r"CHECK \(", sql):
        start, end = match.end() - 1, closing(sql, match.end() - 1)
        yield swap(start, end, "(1)")
        text = sql[start:end]
        for part in re.finditer(r"IN \(([^)]*)\)", text):   # each value left out
            values = part[1].split(",")
            for n in range(len(values)):
                kept = values[:n] + values[n + 1:]
                yield swap(start + part.start(), start + part.end(), f"IN ({','.join(kept)})")
        for part in re.finditer(r"(BETWEEN )(-?\d+)( AND )(-?\d+)", text):   # each bound moved by one, both ways
            for low, high in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                yield swap(start + part.start(), start + part.end(), f"BETWEEN {int(part[2]) + low} AND {int(part[4]) + high}")
        for part in re.finditer(r"([<>]=) (\d+)", text):
            for by in (-1, 1):
                yield swap(start + part.start(), start + part.end(), f"{part[1]} {int(part[2]) + by}")
        for part in re.finditer(r"ended_at >= started_at", text):
            yield swap(start + part.start(), start + part.end(), "ended_at > started_at")
        # each single condition taken as met, and taken as not met
        for part in re.finditer(r"\w+ IS (?:NOT )?NULL|\w+ (?:=|<>) (?:'\w+'|\d+)|\w+ (?:NOT LIKE|GLOB) '[^']*'|\w+ IN \([^)]*\)", text):
            for new in ("1", "0"):
                yield swap(start + part.start(), start + part.end(), new)


# Weaker schemas that take exactly the same rows, and why. A name here that some row does notice is an error.
TWICE = "a later CHECK of the table names the same values"
SAME = {
    **{f"{column} IS NULL -> 0": "a CHECK whose result is NULL passes in SQLite" for column in (
        "items: due_date", "items: due_time", "items: est_min", "items: rrule_mode", "items: future_self_msg", "items: first_step_for",
        "time_entries: ended_at", "reminders: at_date", "reminders: at_time", "reminders: offset_min", "reminders: nag_level",
        "reminder_runs: slip_reason", "run_state: decided")},
    **{f"{rule} -> {new}": TWICE for rule, new in (
        ("items: (kind IN ('task','note'))", "(1)"), ("items: kind IN ('task','note')", "1"),
        ("items: (due_kind IN ('none','date','datetime'))", "(1)"), ("items: due_kind IN ('none','date','datetime')", "1"),
        ("reminders: (kind IN ('absolute','relative','moment'))", "(1)"), ("reminders: kind IN ('absolute','relative','moment')", "1"))},
    "items: rrule IS NULL -> 1": "a note has no due, and a series needs one",
}


AT_LEAST = {"schema.sql": 561, "schema-native.sql": 143}   # fewer weakened rules: the search above has stopped seeing some


def main():
    failed, same = False, set(SAME)
    for file, base in (("schema.sql", APP), ("schema-native.sql", NATIVE)):
        sql = re.sub(r"--[^\n]*", "", (SPEC / file).read_text(encoding="utf-8"))
        wrong = Store(sql, base).difference()
        if wrong:
            sys.exit(f"{file}: {wrong}")
        noticed = total = 0
        times = {}
        for name, text in weaker(sql):
            total += 1
            times[name] = times.get(name, 0) + 1
            name += f" (number {times[name]})" if times[name] > 1 else ""
            try:
                sqlite3.connect(":memory:").executescript(text)
            except sqlite3.Error as error:
                sys.exit(f"{file}: this tool wrote a schema that does not run: {name}: {error}")
            try:
                seen = Store(text, base).difference()
            except sqlite3.DatabaseError as error:   # the rows that are always there, or the search index
                seen = str(error)
            if not seen and name in same:
                same.remove(name)
                seen = SAME[name]
            noticed += bool(seen)
            if not seen:
                print(f"{file}: NOT NOTICED: {name}")
            elif "--list" in sys.argv:
                print(f"{file}: {name}: {seen}")
        rows = len(list(all_cases(base)))
        print(f"{file}: {rows} rows as listed, {noticed} of {total} weakened rules noticed or named as the same rule")
        if total < AT_LEAST[file]:
            print(f"{file}: {total} weakened rules, not {AT_LEAST[file]} or more")
        failed |= noticed < total or total < AT_LEAST[file]
    for name in sorted(same):
        print(f"named as the same rule, and it is not: {name}")
        failed = True
    sys.exit(failed)


if __name__ == "__main__":
    main()
