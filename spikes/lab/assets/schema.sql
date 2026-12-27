-- Nagdone app database (file nagdone.db), schema version 1 (Phase 1).
-- Engine: the SQLite build bundled by the Dart sqlite3 package, through drift.
-- Opened by Dart only; native code never opens this file (DAT-006).
-- Documented in docs/spec/02-data-model.md.
--
-- Sync-readiness rules (DAT-002), enforced by tools/check-spec.py:
--   * every table has a single TEXT primary key named id (a UUIDv7 unless stated otherwise);
--   * every foreign key is declared deferrable and initially deferred;
--   * no composite primary keys; join tables carry their own id.
-- Conventions:
--   * instants are INTEGER milliseconds since the Unix epoch, UTC (columns ending in _at);
--   * calendar dates are TEXT 'YYYY-MM-DD' and wall-clock times TEXT 'HH:MM', both local;
--   * time zones are IANA names; NULL means floating (the wall-clock time wherever the phone is);
--   * rows are soft-deleted through deleted_at so a deletion can be synced later.

PRAGMA foreign_keys = ON;
PRAGMA user_version = 1;

-- ---------------------------------------------------------------------------
-- Organising
-- ---------------------------------------------------------------------------

CREATE TABLE projects (
  id          TEXT    NOT NULL PRIMARY KEY,
  name        TEXT    NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 80),
  color       TEXT    NOT NULL DEFAULT 'slate'
              CHECK (color IN ('slate','red','orange','amber','green','teal','blue','violet','pink')),
  sort_key    TEXT    NOT NULL,
  archived_at INTEGER,
  created_at  INTEGER NOT NULL,
  updated_at  INTEGER NOT NULL,
  deleted_at  INTEGER
);

CREATE TABLE tags (
  id         TEXT    NOT NULL PRIMARY KEY,
  name       TEXT    NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 40 AND name NOT LIKE '% %'),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER
);
-- lower() folds unaccented letters only; the domain compares names itself (TSK-006), this index is a second net.
CREATE UNIQUE INDEX tags_name_live ON tags (lower(name)) WHERE deleted_at IS NULL;

-- ---------------------------------------------------------------------------
-- Items: one table for tasks and notes, so reminders, Moments, tags and links attach to either
-- ---------------------------------------------------------------------------

CREATE TABLE items (
  id              TEXT    NOT NULL PRIMARY KEY,
  kind            TEXT    NOT NULL CHECK (kind IN ('task','note')),
  project_id      TEXT    REFERENCES projects (id) DEFERRABLE INITIALLY DEFERRED,   -- NULL = Inbox
  parent_id       TEXT    REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,      -- sub-task of a task
  title           TEXT    NOT NULL CHECK (length(trim(title)) BETWEEN 1 AND 500),
  body            TEXT    NOT NULL DEFAULT '' CHECK (length(body) <= 100000),       -- Markdown
  status          TEXT    NOT NULL DEFAULT 'open',
  priority        INTEGER NOT NULL DEFAULT 4 CHECK (priority BETWEEN 1 AND 4),      -- 1 highest, 4 none
  nag_level       TEXT    NOT NULL DEFAULT 'nudge'
                  CHECK (nag_level IN ('whisper','nudge','nag','alarm')),
  sort_key        TEXT    NOT NULL,
  pinned          INTEGER NOT NULL DEFAULT 0 CHECK (pinned IN (0, 1)),              -- notes only
  due_kind        TEXT    NOT NULL DEFAULT 'none' CHECK (due_kind IN ('none','date','datetime')),
  due_date        TEXT    CHECK (due_date IS NULL OR due_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  due_time        TEXT    CHECK (due_time IS NULL OR due_time GLOB '[0-2][0-9]:[0-5][0-9]'),
  due_tz          TEXT,
  est_min         INTEGER CHECK (est_min IS NULL OR est_min BETWEEN 1 AND 1440),
  rrule           TEXT,                                                              -- RFC 5545 RRULE value
  rrule_mode      TEXT    CHECK (rrule_mode IS NULL OR rrule_mode IN ('fixed','after_completion')),
  rrule_anchor    TEXT,                                                              -- first occurrence, 'YYYY-MM-DD' or 'YYYY-MM-DDTHH:MM'
  occurrence_key  TEXT,                                                              -- series occurrence the current due stands for
  future_self_msg TEXT    CHECK (future_self_msg IS NULL OR length(future_self_msg) <= 280),
  first_step_for  TEXT    CHECK (first_step_for IS NULL OR first_step_for GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  source          TEXT    NOT NULL DEFAULT 'app'
                  CHECK (source IN ('app','quick_add','share','widget','tile','shortcut','note_line','restore')),
  completed_at    INTEGER,
  created_at      INTEGER NOT NULL,
  updated_at      INTEGER NOT NULL,
  deleted_at      INTEGER,
  CHECK ((kind = 'task' AND status IN ('open','done','dropped'))
      OR (kind = 'note' AND status IN ('open','archived'))),
  CHECK ((due_kind = 'none'     AND due_date IS NULL     AND due_time IS NULL)
      OR (due_kind = 'date'     AND due_date IS NOT NULL AND due_time IS NULL)
      OR (due_kind = 'datetime' AND due_date IS NOT NULL AND due_time IS NOT NULL)),
  CHECK (kind = 'task'
      OR (due_kind = 'none' AND rrule IS NULL AND parent_id IS NULL AND est_min IS NULL AND first_step_for IS NULL)),
  CHECK ((rrule IS NULL AND rrule_mode IS NULL AND rrule_anchor IS NULL AND occurrence_key IS NULL)
      OR (rrule IS NOT NULL AND rrule_mode IS NOT NULL AND rrule_anchor IS NOT NULL
          AND occurrence_key IS NOT NULL AND due_kind <> 'none')),
  CHECK (kind = 'note' OR pinned = 0),
  CHECK ((status = 'done') = (completed_at IS NOT NULL))
);
CREATE INDEX items_open_due ON items (status, due_date) WHERE deleted_at IS NULL;
CREATE INDEX items_project  ON items (project_id) WHERE deleted_at IS NULL;
CREATE INDEX items_parent   ON items (parent_id) WHERE parent_id IS NOT NULL;
CREATE INDEX items_kind     ON items (kind, status) WHERE deleted_at IS NULL;

CREATE TABLE item_tags (
  id         TEXT    NOT NULL PRIMARY KEY,
  item_id    TEXT    NOT NULL REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  tag_id     TEXT    NOT NULL REFERENCES tags (id) DEFERRABLE INITIALLY DEFERRED,
  created_at INTEGER NOT NULL,
  deleted_at INTEGER
);
CREATE UNIQUE INDEX item_tags_pair ON item_tags (item_id, tag_id) WHERE deleted_at IS NULL;
CREATE INDEX item_tags_tag ON item_tags (tag_id);

CREATE TABLE item_links (
  id           TEXT    NOT NULL PRIMARY KEY,
  from_item_id TEXT    NOT NULL REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  to_item_id   TEXT    NOT NULL REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  kind         TEXT    NOT NULL CHECK (kind IN ('made_from','related','blocks')),  -- blocks: from the blocker to the blocked task
  created_at   INTEGER NOT NULL,
  deleted_at   INTEGER,
  CHECK (from_item_id <> to_item_id)
);
CREATE INDEX item_links_from ON item_links (from_item_id);
CREATE INDEX item_links_to   ON item_links (to_item_id);

CREATE TABLE item_events (
  id         TEXT    NOT NULL PRIMARY KEY,
  item_id    TEXT    NOT NULL REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  at         INTEGER NOT NULL,
  kind       TEXT    NOT NULL
             CHECK (kind IN ('created','completed','reopened','dropped','rescheduled','skipped','snoozed','converted','restored')),
  from_value TEXT,
  to_value   TEXT
);
CREATE INDEX item_events_item ON item_events (item_id, at);
CREATE INDEX item_events_kind ON item_events (kind, at);

CREATE TABLE time_entries (
  id         TEXT    NOT NULL PRIMARY KEY,
  item_id    TEXT    NOT NULL REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  started_at INTEGER NOT NULL,
  ended_at   INTEGER,
  source     TEXT    NOT NULL CHECK (source IN ('timer','manual')),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER,
  CHECK (ended_at IS NULL OR ended_at >= started_at)
);
CREATE INDEX time_entries_item ON time_entries (item_id);
CREATE UNIQUE INDEX time_entries_one_running ON time_entries (source) WHERE ended_at IS NULL AND deleted_at IS NULL AND source = 'timer';

-- ---------------------------------------------------------------------------
-- Moments, reminders and the promise ledger
-- ---------------------------------------------------------------------------

CREATE TABLE moments (
  id             TEXT    NOT NULL PRIMARY KEY,
  label          TEXT    NOT NULL CHECK (length(trim(label)) BETWEEN 1 AND 30 AND label NOT LIKE '% %'),
  kind           TEXT    NOT NULL CHECK (kind IN ('bt_connect','bt_disconnect')),
  device_address TEXT    NOT NULL,
  device_name    TEXT    NOT NULL,
  cooldown_min   INTEGER NOT NULL DEFAULT 10 CHECK (cooldown_min BETWEEN 0 AND 1440),
  enabled        INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
  last_fired_at  INTEGER,
  created_at     INTEGER NOT NULL,
  updated_at     INTEGER NOT NULL,
  deleted_at     INTEGER
);
CREATE UNIQUE INDEX moments_label_live ON moments (lower(label)) WHERE deleted_at IS NULL;
CREATE INDEX moments_device ON moments (device_address, kind);

CREATE TABLE reminders (
  id         TEXT    NOT NULL PRIMARY KEY,
  item_id    TEXT    NOT NULL REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  kind       TEXT    NOT NULL CHECK (kind IN ('absolute','relative','moment')),
  at_date    TEXT    CHECK (at_date IS NULL OR at_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  at_time    TEXT    CHECK (at_time IS NULL OR at_time GLOB '[0-2][0-9]:[0-5][0-9]'),
  at_tz      TEXT,
  offset_min INTEGER CHECK (offset_min IS NULL OR offset_min BETWEEN -40320 AND 0),  -- minutes relative to the due time; 0 = at the due time
  moment_id  TEXT    REFERENCES moments (id) DEFERRABLE INITIALLY DEFERRED,
  nag_level  TEXT    CHECK (nag_level IS NULL OR nag_level IN ('whisper','nudge','nag','alarm')),  -- NULL = the item's level
  enabled    INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
  once       INTEGER NOT NULL DEFAULT 0 CHECK (once IN (0, 1)),  -- 1 = added by the "At a Moment" snooze, removed when the occurrence ends (ADP-012)
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER,
  CHECK (once = 0 OR kind = 'moment'),
  CHECK ((kind = 'absolute' AND at_date IS NOT NULL AND at_time IS NOT NULL AND offset_min IS NULL AND moment_id IS NULL)
      OR (kind = 'relative' AND offset_min IS NOT NULL AND at_date IS NULL AND at_time IS NULL AND at_tz IS NULL AND moment_id IS NULL)
      OR (kind = 'moment'   AND moment_id IS NOT NULL AND at_date IS NULL AND at_time IS NULL AND at_tz IS NULL AND offset_min IS NULL))
);
CREATE INDEX reminders_item   ON reminders (item_id) WHERE deleted_at IS NULL;
CREATE INDEX reminders_moment ON reminders (moment_id) WHERE moment_id IS NOT NULL;

-- One row per reminder per occurrence: the nag chain instance and the promise-ledger entry.
CREATE TABLE reminder_runs (
  id             TEXT    NOT NULL PRIMARY KEY,
  reminder_id    TEXT    NOT NULL REFERENCES reminders (id) DEFERRABLE INITIALLY DEFERRED,
  item_id        TEXT    NOT NULL REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  occurrence_key TEXT    NOT NULL,          -- 'YYYY-MM-DDTHH:MM' local for timed runs, 'm:<epoch ms>' for Moment runs
  scheduled_at   INTEGER NOT NULL,          -- instant of step 0
  chain_start_at INTEGER,                   -- instant the current chain restarted from after a snooze; NULL = scheduled_at
  hour_from_at   INTEGER,                   -- start of the hour for a kept promise after a snooze pressed in the first one (NAG-013); NULL = scheduled_at
  level          TEXT    NOT NULL CHECK (level IN ('whisper','nudge','nag','alarm')),
  outcome        TEXT    NOT NULL DEFAULT 'live'
                 CHECK (outcome IN ('live','kept','late','broken','moved','released','cancelled')),
  in_ledger      INTEGER NOT NULL DEFAULT 1 CHECK (in_ledger IN (0, 1)),
  snooze_count   INTEGER NOT NULL DEFAULT 0 CHECK (snooze_count >= 0),
  slip_reason    TEXT    CHECK (slip_reason IS NULL OR slip_reason IN ('no_time','blocked','dont_want','forgot')),
  decided_at     INTEGER,                   -- when a broken run was dealt with on the Decide card
  ended_at       INTEGER,
  created_at     INTEGER NOT NULL,
  updated_at     INTEGER NOT NULL,
  CHECK ((outcome = 'live') = (ended_at IS NULL))
);
CREATE UNIQUE INDEX reminder_runs_occurrence ON reminder_runs (reminder_id, occurrence_key);
CREATE INDEX reminder_runs_live   ON reminder_runs (scheduled_at) WHERE outcome = 'live';
CREATE INDEX reminder_runs_item   ON reminder_runs (item_id);
CREATE INDEX reminder_runs_ledger ON reminder_runs (ended_at, outcome) WHERE in_ledger = 1;

CREATE TABLE note_suggestions (
  id         TEXT    NOT NULL PRIMARY KEY,
  note_id    TEXT    NOT NULL REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  line_hash  TEXT    NOT NULL,              -- SHA-256 hex of the trimmed, lower-cased line
  state      TEXT    NOT NULL CHECK (state IN ('accepted','dismissed')),
  task_id    TEXT    REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED,
  created_at INTEGER NOT NULL,
  CHECK ((state = 'accepted') = (task_id IS NOT NULL))
);
CREATE UNIQUE INDEX note_suggestions_line ON note_suggestions (note_id, line_hash);

-- Proposals made by the adaptive rules of chapter 16 and what the user did with each (ADP-005).
-- subject_id names the item the proposal is about. It is not a foreign key: some proposals are
-- about no single item (NULL), and the daily purge removes a row together with its item.
CREATE TABLE suggestions (
  id         TEXT    NOT NULL PRIMARY KEY,
  rule       TEXT    NOT NULL
             CHECK (rule IN ('level_raise','level_lower','repeat','inbox_sort','forgotten_list','unblocked','rule_off')),
  subject_id TEXT,
  state      TEXT    NOT NULL DEFAULT 'shown' CHECK (state IN ('shown','accepted','dismissed')),
  proposal   TEXT    NOT NULL,              -- what is proposed: a level, an RRULE value, a rule key, an item id
  evidence   TEXT    NOT NULL,              -- JSON: the numbers the "Why?" sentence shows (ADP-003)
  shown_at   INTEGER NOT NULL,
  decided_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  CHECK ((state = 'shown') = (decided_at IS NULL))
);
CREATE INDEX suggestions_rule ON suggestions (rule, subject_id, shown_at);

CREATE TABLE reviews (
  id                 TEXT    NOT NULL PRIMARY KEY,
  kind               TEXT    NOT NULL CHECK (kind IN ('shutdown')),
  day                TEXT    NOT NULL CHECK (day GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  started_at         INTEGER NOT NULL,
  finished_at        INTEGER,
  done_count         INTEGER NOT NULL DEFAULT 0,
  carried_count      INTEGER NOT NULL DEFAULT 0,
  dropped_count      INTEGER NOT NULL DEFAULT 0,
  first_step_item_id TEXT    REFERENCES items (id) DEFERRABLE INITIALLY DEFERRED
);
CREATE UNIQUE INDEX reviews_day ON reviews (kind, day);

CREATE TABLE settings (
  id         TEXT    NOT NULL PRIMARY KEY,  -- the setting key, listed in 02-data-model.md
  value      TEXT    NOT NULL,
  scope      TEXT    NOT NULL CHECK (scope IN ('user','device')),
  updated_at INTEGER NOT NULL
);

-- ---------------------------------------------------------------------------
-- Local-only tables: never exported, never synced.
-- Scheduler state, the delivery log and the action inbox are NOT here: they live
-- in the native store (schema-native.sql), a separate file with a separate owner (DAT-006).
-- ---------------------------------------------------------------------------

-- Ids of native action-inbox rows already applied, written in the same transaction
-- as their effect so that a drain is exactly-once (REM-011).
CREATE TABLE applied_actions (
  id         TEXT    NOT NULL PRIMARY KEY,  -- equals the id of the action in the native store
  action     TEXT    NOT NULL,
  applied_at INTEGER NOT NULL
);
CREATE INDEX applied_actions_at ON applied_actions (applied_at);

CREATE TABLE backup_log (
  id        TEXT    NOT NULL PRIMARY KEY,
  at        INTEGER NOT NULL,
  trigger   TEXT    NOT NULL CHECK (trigger IN ('auto','manual')),
  file_name TEXT,
  bytes     INTEGER,
  ok        INTEGER NOT NULL CHECK (ok IN (0, 1)),
  error     TEXT
);
CREATE INDEX backup_log_at ON backup_log (at);

-- ---------------------------------------------------------------------------
-- Full-text search over items (derived, local-only)
-- ---------------------------------------------------------------------------

CREATE VIRTUAL TABLE items_fts USING fts5 (
  title, body,
  content = 'items', content_rowid = 'rowid',
  tokenize = 'unicode61 remove_diacritics 2'
);
CREATE TRIGGER items_fts_insert AFTER INSERT ON items BEGIN
  INSERT INTO items_fts (rowid, title, body) VALUES (new.rowid, new.title, new.body);
END;
CREATE TRIGGER items_fts_delete AFTER DELETE ON items BEGIN
  INSERT INTO items_fts (items_fts, rowid, title, body) VALUES ('delete', old.rowid, old.title, old.body);
END;
CREATE TRIGGER items_fts_update AFTER UPDATE OF title, body ON items BEGIN
  INSERT INTO items_fts (items_fts, rowid, title, body) VALUES ('delete', old.rowid, old.title, old.body);
  INSERT INTO items_fts (rowid, title, body) VALUES (new.rowid, new.title, new.body);
END;
