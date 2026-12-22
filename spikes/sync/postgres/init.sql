-- SPK-006 throwaway server schema: the three synced tables plus an owner column.
-- Deliberately has no CHECK or foreign key, and the partial unique index below covers two kinds of test
-- user only: the experiment needs a server that can hold rows the client's constraints refuse, to see
-- what a download does with them.
CREATE DATABASE nagdone_test;
CREATE DATABASE powersync_storage;
\connect nagdone_test

CREATE TABLE items (
  id              TEXT   PRIMARY KEY,
  owner_id        TEXT   NOT NULL,          -- server only; the client table has no such column
  kind            TEXT   NOT NULL,
  project_id      TEXT,
  parent_id       TEXT,
  title           TEXT   NOT NULL,
  body            TEXT   NOT NULL,
  status          TEXT   NOT NULL,
  priority        BIGINT NOT NULL,
  nag_level       TEXT   NOT NULL,
  sort_key        TEXT   NOT NULL,
  pinned          BIGINT NOT NULL,
  due_kind        TEXT   NOT NULL,
  due_date        TEXT,
  due_time        TEXT,
  due_tz          TEXT,
  est_min         BIGINT,
  rrule           TEXT,
  rrule_mode      TEXT,
  rrule_anchor    TEXT,
  occurrence_key  TEXT,
  future_self_msg TEXT,
  first_step_for  TEXT,
  source          TEXT   NOT NULL,
  completed_at    BIGINT,
  created_at      BIGINT NOT NULL,
  updated_at      BIGINT NOT NULL,
  deleted_at      BIGINT
);

CREATE TABLE reminders (
  id         TEXT   PRIMARY KEY,
  owner_id   TEXT   NOT NULL,
  item_id    TEXT   NOT NULL,
  kind       TEXT   NOT NULL,
  at_date    TEXT,
  at_time    TEXT,
  at_tz      TEXT,
  offset_min BIGINT,
  moment_id  TEXT,
  nag_level  TEXT,
  enabled    BIGINT NOT NULL,
  once       BIGINT NOT NULL,
  created_at BIGINT NOT NULL,
  updated_at BIGINT NOT NULL,
  deleted_at BIGINT
);

CREATE TABLE item_tags (
  id         TEXT   PRIMARY KEY,
  owner_id   TEXT   NOT NULL,
  item_id    TEXT   NOT NULL,
  tag_id     TEXT   NOT NULL,
  created_at BIGINT NOT NULL,
  deleted_at BIGINT
);

-- Scenario s4d: for these users the server refuses a second live row for one item and tag, so no committed
-- state, and therefore nothing that is published to a device, can hold a duplicate.
CREATE UNIQUE INDEX item_tags_pair ON item_tags (owner_id, item_id, tag_id)
  WHERE deleted_at IS NULL AND (owner_id LIKE 'spk-resolve-%' OR owner_id LIKE 'spk-refuse-%');

-- Scenario s7: the ids of rows that were deleted for good. Not published to the devices.
CREATE TABLE purged_rows (
  owner_id   TEXT NOT NULL,
  table_name TEXT NOT NULL,
  id         TEXT NOT NULL,
  PRIMARY KEY (owner_id, table_name, id)
);

CREATE PUBLICATION powersync FOR TABLE items, reminders, item_tags;
