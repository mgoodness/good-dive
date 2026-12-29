# Good Dive — v1 Specification

Status: implementation-ready draft derived from the wayfinder map **Good Dive v1 specification** (all decision tickets closed). Vocabulary is defined in [`GLOSSARY.md`](GLOSSARY.md); decisions are recorded in [`docs/adr/`](docs/adr/); research artefacts live on throwaway `research/*` branches and prototypes on `prototype/*` branches.

---

## 1. Product overview & scope

**Good Dive** is a personal native app for macOS, iOS and iPadOS (including iPad mini) for GUE-style recreational/Fundamentals diving with the Shearwater Peregrine TX. It imports dives directly over Bluetooth LE, stores a full dive logbook, computes GUE SCR and Minimum Gas, plans gas with per-cylinder-set tables, recommends weighting from logged weight checks, and prints wetnotes cards.

**In scope for v1**

- Direct BLE import from the Shearwater Peregrine TX (pure-Swift protocol + PNF parser).
- Immutable **Source records** of imported dives; derived **Dives** with in-water window rules, manual split/merge/undo, surface intervals.
- Full sample series (depth, temperature, tank pressures, gas mixes, mode/status).
- Dive logbook: dive name, dive number, **Dive site**, **Teammate**, **Label**, notes, conditions, **Entry**, equipment configuration and weight-check links.
- GUE gas planning: SCR, Planning SCR, Minimum Gas (CAT), gas rules, minimum fill, team gas matching, per-cylinder-set planning tables, GUE 2021 standard-gas reference, wetnotes 3×5 notecard printing.
- Equipment configurations and weight checks with empirical-anchor + delta weight recommendations (in-app only, no print). **Post-v1 (UI hidden):** the Equipment & weights section, Weight checks, the Settings body mass field, and Equipment configuration card/link in dive detail and the logbook editor are unreachable in v1 (#67, #69), and one-shot launch purges remove stored Weight checks and Equipment configurations (clearing Dive links); per-dive weight is recorded as Weight carried.
- SwiftData + CloudKit sync with multi-device reconcile; canonical SI fixed-point storage; versioned export/restore archive.
- **Added to v1 after the baseline** — not yet built, and specified in their own issues until they land here: GPS tracking on **Dive site** with surface entry/exit fixes (#26), **Dive site** surface conditions/weather import (#53), multi-edit of dive logs (#60), notable profile points and ranges (#64), and course/certification metadata (#101).

**Out of scope for v1**

- Public App Store release, multi-user accounts, onboarding flows, broad localization; other dive computers; decompression planning, CNS/OTU tracking, stage/decompression gas schedules; dive-site maps, photos, social/sharing, buddy signatures; non-GUE gas rules (Half+200 / Half+15 bar), pre-2017 GUE method, cave gas rules, multi-gas/deco gas-switch planning; Shearwater Cloud `.db` file import (BLE-only); saved gas plans; weight recommendation print output; firmware flashing (tracked post-v1 in issue #22).

---

## 2. Domain model & invariants

Canonical terms and `_Avoid_` synonyms are in `GLOSSARY.md`. Entities and rules:

### 2.1 Dives and records

- **Dive** — a logged dive shown to the user: derived from one **Source record**, merged from several, or manually entered.
- **Source record** — immutable imported computer record: raw PNF samples plus device fields, including **Device duration** (closing record 0 dive-time field). Never mutated or deleted by edits; only Dive deletion removes it, together with its dive (ADR-0017).
- **Identity** — canonical identity of a computer-backed Dive is `(dive computer serial, 4-byte PNF fingerprint)`; fingerprint = opening-record timestamp (`raw[12..15]`, also manifest entry +4). A deterministic UUID is derived from that pair (sync-safe); **manual dives** use a local UUID. No vendor `DiveId`. Absorption/split aliases map source identities to derived dives.
- **In-water window** — samples deeper than **0.75 m**. Derived values computed over it only:
  - `duration` = sum of in-water segments (mid-dive surface gaps excluded)
  - `averageDepth` = trapezoidal mean over those segments
  - temperature min/max/mean, tank start/end pressures, SCR — in-water samples only
  - `deviceDuration` retained and shown as secondary when it differs
  - profile chart presentation — starts at depth 0 at the dive start and closes at depth 0 at surfacing while trimming the remaining surface tail; mid-dive surface intervals stay visible. When the first logged sample is deeper than 0 m, the leading depth-0 anchor sits one sample interval before that sample (so `t = 0` for a stream whose first sample is at the sample interval; no duplicate anchor when the first sample is already at depth 0). The closing depth-0 anchor sits at the first surface sample after the last in-water sample; if the stream ends in-water no surfacing point is fabricated. The profile's horizontal domain, `durationMilliseconds` and pressure-chart domain agree with both anchors, so the profile duration includes the initial descent and final ascent intervals and is distinct from the derived in-water duration; Pressure gaps stay clamped in original sample-index space, reasoned, and never interpolated. The depth profile chart draws labelled time and depth axes and a depth-under-pointer readout in v1: time ticks use elapsed profile time appropriate to dive length, depth ticks start at 0 at the surface line and increase downward in the display unit system (display converts only, ADR-0009), and axis labels are real accessible text. Hovering (macOS, iPad pointer/trackpad) or touch-scrubbing (iPhone/iPad) tracks the pointer's horizontal time position over the depth chart and shows the depth, time, and, outside a Pressure gap, pressure under the pointer; depth resolves by linear interpolation between adjacent plotted samples while pressure is never interpolated across a Pressure gap. The readout is presentation-only and leaves source records, samples, derived values, Overrides and the export archive unchanged. Trimming is a view, not a deletion (ADR-0005).
- **Surface interval** — computed from previous dive's in-water window end to this dive's start; shown on dive detail and log list for same-day preceding dives; not stored.
- **Dive split** — manual, only at detected surface intervals: surface run **≥ 60 s** with **≥ 3 samples each side**; middle surface samples discarded; second half start shifts to its first in-water sample; events assigned by side. First half keeps original canonical identity; second half gets a derived deterministic identity from original identity + split point; both reference the same source record. Metadata inherited; independently editable. No arbitrary timestamp split in v1.
- **Dive merge** — manual merge of 2+ selected dives ordered by start time (no fuzzy automatic merge). Samples concatenated chronologically, later dives re-timed by start-time difference; where seam gap > 60 s and previous sample shallower than 5 m, insert depth-0 samples 20 s inside each edge. **Earliest dive is primary**: its metadata wins; absorbed dives only fill blank fields. Merged dive keeps earliest dive's identity; absorbed dives hidden as tombstones/aliases pointing at merged dive; merged dive references all source records. Merging any 2+ dives is allowed (including manual + computer dives).
- **Undo** — Unmerge and Unsplit exist in v1; available while derived logbook fields are unedited since the operation, otherwise warn that edits will be discarded and require confirmation. Source records stay intact.
- **Provenance** — imported readings and computer-measured fields are immutable; user corrections are **Overrides** carrying source + time; when AI is active, missing AI data is stored as reasoned **Pressure gaps** (never zero-filled or interpolated), while an AI-off dive has no pressure series or Pressure gaps (ADR-0014). Displaying a derived/imported value in an editor does not create an Override: only a user-changed value does, and clearing it reverts to the derived value (ADR-0003). Re-import refreshes only source-derived fields, preserving logbook edits, Overrides and user-managed Gas supplies, and never deletes dives without user action. **Dive deletion** is that user action: a hard delete of the dive, its Source records, sample chunks, Overrides, Gas supplies and derivation records (the whole group for a merged or split dive), after a confirmation, with no undo; a later import recreates the dive if the computer still holds it (ADR-0017).
- **Re-import** — idempotent by canonical identity; an absorbed/split identity resolves to the derived dive(s) instead of recreating originals.

### 2.2 Gas and cylinders

- **Gas supply** — a breathing-gas source on a dive (single cylinder, doubles set, stage) carrying its own **Cylinder set** and, when AI was active, pressure series. **Transmitter** — physical Shearwater Swift sender (6-digit serial, computer tank slot T1–T4) feeding one pressure series to a Gas supply. Manifolded doubles with one transmitter = one supply with one pressure series; sidemount/independent doubles = two supplies, one transmitter each (or manual pressure). Gas supplies are user-managed after initial import: cylinder edits and deletions persist across re-import; deleting a supply removes its pressure gaps, retains its Transmitter row, and promotes the earliest remaining supply to primary when needed (ADR-0013).
- **Cylinder** presets: AL80, AL100, HP100, LP85, LP104, 11 L, 12 L, 15 L (and any custom) — each with canonical water capacity (L), rated pressure (bar), nominal gas volume (gas at rated pressure; imperial tank sizes show nominal gas volume in ft³ while metric tank sizes show water capacity in L, ADR-0009). **Cylinder set** = cylinder × count (single/doubles) plus the **valve/manifold configuration** (e.g. isolation manifold for doubles, DIN/yoke valves) — the unit of gas capacity and the cylinder-assembly contribution to buoyancy/weight.
- **Default cylinder** — user-configurable Cylinder preset + single/doubles count in Settings for new Gas supplies, new Equipment configurations, and the Gas plan picker when that set exists in the pinned unit system's catalog. Until the user explicitly chooses one, new supplies/configurations use 12 L single while the Gas plan keeps its unit-based default (metric D12 (24 L), imperial AL80).
- **Fill pressure is always the cylinder's rated pressure** for all planning; no fill override.
- **GUE tank factor** — GUE's Imperial ft³ per 100 psi factor; stored on presets where GUE publishes a rounded value (AL80 2.5 single / 5 double, HP100 3/6, LP104 4/8); otherwise derived as rated ft³ ÷ rated psi × 100; doubles double it. Imperial GUE calculations use the stored rounded factor; optional exact comparison.
- **Gas mix** — O₂%/He% with presets: **NX32**, **Triox 30/30**, **21/35** (GUE normoxic Triox), 18/45, 15/55, 12/65, air, 50% deco, O₂; arbitrary mixes allowed; EAN36 is not labelled a GUE standard. **Triox** is GUE's term for a helium-based gas with ≥ 21% O₂ and some helium.

### 2.3 Equipment and weighting

> **Post-v1 (UI hidden):** Weight checks, Anchor checks and Weight recommendations have no UI in v1 (#69); their domain, persistence and tests are kept for re-enabling. One-shot launch purges delete stored Weight check records and Equipment configurations (clearing Dive links); archive export writes an empty `weightChecks` table. Per-dive weight is **Weight carried** (§2.4). Archive restore or CloudKit sync from a not-yet-upgraded device can re-introduce stored Weight checks or Equipment configurations after a purge flag is set; they stay hidden and are not re-purged.

- **Equipment configuration** — named reusable set of components: **Cylinder set** (including valves/manifold), **Exposure suit** (wetsuit thickness; or drysuit + undergarment), **Rig** (backplate/BCD/wing/harness), **Accessory** items (optional buoyancy-affecting gear, user-extensible).
- **Water type** — Fresh (1000 kg/m³), EN13319 (1020), Salt (1030), Brackish; lives on the dive/weight check, not the configuration. A dive's Water type is imported from the computer's density setting (1000 / 1020 / 1030 → Fresh / EN13319 / Salt; any other density → none); the diver can Override it, including to Brackish, which the computer cannot report. In the logbook editor it sits with **Conditions & entry**; its picker shows the imported Water type read-only and choosing another value is an Override (SPEC §3 Override rules: re-import never overwrites it) and choosing “Imported” reverts. An Override affects weighting only; imported depths stay as the computer computed them.
- **Weight check** — own record (date/time, optional linked dive max one per dive, notes): Equipment configuration, Water type, total weight, distribution buckets (**ditchable, backplate / P-weight, trim pockets**, summing to total), tank gas state at check (full / reserve / empty or pressure), outcome (neutral at stop depth with reserve gas / overweighted / underweighted + amount). Standalone allowed. **Post-v1 (UI hidden):** stored Weight checks and Equipment configurations are removed by one-shot launch purges.
- **Anchor check** — a neutral Weight check whose configuration + water type feed a recommendation.
- **Weight recommendation** — median of the most recent 3 neutral Anchor checks for the exact configuration + water type; contributing checks shown; disagreement beyond one rounding increment surfaced for choice/Override; pin/exclude/Override supported. Deltas computed only from sourced values: water type (displaced volume × density difference, optional diver body mass + dry gear mass, ~10% lead self-displacement correction); gas state (gas mass = water capacity × pressure × gas density; air 1.225, NX32 1.239, 18/45 0.758 kg/m³ at 15 °C); known component changes from manufacturer buoyancy specs on presets (cylinder, backplate, light). **Unknown component changes** (wetsuit/drysuit/undergarment/camera, unspecced cylinders) withhold a numeric recommendation and prompt for a new check; optional user per-component offset. Never generic charts. Cold start: no numeric before an anchor; nearest-config estimate only when components match within tolerance and clearly labelled low-confidence; state basis (“based on N checks”) and warn when extrapolating water type, gear or gas state. Missing diver body mass for cross-water-type adjustment → withhold numeric and prompt body mass or a target-water check. No print output.

### 2.4 Metadata & logbook

All logbook fields are **Good Dive-owned** (BLE import carries no vendor logbook; no `.db` seeding, no legacy strings, no `DiveId`).

- Editable fields: **Dive name** (optional), **Dive number** (from PNF/computer record, editable), **Dive site** link, **Teammates** (zero or more **Person** roles), one optional leadership relationship (**Dive leader** or **Instructor**, never both, pointing at a **Person**), **Own role** (Dive leader / Instructor / Student, optional; unset is an ordinary recreational diver), one optional **Trip** link, an optional **Operator** override, **Notes** (single free-text), **Conditions** (weather free text, visibility as a distance in the Display unit (stored canonical, ADR-0009), air temperature value+unit), **Entry** (Shore / Boat / Other, optional), **Labels**, Weight check link, **Weight carried**, and a **Water type** Override. **Post-v1 (UI hidden):** the Equipment configuration link is hidden until v1+.
- **Weight carried** — the total weight a diver carried on a Dive (GLOSSARY), recorded without a Weight check: a required total (canonical kg, shown in the Display unit), optional distribution buckets (ditchable, backplate / P-weight, trim pockets) that sum to the total when entered, and an optional free-text note. No outcome, gas state or Equipment configuration. Stored as an additive optional field on the Dive (no schema bump). Edited in the dive-detail logbook editor beside Entry and Conditions (Escape cancels, Return confirms; buckets that do not sum to the total are rejected inline) and shown as a row in the dive-detail logbook group.
- **Dive site** — reusable entity: `name` required, optional `location` text, optional coordinates (manual). A Dive references zero or one; renaming updates all dives. No duplicate-site merge command in v1 (resolve by editing/renaming).
- **Person** — the one reusable people record: `name` required, optional notes. A Dive references a Person as a **Teammate**, **Dive leader** or **Instructor**, and one Person may hold different roles on different Dives (or several on the same Dive). Renaming updates every Dive; deleting unlinks every role and bumps `logbookRevision`. Replaces the pre-#104 **Teammate** entity, whose rows migrate to Person records with their links intact.
- **Teammate** — a **Person** who dived with the diver; zero or more per Dive. A role, not a separate record or roster; Dive leader and Instructor filters stay distinct from it.
- **Dive leader** / **Instructor** — one optional leadership relationship per Dive: one role plus one **Person**, with at most one of the two set. The detail screen shows the resolved role, and the editor chooses the role then the Person. Per-Dive only and never inherited from a Trip; deleting the Person clears the relationship and bumps the revision, while **Own role** stays the diver's own.
- **Own role** — optional closed enum (Dive leader / Instructor / Student); unset means an ordinary recreational diver. Chosen by the diver, never derived from the leadership role or a course entity.
- **Operator** — reusable entity: `name` required, optional **Operator type** (Dive shop / Resort / Liveaboard / Other), optional location text and notes. The type is classification, display and filtering only and never changes inheritance. Deleting an Operator clears every Trip reference and Dive override that pointed at it and bumps only the changed dives' `logbookRevision`.
- **Trip** — reusable flat entity: `name` required, optional start and end **Local date** days (start not after end when both are set), one optional **Operator**, optional location text and notes. A Dive links to at most one Trip; deleting a Trip unlinks its dives and bumps their revision without deleting them. Trip location never constrains or derives its dives' **Dive sites**.
- **Effective Operator** — derived live as the Dive's own override when set, otherwise the linked Trip's Operator; never copied onto Dives when linking, so a Trip Operator change updates every linked Dive without an override immediately, and unlinking drops the inherited value while an explicit override survives. **Operator is the only value a Trip supplies**: no leadership, Own role, location, site or conditions inherit.
- **Label** — flat user-defined (case-insensitive unique, no hierarchy, no presets); zero or more per Dive; rename updates all; delete removes from dives. Log list filters/queries by one or more labels (any-match) combined with site, teammate, Dive leader, Instructor, Trip, effective Operator, computer and inclusive date, and supports selecting several dives and adding them to a Trip. Good Dive-only.
- **Display**: log list display name = Name → Dive site name → “Dive #N” → date, plus date/time, duration, max depth, site if not the display name. Dive detail groups: header, logbook (Teammates, Dive leader or Instructor, Own role, Trip, effective Operator with inherited-versus-override provenance), equipment + weight check, derived values (SCR, surface interval), profile. Everything optional except a site's `name`; an empty dive still displays from imported data.
- **Management**: Person, Operator and Trip have create/edit/delete surfaces pushed from Settings; each is also creatable inline from its picker in the Dive logbook editor. The Operator list shows and filters by **Operator type**.
- Merge/split inherit earliest metadata (including Weight carried, leadership, Own role, Trip and Operator override), with blank fields filled from later dives (§2.1, ADR-0005); unmerge/unsplit restores source records' own fields.

---

## 3. Persistence, sync, units, archive

- **Stack**: **SwiftData + CloudKit** behind a `GoodDiveStore` repository protocol over `Sendable` domain value types (ADR-0008). Requires paid Apple Developer Program; app fully functional offline / signed out of iCloud with a subtle sync-status chip.
- **CloudKit-compatible schema from day one**: every stored property optional/defaulted; every relationship optional with explicit inverse; no unique constraints; enums stored as raw values; no field renames after production (additive only with backfill); sample series stored as **immutable child chunk records** keyed by source-record identity + chunk index (compressed `Data`); merge/split represented as derived Dive rows + alias/tombstone records; deterministic UUIDs everywhere.
- **Conflict/reconcile**: scalar metadata last-writer-wins; collections (labels, teammates, aliases) set/union. App-level reconcile on launch and on remote-change notifications: group by canonical identity, keep deterministic winner (earliest `createdAt`, then lowest UUID), union sets/source references, delete loser; imports idempotent by canonical identity; deterministic resolution, no prompts.
- **Units**: canonical SI fixed-point integers — depth **mm**, pressure **mbar**, temperature **0.01 °C**, volume **mL**, mass **g** — via one tested `UnitConversion` module with exact factors (1 psi = 0.0689475729 bar; 1 ft = 0.3048 m; 1 lb = 0.45359237 kg; °F↔°C linear). Raw imported native values + source-unit flag retained immutable; user-entered values are stored canonical; imported raw values and GUE-pinned plan values keep their unit. Input and display follow the Display unit and convert/round only — preference changes never rewrite values (ADR-0009).
- **Migrations**: CloudKit additive-only from v1 with a schema-version attribute on root records, and one **archive rebaseline** for the Teammate→Person rename: a staged stage cannot open a real pre-change store (its unfrozen hashes match no declared version) and CloudKit cannot run a custom stage, so a store that still holds the retired entity is rebuilt through the versioned archive into a clean store, with the old file kept as a named backup that nothing deletes until a person removes it. A store that cannot be opened reports `GoodDiveStoreSetup.unavailable` and the app shows the unavailable-logbook screen; it is never replaced by an in-memory store. Schema changes stay free until CloudKit is enabled (#91).
- **Export/restore archive** (ADR-0011): zip with `manifest.json` (schema version, export date, app version), JSON entity tables, raw source-record files (PNF). Restore validates schema version, reconciles by canonical identity, never deletes existing data without confirmation. Optional CSV summary = dives-only (including Weight carried total, buckets in kg, and note); no automatic cloud backup. Recommendations/derived values are not exported (recomputed on restore); printed cards are layouts, not data.
- **Android portability**: someday-maybe (path 1) — seam, pure-Swift packages and archive are the portability answer; no cross-platform sync built now.

---

## 4. Import pipeline (BLE-only)

### 4.1 Transport & session

- Bluetooth LE direct from the Peregrine TX; foreground, user-initiated only on macOS, iOS, iPadOS; manifest-driven incremental download of new dives only; no background BLE sync, no state-restoration relaunch, no AccessorySetupKit in v1. Host permissions: iOS/iPadOS `NSBluetoothAlwaysUsageDescription`; macOS usage description + `com.apple.security.device.bluetooth` when sandboxed.
- **GATT** (from research + capture): Shearwater serial service `FE25C237-0ECE-443C-B0AA-E02033E7029D` (advertised in scan response; local name `Peregrine`), characteristic observed as `27B7570B-359E-45A3-91BB-CF7E70049BD2` with **Write, Write Without Response, Notify** + CCCD `2902`; discover by service + properties rather than hard-coding the UUID alone. Generic Access (1800), Generic Attribute (1801) and the Shearwater service are present. Identify the computer via RDBI model identity (`0x8060`) and the PNF final record model byte (13 = Peregrine TX), never by advertised name or hardware IDs.
- **Framing**: SLIP (END `C0`, ESC `DB`, ESC_END `DC`, ESC_ESC `DD`) carrying a V1 packet (outgoing `FF 01 [len+1] 00 <payload>`, incoming `01 FF [len+1] 00 <payload>`), with a **2-byte BLE segmentation prefix `(total frames, index)`** on every GATT write and notification. Writes use 20-byte chunks (2 prefix + 18 SLIP bytes); reads accumulate notifications (up to ATT MTU 517); **multi-frame writes observed** during firmware upload with prefix `(36, index)` across 36 packets. HCI-level fragmentation must be reassembled for capture processing.
- **Commands** (capture-confirmed + research): RDBI read `0x22` (variable-length responses; firmware string e.g. `"V105 Classic"`, serial hex ASCII); WDBI write `0x2E 90 20 00`; upload init `0x35` observed as 9-byte payload `35 <compression: 0x00 raw | 0x10 compressed> 24 <address 4 BE> <size 2 BE>`; block fetch `0x36 <block#>` with response `76 <block#>` + data; exit `0x37` → `77 00`. (libdivecomputer `master` sends `0x34` + 3-byte size — the captured app/firmware variant is ground truth; parser tests cover both.) Manifest is read from `0xE0000000`, size `0x0600` = 48 × 32-byte records (header `0xA5C4`, deleted `0x5A23`, fingerprint BE at +4, address BE at +20; base address `0x80000000` added; remaining bytes opaque). Dive block responses carry up to 144 data bytes (manifest blocks 128; device-reported max response length honoured: `0x82`/`0x92`).
- **Clock sync** (libdivecomputer reference): WDBI `0x2E 90 30` with 4-byte big-endian local wall-clock seconds — the app device's current **Local date-time** at write time, no zone and no UTC conversion (ADR-0015). Peregrine TX (model 13) uses the local variant; the UTC `0x9031` + offset `0x9032` + DST `0x9033` trio is Teric/Tern/Perdix 3 only. Expect `6E 90 30` or NAK `7F 2E <code>`; the session ends with `0x9020` as for an import, and the link stays open until 500 ms after that last write so the computer sees it (otherwise it waits in "Wait Cmnd"/"Sent Dive" until it times out; #88). Hardware-confirmed on Peregrine TX firmware `V105 Classic`: `RDBI 0x9030` and `RDBI 0x9031` both answer `62 <id> <4-byte BE local wall-clock seconds>` (same local value); `WDBI 0x9030` answers `6E 90 30` and sets the clock.
- **Compression**: **LRE per block** — each block's data is an independent stream of 9-bit MSB-first values (bit count must be a multiple of 9): bit 8 set → literal low 8 bits; `0` → end of stream; `1–255` → that many zero bytes — appended to one output buffer. Then XOR delta over the whole buffer: `data[i] ^= data[i-32]` for `i ≥ 32`. Result must be a valid PNF stream, a multiple of 32 bytes.

### 4.2 PNF format (32-byte record grid)

Record types: `0x01` dive sample, `0x02` freedive sample, `0x03` Avelo, `0x10–0x19` opening 0–9, `0x20–0x29` closing 0–9, `0x30` info event, `0xE1` extended sample (tanks 2–3), `0xFF` final record (serial +2, firmware BCD +10, model +13). Unknown record types are skipped. Logversion (opening `0x14` +16) gates fields: ≥7 AI mode/pressures, ≥8 dive mode, ≥9 sample interval + tank serials 0–1, ≥13 tanks 2–3 metadata + `0xE1`, ≥14 HP CCR tanks, ≥17 GNSS records 8–9. Key fields: timestamp opening `0x10` +12; units +8 (0 metric, 1 imperial); density opening `0x13` +3 (1000 fresh, 1020 EN13319, 1030 salt); AI mode opening `0x14` +28; dive mode +1; sample interval opening `0x15` +23 (default 10000 ms); sample field offsets per research artefact; time = sample index × interval (first sample = interval) — so the profile chart's leading depth-0 anchor sits one sample interval before a first logged sample deeper than 0 m (§2.1, ADR-0005); closing `0x20`: max depth +4, dive time (24-bit BE s) +6.

**AI pressure words**: 16-bit; `0xFFFF` AI off, `0xFFFE` no comms 90 s+, `0xFFFD` no comms 30 s, `0xFFFC` transmitter not paired → stored as **Pressure gaps** with reason when AI is active (never interpolated); regular values: top 4 bits transmitter battery level, low 12 bits × 2 psi. When the dive's `aiMode == .off`, there is no pressure series: `0xFFFF` readings are dropped and no Pressure gaps are stored (ADR-0014).

### 4.3 Failure policy, diagnostics, UX (ADR-0012)

- **Per-dive atomic, session-incremental**: a dive is committed only after its PNF stream decompresses and parses completely; interrupted/failed dive discarded; earlier completed dives kept. **No mid-dive resume** — Retry is a fresh manifest-driven pass skipping already-imported dives by canonical identity.
- Connect attempt has bounded timeout (~20 s) with guidance (“computer not found or out of range — wake it and start Bluetooth”); disconnect reports how many dives imported + Retry; single dive failure reported and session continues; cancelling stops cleanly, keeps completed dives, discards partial, no error dialog; never endless spinner or silent failure.
- **Strict on identity/protocol** (unrecognised model, malformed RDBI response, unknown protocol variant, unconfirmable computer → clear refusal, no partial import). **Tolerant on additive content** (known Peregrine TX with newer logversion parses via version gates + skipped unknown record types with non-blocking “newer firmware” warning; refuse only absent/corrupt required records, failing just that dive).
- **AI gaps**: reasoned Pressure gaps in graph and Gas-supply status when AI is active (“AI off” per Gas supply, “No signal 90 s+”, “No signal 30 s”, “Transmitter not paired”); an AI-off dive has no pressure series, pressure chart, or Pressure gaps, while its Gas supply (cylinder/mix) stays and manual start/end pressures remain available for SCR; low/critical battery chip from top bits; gaps never invalidate dive or block planning/weight features; SCR/start-end pressures use first/last valid readings over in-water window; no usable ΔP → SCR unavailable (manual entry/Override can supply).
- **Permission/environment states**: plain messages with recovery path (Bluetooth off; access denied + Settings deep link; etc.), preconditions rather than failure alerts; retry once resolved.
- **Import summary**: ephemeral end-of-import summary — imported / refreshed / skipped counts with each skipped dive named by its computer **Dive number** and **Local date-time** ("Dive #88 · 27 Dec 14:05", or the date alone when the computer reported no number or the log is corrupt; never the serial or fingerprint) + plain reason, and the in-progress line reads "Importing dive i of n"; no persistent failed-import records; only diagnostics retain details, including the raw serial · fingerprint identity.
- **Diagnostics**: local only (excluded from CloudKit and user export archive): timestamp, app/OS version, device name/serial/model/firmware/logversion, step-by-step command outcomes, byte counts, error codes — no dive content, sites, teammates, notes, pressure profiles; last ~10 sessions kept locally; export as text via share sheet.
- **Clock sync**: automatic at the start of every import when Settings' "Sync computer clock on import" toggle is on (default off) — over the import's existing session, after the handshake and before the manifest download. A failed sync is a non-blocking import-summary warning and never affects the import; the outcome is recorded in diagnostics. There is no standalone manual action.
- **Wrong-computer guard**: after the handshake and before the clock sync or manifest, the serial is looked up in the **Dive computer** registry (ADR-0016). A known, named serial proceeds silently and refreshes model, firmware and last-seen; an unknown or unnamed serial prompts for a name on the Import screen, which shows the computer's name or "Serial …". Cancelling disconnects cleanly with nothing downloaded or written.
- **Dive computer display & management**: dive detail and log rows show the computer's name or "Serial …" when unnamed, looked up live from the registry so renaming updates every dive of that serial (manual dives show nothing); the dive log can be filtered by computer (manual dives match no computer); Settings' "Dive computers" list shows every registry record with name/serial, model, firmware, last-seen and dive count, with rename and Forget name (clears the name only, dives untouched).

### 4.4 Defensive parsing rules (normative)

Unknown record types skipped; variable-length RDBI responses (no fixed buffers); logversion-gated fields; opaque manifest bytes; device-reported block size honoured/oversized rejected; model identity via RDBI `0x8060` not model IDs; sample interval read from the log; hardware-ID model mapping avoided; per-dive atomicity; manifest-driven retry idempotence; block sequence/block number mismatch → protocol error; corrupt LRE / truncated stream → that dive fails alone.

**Observed fixture gaps**: captured 61 dives are all imperial, AI-off (mode 0, tank serials `000000`, pressure `0xFFFF`), firmware 105 / logversion 17; their imports carry no pressure series or Pressure gaps, keeping only the Gas supply records. No metric/AI/doubles/dropout captures — synthetic fixtures cover those (metric flag, AI-on sentinels, `0xE1`, interval gates). Capture findings live in the fixture README on `research/peregrine-tx-fixtures`.

---

## 5. GUE calculations & gas planning

(ADR-0004; research artefact `research/gue-scr-gas-planning`)

### 5.1 Constants (per unit system — never converted between systems)

| Item | Metric | Imperial |
|---|---|---|
| Per-diver planning SCR default | 20 L/min | 0.75 ft³/min |
| Ascent rate | 3 m/min | 10 ft/min |
| Minimum Gas floor | 40 bar | 500 psi |
| MG rounding step | next 10 bar | next 100 psi |
| Turn pressure rounding | up to next 10 bar | up to next 100 psi |
| Consumption rounding | up to whole bar | to nearest 50 psi |
| Volume rounding | up to 10 L | up to 1 ft³ |
| Depth ATA | depth/10 + 1 | depth/33 + 1 |

Every dive and Gas plan pins the unit system it is evaluated in (default from app preference at creation); constants/thresholds/floors/rounding come from the pinned system; display-preference changes never recompute a pinned plan.

### 5.2 SCR

`SCR = volume consumed ÷ (time × average ATA)`; volume = bar × water capacity (metric) or ft³ = psi ÷ 100 × GUE tank factor (imperial). Ideal/linear gas — **no Z-factor**. Dive SCR uses the primary Gas supply's pressure drop between first and last valid readings (AI or manual) over the exposure window, elapsed time over the same window, average depth = mean of imported depth samples over that window (fallback imported summary average when samples absent). Overrides replace any input with provenance. Full precision internally; display metric 1 dp L/min, Imperial 2 dp ft³/min; GUE thresholds informational (12–15 good / 15–20 average / 20–25 poor L/min; <0.75 good / >1.0 poor ft³/min). Current GUE formula only; no pre-2017 calculator; no per-segment multi-gas SCR in v1.

**SCR eligibility**: valid when one primary supply, positive ΔP, positive ΔT over window, depth data present; manually created/non-AI dives with entered start/end pressures eligible; multi-supply/gas-switch or missing-depth dives invalid unless overridden; a direct SCR Override is valid on its own. Shown on dive detail. Any dive with a valid SCR is eligible for the recent-dives pool unless excluded — no length or pressure-window filter.

**Planning SCR**: default 20 L/min or 0.75 ft³/min per diver, independent of logs. Optional log-derived: last **10** valid dives in the plan's pinned unit system (dives pinned to the other system are never converted or pooled; any cylinder-set configuration — SCR is already normalised by cylinder capacity, so no single-vs-doubles matching filter), per-dive include/exclude; underlying dives show SCR and effective SCR duration; default aggregate = **75th percentile** (mean/median selectable; underlying dives visible); an Override replaces it and travels with the plan, and the last Override is remembered as the next plan's starting Override while it matches the pinned unit system (otherwise the GUE default applies). Settings does not edit Planning SCR.

### 5.3 Minimum Gas (GUE CAT, SOP v3.0)

- `MG = C × A × T` for open-circuit minimum-deco dives (single & doubles): `C` = 2 divers × the plan's **single common per-diver Planning SCR** (GUE's published shape — one SCR applied to both divers, no per-diver mixing; 40 L/min metric / 1.5 ft³/min imperial at default); `A` = **(max-depth ATA + 1) ÷ 2** (Ascent average depth); `T` = max depth ÷ ascent rate (3 m/min / 10 ft/min) + **1 min** problem-solving. Defaults: 2 divers, per-diver SCR 20 L/min / 0.75 ft³/min editable (or log-derived/Override), 1 problem-solving min, no safety stop. Floor 40 bar / 500 psi **applied last** (after doubles halving effect). Only current CAT; Half+200/Half+15 bar, pre-2017 method, cave rules, deco gas switches out of scope.
- **Gas rule**: All usable, Half usable, or Thirds, computed on `fill − MG` (fill = cylinder rated pressure); turn pressure = fill − share, rounded **up** to next 10 bar / 100 psi; “insufficient gas” when fill ≤ MG.
- **Extras**: minimum-fill calculator (`n × gas needed + MG`); team gas matching by volume for dissimilar cylinder sets (lowest-volume diver limits).
- **Tables**: per-cylinder-set planning table rows max depth 3 m increments (3–39 m) / 10 ft (10–130 ft); columns: **Max depth · Minimum gas · Usable gas · Consumption (per 5 min) · Max gas time (min) · Turn pressure All usable · ½ usable · ⅓ usable** (units bar or psi). MG round up next 10 bar/100 psi (floor last); consumption = one diver's SCR at max depth for 5 min → pressure, rounded up whole bar (metric) / **nearest 50 psi** (imperial); **max gas time** = usable ÷ exact (unrounded) per-minute consumption at max depth, floored to whole minutes (not derived from rounded consumption column); turn pressures round **up** to next 10 bar / 100 psi. Worked examples: D12 (24 L), 200 bar, 30 m → MG 50 bar · usable 150 bar · consumption 17 bar/5 min · max gas time 45 min · turns 50 / 130 / 150 bar. AL80 (TF 2.5), 3000 psi, 100 ft → MG 1700 psi · usable 1300 psi · consumption 600 psi/5 min · max gas time 10 min · turns 1700 / 2400 / 2600 psi.
- **GUE standard gases (2021)**: 0–30 m / 0–100 ft 32/0 (NX32), pO₂ 1.28, END 30 m/100 ft; 30–45 / 100–150 21/35 1.15 27 m/90 ft; 45–60 / 150–200 18/45 1.26 28 m/85 ft; 60–75 / 200–250 15/55 1.27 22 m/73 ft; 75–92 / 250–300 12/65 1.22 20 m/64 ft. Default recreational gas NX32; air allowed; EAN36 not labelled GUE standard. **Triox** (GUE helium-based gas with ≥ 21% O₂ and helium): support as a standard-gas category/preset — **Triox 30/30** (the mix named in GUE's Triox Primer and Cave 1/2 standards), with **21/35** labelled as GUE's normoxic Triox standard bottom gas for 100–150 ft.
- **Notecard print (wetnotes)** — Avery 3×5" index cards, template 5388 (5"w × 3"h cards, 3 per US Letter portrait sheet, 1" top/bottom, 1.75" left/right, 100% scale). Multi-select cylinder sets; **one full cylinder-set table per card**; centered headers/values, multi-row stacked headers with grouped `Turn pressure` super-header, **no footer**; fill = rated pressure; rounding rules above. No saved Gas plans, no weight recommendation cards.

---

## 6. App architecture & UI

(ADR-0010, ADR-0008, ADR-0009)

### 6.1 Packages & targets

- `GoodDiveDomain` — pure Swift: value types, canonical units, identity, merge/split derivations, GUE calculations, weight recommendations, metadata entities.
- `GoodDiveImport` — pure Swift: PNF decoder, LRE/XOR, manifest parser, SLIP + BLE V1 protocol behind a transport protocol with a fake transport.
- `GoodDivePersistence` — SwiftData models + CloudKit config implementing `GoodDiveStore`.
- `GoodDiveUI` — shared SwiftUI views; app targets macOS, iOS, iPadOS.
- Deployment: **iOS/iPadOS 18+, macOS 15+**; Swift 6 strict concurrency; `@MainActor` UI + background `ModelActor` contexts; `Sendable` domain values separated from SwiftData models by `GoodDiveStore`.

### 6.2 Navigation & layout (chosen Variant A — sidebar / tabs)

> **Post-v1 (UI hidden):** the Equipment & weights sidebar item and iPhone tab, the dive-detail weight-check card and entry sheet, Pre-dive lookup (#69), and the Settings body mass field (#67) are hidden in v1; the text below describes the v1+ target. v1 shows Dive log · Gas plan · Import · Settings.

- **macOS**: full sidebar (Dive log · Equipment & weights · Gas plan · Import · Settings) + window toolbar.
- **iPad**: same sidebar at wide widths; **iPad mini is a first-class target**: at iPad mini widths (744 pt portrait) the sidebar collapses to a 72 pt icon rail so content keeps its width; portrait and landscape supported. Profile chart axis tick density stays readable at iPad mini width, and the depth-under-pointer readout is reachable by pointer hover or touch scrub.
- **iPhone**: bottom tab bar for the four primary sections (Dive log, Equipment & weights, Gas plan, Import) + Settings, with pushed dive detail.
- Screens: dive log (filter by labels/site/teammate/Dive leader/Instructor/Trip/effective Operator/computer/date, with multi-select Add to Trip), dive detail (profile with labelled time and depth axes and depth-under-pointer readout, metadata incl. Dive leader or Instructor, Own role, Trip, effective Operator, Weight carried and Water type, weight check, derived/SCR, surface interval), equipment & weights (configurations, weight recommendation with anchor basis/deltas, weight-check entry form, pre-dive lookup), gas plan, import (BLE, summary, diagnostics), settings (units, body mass, team size, default cylinder, sync computer clock on import, dive computers list with rename/forget, People/Operators/Trips management entry points, iCloud sync status, export archive).
- Management screens: Person, Operator and Trip are pushed from Settings on `.managePeople` / `.manageOperators` / `.manageTrips`; each lists its reusable records with a create/edit sheet and a delete confirmation that explains the unlink-only behaviour in §2.4. The Operator list shows and filters by **Operator type**.
- Placement: weight-check entry on dive detail and in Equipment & weights; weight recommendation + pre-dive lookup in Equipment & weights; gas plans under Gas plan.

### 6.3 Gas plan screen (chosen variant 6)

Primary function: **view the gas plan for the selected cylinder set** via a **drop-down/pop-up picker** (single-select, shows `D12 (24 L) · 200 bar`); the in-app table uses the **notecard layout** (multi-row stacked headers, centered values). **Print notecards** is secondary/low-emphasis: a ghost toolbar button opens a dialog with a **multi-select checkbox list** of cylinder sets, card/sheet count, and Print — **no preview in the dialog** (the UI table is the notecard layout). Pills only for passive chips/tiny fixed toggles; never a cylinder-set library or multi-select. No saved gas plans.

### 6.4 Offline guarantees

> **Post-v1 (UI hidden):** the pre-dive weight lookup described below is not reachable in v1 (#69).

Everything local-first: dives, equipment, checks, recommendations, gas plans, notecard printing, export archive work with no cell service or signed out of iCloud; system-scheduled sync never blocks; subtle sync-status chip in sidebar/toolbar; pre-dive weight lookup works offline (panel in Equipment & weights, also reachable from a dive's weight-check card prefilled with that dive's configuration + water type) with no-anchor / withheld / low-confidence states.

---

## 7. Testing strategies

All domain/import suites use **Swift Testing** (no third-party test dependency), deterministic data, fake clocks (no sleeps), and required `swift test` CI jobs on a Linux Swift container + macOS runner. Formatting/lint is not a v1 gate; warnings-as-errors on domain packages.

### 7.1 Gas-planning calculations (`GoodDiveDomainTests`)

- Layers: golden GUE worked-example JSON fixtures (`Packages/GoodDiveDomain/Tests/Fixtures/gue/` — manifest fields `id`, `source` (GUE doc/page/card matching research `[S]` ids), `unitSystem` pinned, `inputs`, `expected`, `basis: gue-stated | good-dive-convention`); property checks (MG monotonic in depth, floor, constants never converted, rounded-required ≥ exact, turn ≥ exact, usable ≥ 0 / insufficient, pressure↔volume round-trips); policy/regression (floors last, CAT only, Half+200 never offered, 75th-percentile aggregation, SCR eligibility, unit pinning); JSON golden snapshots of planning tables (`Tests/Fixtures/tables/`, per preset per unit system, updated only via `GOODDIVE_UPDATE_SNAPSHOTS=1` reviewed diff); `UnitConversionTests` (exact factors, fixed-point round-trips, display-only rounding).
- Files: `MinimumGasTests`, `ScrTests`, `GasRulesTests`, `GasMatchingTests`, `MinimumFillTests`, `PlanningTableTests`, `RecentDiveAggregationTests`, `UnitConversionTests`, fixtures loader.
- CI: Linux container + macOS runner; coverage **≥ 95% line on `GoodDiveDomain`**.

### 7.2 Weight recommendation (`GoodDiveDomainTests`)

- Layers: pure-function delta tests (water type displaced volume + lead correction; gas mass; manufacturer buoyancy specs), anchor selection (median of latest 3 neutral, disagreement warning, pin/exclude/Override; under/over and unconfirmed legacy never anchors), cold-start/withholding, rounding/storage (fixed-point kg, 1 lb / 0.5 kg).
- Fixtures: JSON under `Packages/GoodDiveDomain/Tests/Fixtures/weighting/` with `source`, `basis: manufacturer | physics | good-dive-convention`; representative configurations, buoyancy specs, neutral/over/under checks, anchor sets, water types/gas states.
- Regressions: unknown component withholds; never a generic chart (zero anchors → no number); canonical kg; Overrides preserved on re-import/merge/split; missing body mass withholds cross-water-type recommendation + prompt.
- CI: shared CI; **≥ 95% coverage on weight module**.

### 7.3 Persistence, sync & archive (`GoodDivePersistence` + domain)

- Reusable `GoodDiveStore` contract suite (run against in-memory reference store and SwiftData implementation): CRUD, canonical-identity lookup/upsert, relationships, alias resolution, ordering/filtering.
- Pure-function reconcile tests (deterministic winner earliest `createdAt` then lowest UUID, unions, loser deleted; injected clock).
- Archive round-trip tests: export → restore fresh store, manifest schema validation, raw PNF byte fidelity, JSON fidelity, reconcile by canonical identity, restore never deletes without confirmation, CSV summary.
- Migration tests: a **checked-in store written by an older build** (`Packages/GoodDivePersistence/Tests/Fixtures/Migration/`, provenance in its README) copied to a temp directory and opened through `GoodDiveStoreFactory`: every Person, Dive teammate link, label, dive site, dive computer and setting intact, raw PNF bytes and sample chunks byte-identical; a second launch is a no-op with no second backup and no archive left behind; a store that genuinely cannot be opened reports a failure state and is left untouched; a fresh store opens with the current schema and is stamped with the current version. A store written at test time by the current model classes cannot stand in for one an older build wrote — it always carries the current model hashes, which is the false green that hid the empty-logbook bug. The Teammate→Person rename is a one-time **archive rebaseline**, not a staged `VersionedSchema` stage (ADR-0019): the store is read through a migration-only superset schema, teammates adopted as People by ID, and the logbook rebuilt through the archive into a clean store, so the rebuild never depends on model-version hashes. The archive schema version advances with the same Teammate→Person rename so older archives restore teammates as People. Schema changes stay free until CloudKit is enabled (#91), which freezes the model to additive-only changes.
- CI: **macOS runner only** for SwiftData/CloudKit-adjacent tests; Linux container for contract suite via in-memory store. Coverage: **≥ 90% line on persistence package**, ≥ 95% on reconcile/archive code in domain. Manual on-device checklist at `docs/testing/cloudkit-manual.md` (production schema deployment verified in CloudKit Console; two-device same-dive import convergence; concurrent logbook edit LWW + union; offline/signed-out + sync status; archive restore on fresh install; record app/OS versions/outcome on ticket).

### 7.4 Parser, BLE & import (`GoodDiveImportTests`)

- Layers:
  1. **Golden PNF parsing** over 61 captured dives against `summary.json` (model 13, fw 105, logversion 17, divemode, unit flag, density, max depth, duration, sample count, serial+fingerprint identity; sample times = index × interval; exact stream consumption).
  2. **Synthetic record-stream tests**: per record type & logversion gate (7/8/9/13/14/17), unknown types, sentinels, `0xE1` tanks 2–3, interval, metric/imperial, gas mixes, truncated/corrupt rejection.
  3. **Compression & manifest**: per-block LRE (9-bit MSB-first, zero-run end, bit-count multiple of 9), XOR delta, encode/decode round-trip; manifest header `0xA5C4`/`0x5A23`, fingerprint +4, address +20, opaque remainder.
  4. **BLE V1 protocol over scripted fake transport**: SLIP encode/decode (C0/DB escape, `(total,index)` prefix single & multi-frame e.g. 36-frame firmware upload), 20-byte write chunking, command framing (variable RDBI `0x22`, observed 9-byte `0x35` init `0x24`+2-byte size and libdivecomputer `0x34`+3-byte variant, `0x36` block numbering, `0x37`/`0x2E` exit), full session state machine replayed from transcript.
  5. **End-to-end import pipeline in memory**: fixture set → source records with canonical identities; re-run idempotent (0 new); one corrupt dive fails alone; AI-off sentinels produce no pressure series/gaps; active-AI sentinels → Pressure gaps never interpolated.
- Fixtures under `Packages/GoodDiveImport/Tests/Fixtures/import/`: `observed/peregrine-tx/` (61 anonymised PNF + `summary.json` + README copied from `research/peregrine-tx-fixtures` with provenance commit; sha256 integrity), `synthetic/` (+ `manifest.json` per fixture: id, source, purpose, units, logversion, ai, tanks, sha256, expected), `transcripts/manifest-two-dives.json` (anonymised hex command/response pairs generated from anonymised data only; serial `00000000`, shifted timestamps/fingerprints, blocks re-encoded from anonymised PNF). No raw PacketLogger trace committed.
- Defensive-parsing regression list: unknown record types skipped; variable-length RDBI responses (short/long/padded accepted, malformed rejected); logversion gates; opaque manifest bytes; device-reported block size honoured (`0x82`/`0x92`) / oversized rejected; model identity (no hardware-ID model map; RDBI model identity when present; PNF final model); sample interval from log (default 10000 ms); AI-off sentinels dropped (no series/gaps); active-AI sentinels → reasoned Pressure gaps with battery bits stripped; per-dive atomicity; manifest retry idempotence; block number mismatch → protocol error; corrupt LRE/truncated → dive fails alone.
- Files: `PNFDecoderTests`, `SyntheticRecordStreamTests`, `CompressionTests`, `ManifestTests`, `SlipFramingTests`, `BleSessionTests`, `ImportPipelineTests`, `FixtureIntegrityTests`, `FixtureLoader`.
- CI: Linux container + macOS runner; **≥ 95% line on `GoodDiveImport`**; suite < ~5 s. Local-only manual smoke test against physical Peregrine TX in `docs/testing/peregrine-tx-manual.md` (scan, connect, manifest, download, diagnostics), before releases only.

---

## 8. Proposed implementation-ticket slicing

Foundation first, then parallel waves; blocking edges in parentheses.

**Wave 0 — foundation**
1. **Workspace & CI foundation** — Swift packages (`GoodDiveDomain`, `GoodDiveImport`, `GoodDivePersistence`, `GoodDiveUI`), app targets (macOS/iOS/iPadOS; iOS 18+/macOS 15+, Swift 6 strict concurrency), CI `swift test` required job (Linux + macOS runners). (no blockers)
2. **Canonical units & `UnitConversion`** — fixed-point SI types, exact factors, display rounding, tests. (1)
3. **Domain model & `GoodDiveStore` protocol** — entities, deterministic identities/aliases, merge/split derivations, `Sendable` value types. (1, 2)

**Wave 1 — import & storage foundations (parallel)**
4. **PNF decoder + LRE/XOR + manifest parser** (`GoodDiveImport`) with observed 61-dive fixtures + synthetic streams. (1)
5. **BLE V1 client** — SLIP framing, `(total,index)` segmentation, RDBI/upload commands, fake transport + transcript-driven session state machine. (4)
6. **Import pipeline** — session → source records, identity, per-dive atomicity, retry idempotence, Pressure gaps, import summary, local diagnostics, error/permission states. (3, 4, 5)
7. **Persistence implementation** — SwiftData models (CloudKit-compatible), `GoodDiveStore` implementation, sample chunk records, reconcile pass, migrations. (3)
8. **Export/restore archive** — versioned zip manifest + JSON + raw PNF, restore validation/reconcile, optional CSV summary. (3, 7)

**Wave 2 — domain features (parallel)**
9. **GUE rules & planning tables** — SCR, eligibility/aggregation, CAT Minimum Gas, gas rules, minimum fill, team matching, cylinder presets/tank factors, per-cylinder-set table generator + rounding. (2, 3)
10. **Weighting model** — equipment configurations/components, weight checks, anchor median + deltas, withhold rules, missing-body-mass rule. (2, 3)
11. **Metadata model** — Dive site/Teammate/Label entities, Entry enum, logbook fields, filters, display-name fallback. (3)
12. **Dive editing rules** — in-water window computations, surface intervals, split/merge/undo, aliases/tombstones. (3, 6)

**Wave 3 — app & UI (after domain APIs)**
13. **App shell & navigation (Variant A)** — macOS sidebar+toolbar, iPad sidebar with 72 pt icon rail at iPad mini widths, iPhone tab bar; Settings (units, body mass, team size, sync status/export). (1, 10, 11)
14. **Dive log & dive detail UI** — list with label/site/teammate/date filters, detail (profile, metadata, weight check, SCR, surface interval). (11, 12, 13)
15. **Equipment & weights UI** — configurations, weight recommendation with basis/deltas, weight-check entry, offline pre-dive lookup. (10, 13)
16. **Gas plan screen & notecard print** — drop-down cylinder-set picker (primary), notecard-layout table, secondary print dialog with multi-select checklist → Avery 5388 cards. (9, 13)
17. **Import UI** — BLE foreground flow, per-dive progress, summary, diagnostics export, permission states. (6, 13)

**Wave 4 — hardening**
18. **Test suites & CI gates** — complete gas/weight/persistence/parser suites per §7, coverage gates, manual checklists docs (`cloudkit-manual.md`, `peregrine-tx-manual.md`). (runs alongside 4–17)
19. **Full-spec QA pass** — golden tables, notecard print check on Avery 5388, fixture gaps filled with synthetic metric/AI cases, final review against this specification. (all)

---

## 9. ADR index & open assumptions

| ADR | Decision |
|---|---|
| [0001](docs/adr/0001-import-transports-and-pure-swift-decoder.md) | Import transport: direct BLE with pure-Swift PNF decoder (BLE-only; `.db` file import dropped) |
| [0002](docs/adr/0002-dive-identity.md) | Canonical dive identity: computer serial + 4-byte PNF fingerprint |
| [0003](docs/adr/0003-imported-reading-provenance.md) | Imported readings immutable; overrides separate |
| [0004](docs/adr/0004-gue-calculation-conventions.md) | GUE calculations use per-unit-system constants; ideal gas; CAT only |
| [0005](docs/adr/0005-derived-dive-edits.md) | Source records immutable; trims/splits/merges derived; in-water window 0.75 m |
| [0006](docs/adr/0006-weight-recommendations.md) | Weight recommendations from logged anchor checks + computed deltas; no generic charts |
| [0007](docs/adr/0007-logbook-metadata-ownership.md) | Logbook metadata Good Dive-owned; reusable site/person/operator/trip/label entities; Entry, Operator type and Own role enums |
| [0008](docs/adr/0008-swiftdata-cloudkit-behind-store.md) | SwiftData + CloudKit behind `GoodDiveStore` seam; reconcile pass; offline-first |
| [0009](docs/adr/0009-canonical-si-fixed-point-units.md) | Canonical SI fixed-point units; user values canonical; source and GUE units preserved |
| [0010](docs/adr/0010-pure-swift-packages.md) | Pure-Swift domain/import packages + shared SwiftUI targets; iOS 18+/macOS 15+ |
| [0011](docs/adr/0011-versioned-export-archive.md) | Versioned full-fidelity export archive + additive migrations |
| [0012](docs/adr/0012-import-failure-policy.md) | Import per-dive atomic, strict identity, tolerant additive fields |
| [0013](docs/adr/0013-gas-supplies-user-managed-after-import.md) | Gas supplies user-managed after import; deleting a supply removes gaps, retains transmitter, promotes primary |
| [0014](docs/adr/0014-ai-off-no-pressure-series.md) | AI-off dives have no pressure series or Pressure gaps; Gas supply and manual pressures remain |
| [0015](docs/adr/0015-dive-start-is-local-date-time.md) | Dive start is a local date-time; no time-zone conversion, no computer-reported UTC offset |
| [0016](docs/adr/0016-dive-computer-registry.md) | Dive computers are a registry keyed by serial: name/model/firmware/last-seen, dives reference the bare serial |
| [0017](docs/adr/0017-dive-deletion-is-a-hard-delete.md) | Dive deletion is a hard delete of the dive and its derivation group; re-import recreates it |
| [0018](docs/adr/0018-rdbi-serial-is-the-dive-computer-identity.md) | The RDBI serial is the only Dive computer identity source; the PNF final-record serial is not compared |
| [0019](docs/adr/0019-dive-roles-operators-and-trips.md) | Dive leader/Instructor as one Person role, Own role, Operator live-inherited from Trip with Dive override, flat Trip |
| [0020](docs/adr/0020-surface-positions-belong-to-the-dive.md) | Surface positions belong to the Dive (ordered records with accuracy, role and source); Dive site coordinates stay separate; PNF GNSS parsed but not surfaced |

**Open assumptions / notes for implementation**

- Captured BLE protocol uses 9-byte `0x35` init (`0x24`, 2-byte size) and per-block LRE; libdivecomputer `master` uses `0x34` + 3-byte size — parser/client tests cover both; verify against physical firmware when possible.
- Fixture gaps: metric, AI-on/dropout, multi-transmitter, and other firmware/logversion captures are synthetic until further hardware captures exist. Synthetic fixtures cover metric units, AI-on sentinels/Pressure gaps, `0xE1` tanks 2–3, multi-transmitter serials, gas mixes, and logversion gates 7/8/9/13/14/17.
- Weight delta constants sourced from the weighting research fact sheet (primary sources cited there; stored in the spec/ADR reasoning, not committed as a separate file).
- Brackish water-type density is unpinned in v1: Weighting withholds cross-water-type adjustments involving Brackish (`unknownWaterDensity`) unless a documented density is supplied, while exact Brackish anchors remain numeric (ADR-0006; weighting fixtures cite regional examples).
- CloudKit production schema must be deployed to production for TestFlight/App Store builds; paid Apple Developer Program required.
