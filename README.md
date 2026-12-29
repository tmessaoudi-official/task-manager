# Nagdone

A local-first task and note app for the phone that nags you until it's done. Phase 1 is an Android app that works fully offline: reminders that insist until you decide, an honest record of kept and broken promises, reminders tied to real-world moments, notes that turn into tasks, and rules that adapt to how you actually work. No AI service is involved and none is planned. iPhone, sync and a desktop app follow in Phase 2.

**Status: specification written (2026-11-29) and reviewed (2026-12-21). The Android app saves and rings since 2026-12-27: version 0.3.0 has tasks, projects, tags, notes, history and Trash. It has no backup yet, which comes next. What else is missing is in [`handoff.md`](docs/resume/handoff.md) and the plan it names.**

## Documents

| Document | What it is |
|---|---|
| [`docs/spec/`](docs/spec/README.md) | The implementation spec: Phase 0 and Phase 1 in full, later phases at interface level. Checked by `python3 tools/check-spec.py`. Where it and the research report disagree, the spec wins. |
| [`docs/spikes/`](docs/spikes) | Results of the Phase 0 experiments, and the guide for the tests on a phone. The prototypes are in [`spikes/`](spikes). |
| [`app/`](app), [`packages/nagdone_native/`](packages/nagdone_native) | The app and its Kotlin plugin. `python3 tools/check-code.py` checks the rules the Dart analyser cannot see. |
| [`docs/research/exploration.md`](docs/research/exploration.md) | Full exploration report (vision, competitors, feasibility, framework decision, architecture, stack, effort, roadmap, risks, costs, open decisions, 352 sources). Every load-bearing claim carries an evidence grade. |
| [`docs/research/exploration.html`](docs/research/exploration.html) | The same report as a designed page. |
| [`docs/research/raw/`](docs/research/raw/) | The six research dives and their adversarial verification reports. |
| [`docs/research/naming.md`](docs/research/naming.md) | Name availability research: why **Nagdone** (decision D10). The report itself still uses the earlier working name "Holdfast". |
| [`docs/plans/task-manager-exploration.plan.md`](docs/plans/task-manager-exploration.plan.md) | Decisions log and plan status of the exploration and the spec. Resuming work? Start with [`handoff.md`](docs/resume/handoff.md). |
| [`docs/resume/`](docs/resume/README.md) | Resume kit (handoff, sabotage script, two models of the reminder rules, review findings), so a session on any machine, a cloud one included, can continue. |

## Stack

Flutter with an in-repository Kotlin plugin for alarms, notifications, the widget and Bluetooth cues. User data is in SQLite, today through `sqlite3` directly (the spec names drift; which of the two stays is open); native code keeps its own small store. Phase 1 requests no network permission. Versions and their sources are in [`docs/spec/15-pins.md`](docs/spec/15-pins.md). Sync (self-hosted), the desktop app and calendar integration are Phase 2 and described in [`docs/spec/14-later-phases.md`](docs/spec/14-later-phases.md).

## Licence

[GNU AGPL-3.0](LICENSE) (decision D11, validated 2026-11-01).
