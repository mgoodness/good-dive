# Prior art

Sources to check before a design decision, a `/triage` recommendation or research. Cite the ones you used, with the date checked, in the issue or ADR.

| Source | Use it for | Notes |
| --- | --- | --- |
| [Submersion](https://github.com/submersion-app/submersion) | Inspiration for Good Dive overall: logbook, trips, import, sync, data-quality checks | Flutter, Drift/SQLite. Trips are an entity with a nullable `tripId` on each dive: name, nullable start/end day (local-midnight epoch), location, resort name, liveaboard name, type (default shore), notes, and an optional parent trip. Operator and dive centre are separate per-dive fields. Its flight time is stored as a wall-clock-as-UTC epoch, the same convention as ADR-0015. Checked 2026-12-27. |
| [Subsurface](https://www.subsurface-divelog.org/) | Trips (auto-group dives ≤2 days apart; merge and split), dive-time semantics ("always local time", issue #4680), dive sites | |
| [UDDF](https://www.streit.cc/resources/UDDF/v3.2.2/en/) | Interchange schema: `divetrip`/`trippart` (operator, accommodation, vessel, geography), `divesite` | The most complete trip schema; check before inventing fields. |
| libdivecomputer | Shearwater protocol and parser behaviour, `dc_datetime`, clock sync | ADR-0001 sets it as reference only. |
| divejson (`divejson-py`) | Local date-times and Shearwater export quirks | Cited by ADR-0015. |
| MacDive | Tags and Smart Dive Logs as the alternative to first-class entities | No trip entity. |
| Diving Log, Divebase, BlueDive, DeepSix | Trip entities, operator fields, auto-grouping rules | Surveyed for #82; see its triage comment. |

## Rules

- Record the decision in an ADR (`docs/adr/`) that names the sources, as ADR-0015 does.
- Read GPL sources (Subsurface, Submersion) for behaviour and ideas; write Good Dive code fresh.
