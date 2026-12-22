# SPK-006 prototype: sync adoption

Throwaway code. The question, the measurements and the verdict are in [`docs/spikes/SPK-006.md`](../../docs/spikes/SPK-006.md). Every credential here is a local test value, and every port is bound to 127.0.0.1.

| Path | What it is |
|---|---|
| `compose.yaml` | Postgres 18.7 and the open-source PowerSync service 1.31.1, pinned by digest |
| `postgres/init.sql` | Server tables for `items`, `reminders`, `item_tags`, plus an owner column and a list of purged ids |
| `service/` | Service configuration and the three sync streams |
| `client/bin/upload_endpoint.dart` | Minimal upload endpoint, port 18081; the name of the test user selects its variants |
| `client/bin/probe.dart` | Prints what the engine adds to the file and the triggers it generates; needs no server |
| `client/bin/spk006.dart` | The experiment; scenarios `s1` to `s7` |
| `results-2026-12-22.txt` | Output of the last full run |

## Run

From the root of the repository, with the toolchain of `var/toolchain/env.sh` loaded:

```
docker compose -f spikes/sync/compose.yaml up -d
cd spikes/sync/client
dart run bin/upload_endpoint.dart          # leave it running, use a second terminal
dart run bin/spk006.dart ../../../var/spk006/db ../../../docs/spec/schema.sql
docker compose -f ../compose.yaml down -v
```

A full run takes about eleven minutes. Add scenario names to run only some, for example `s1 s2`. `s4c` (two live rows for one item and tag) and `s4d` (the clash resolved in the upload transaction) end with a summary. Restart the upload endpoint whenever the containers are recreated: it keeps one database connection open.
