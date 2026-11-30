# Expertise index — task-manager

> An INDEX of where this project's expertise already lives (docs/SPEC.md 2.20 in ~/.claude). It copies no content: read the
> sources. Regenerate with `/discover-expertise`; a differing HEAD sha below means it is stale.

## Identity

- name: task-manager
- purpose: A local-first task and note app for the phone that nags you until it's done. Phase 1 is an Android app that works fully offline: reminders that insist until you decide, an honest record of kept and br
- stack: generic (Python)

## Sources

- instructions: no CLAUDE.md in this project — run `/bootstrap` to create one; nothing is invented here

## Expertise pack

- (no expertise pack installed — `bash ~/.claude/bin/expertise-install.sh` builds one from a staged set; nothing is invented here)

## Findings (tool-found)

> Deterministic checks. Names and file:line only, no secret value is ever printed. `exact` = a fact about the tree; `pattern` = a regex match a human
> must confirm. Cost: S do it | M do it and tell the user | L large/costly: ASK FIRST, never automatic. Security findings are reported to the user at once.

- [A][L][pattern] tracked-dump-file: 2 database dump/backup file(s) are tracked: docs/spec/schema-native.sql, docs/spec/schema.sql — may hold real data (unknown, contents NOT opened). Better: keep dumps out of git; confirm with the owner whether they hold production data (ask first).
- [A][S][exact] eol-snapshot-old: the EOL snapshot is 57 days old (2026-10-03): run bin/eol-refresh.sh before trusting "not end-of-life".

## Routing

- (the project states no routing section)

## Commands

- (no Makefile target or package/composer script found)

## Overrides

- (no heading says it overrides a global rule)

## Freshness

- built from: 6d4f3f7
generated: 2026-11-29
