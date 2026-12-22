-- Nagdone native store (file native.db), schema version 1 (Phase 1).
-- Engine: the platform's own SQLite (android.database.sqlite on Android).
-- Opened by native code only; Dart never opens this file and reaches it only
-- through the generated channel API (AND-005). Nothing here is exported or synced:
-- every row is either derived from the app database or waiting to be applied to it.
-- Documented in docs/spec/02-data-model.md, section 2.4.
--
-- Conventions as in schema.sql: TEXT id primary keys, instants in epoch milliseconds UTC.
-- No foreign keys and no full-text index: the store stands alone.

PRAGMA user_version = 1;

-- One row per live run: everything native code needs to post, re-plan and re-arm
-- that run with no Dart running. Rows are replaced by Dart through syncRuns().
CREATE TABLE run_state (
  id             TEXT    NOT NULL PRIMARY KEY,  -- the run id in the app database
  item_id        TEXT    NOT NULL,
  item_kind      TEXT    NOT NULL CHECK (item_kind IN ('task','note')),
  title          TEXT    NOT NULL,              -- notification title
  detail         TEXT    NOT NULL DEFAULT '',   -- notification text: due time and project, already localised
  future_msg     TEXT,                          -- shown from step 2 onward (NAG-011)
  level          TEXT    NOT NULL CHECK (level IN ('whisper','nudge','nag','alarm')),
  plan_json      TEXT    NOT NULL,              -- [{"step":0,"fire_at":<ms>,"channel":"gentle"}, ...]
  next_step      INTEGER NOT NULL DEFAULT 0,
  next_fire_at   INTEGER,                       -- NULL once the chain has no fire left
  snooze_count   INTEGER NOT NULL DEFAULT 0,
  snoozed_until  INTEGER,
  safety_fire_at INTEGER,                       -- step 0 of the next occurrence, for recurring tasks (REM-012)
  floating       INTEGER NOT NULL DEFAULT 1 CHECK (floating IN (0, 1)),
  planned_zone   TEXT    NOT NULL,              -- IANA zone the plan instants were computed in
  decided        TEXT    CHECK (decided IS NULL OR decided = 'done'),  -- set natively by Done; such a row is armed only for its safety fire (REM-010, REM-012)
  armed          INTEGER NOT NULL DEFAULT 0 CHECK (armed IN (0, 1)),
  exact          INTEGER NOT NULL DEFAULT 1 CHECK (exact IN (0, 1)),
  updated_at     INTEGER NOT NULL
);
CREATE INDEX run_state_next ON run_state (next_fire_at);

-- One row per notification actually posted; a catch-up row stands for every step it covers (REM-018).
CREATE TABLE deliveries (
  id         TEXT    NOT NULL PRIMARY KEY,
  run_id     TEXT    NOT NULL,
  step       INTEGER NOT NULL,
  planned_at INTEGER NOT NULL,
  fired_at   INTEGER NOT NULL,
  late_by_ms INTEGER NOT NULL,
  channel    TEXT    NOT NULL,
  exact      INTEGER NOT NULL CHECK (exact IN (0, 1)),
  self_test  INTEGER NOT NULL DEFAULT 0 CHECK (self_test IN (0, 1)),
  catch_up   INTEGER NOT NULL DEFAULT 0 CHECK (catch_up IN (0, 1))
);
CREATE INDEX deliveries_run   ON deliveries (run_id);
CREATE INDEX deliveries_fired ON deliveries (fired_at);

-- Things that happened outside the Flutter engine, waiting for Dart to apply them.
CREATE TABLE action_inbox (
  id       TEXT    NOT NULL PRIMARY KEY,
  at       INTEGER NOT NULL,
  source   TEXT    NOT NULL CHECK (source IN ('notification','widget','tile','moment','system')),
  action   TEXT    NOT NULL
           CHECK (action IN ('done','snooze','stop_timer','moment_fired','chain_ended','pass_needed')),
  run_id   TEXT,
  item_id  TEXT,
  payload  TEXT,                                -- JSON, action-specific (REM-011)
  acked_at INTEGER                              -- set when Dart confirms it has applied the row
);
CREATE INDEX action_inbox_pending ON action_inbox (at) WHERE acked_at IS NULL;

-- Snapshot of what the home-screen widget shows, replaced by Dart through setWidgetRows().
CREATE TABLE widget_rows (
  id       TEXT    NOT NULL PRIMARY KEY,        -- the item id
  day      TEXT    NOT NULL,                    -- logical day the row belongs to, 'YYYY-MM-DD'
  position INTEGER NOT NULL,
  title    TEXT    NOT NULL,
  detail   TEXT    NOT NULL DEFAULT '',
  priority INTEGER NOT NULL DEFAULT 4,
  done     INTEGER NOT NULL DEFAULT 0 CHECK (done IN (0, 1))
);
CREATE INDEX widget_rows_day ON widget_rows (day, position);

-- Which Bluetooth device and event stands for which Moment, replaced by Dart through setMomentIndex().
CREATE TABLE moment_index (
  id             TEXT    NOT NULL PRIMARY KEY,  -- the Moment id
  device_address TEXT    NOT NULL,
  kind           TEXT    NOT NULL CHECK (kind IN ('bt_connect','bt_disconnect')),
  enabled        INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1))
);
CREATE INDEX moment_index_device ON moment_index (device_address, kind);

-- The diagnostic log of both sides, newest 2,000 rows. Ids, counts and error types only, never a title or a body.
CREATE TABLE diag_log (
  id     TEXT    NOT NULL PRIMARY KEY,
  at     INTEGER NOT NULL,
  side   TEXT    NOT NULL CHECK (side IN ('dart','native')),
  kind   TEXT    NOT NULL,                      -- pass, drain, rearm, permission, error
  detail TEXT    NOT NULL DEFAULT ''
);
CREATE INDEX diag_log_at ON diag_log (at);

-- Settings native code needs with no Dart running, replaced by Dart through setNativeMeta().
-- Keys: language, quiet_start, quiet_end, day_start, fullscreen_alarm, hide_titles.
CREATE TABLE native_meta (
  id    TEXT NOT NULL PRIMARY KEY,
  value TEXT NOT NULL
);
