# Full-spec QA pass — issue #45

**Scope:** Good Dive v1 (`SPEC.md` §1–§7, §9; all ADRs; `GLOSSARY.md`) against the
Wave 0–4 implementation merged on `integration/v1` (base `c450f44`).
**Date:** 2026-12-24
**Outcome:** PASS on the automated, local-verifiable scope; fixes and decisions
listed below are applied on the QA branch with regression tests. On-device
CloudKit and physical Peregrine TX checks remain manual release gates.

## 1. SPEC walkthrough

| SPEC area | Evidence / result |
| --- | --- |
| §6.1 packages & targets | `GoodDiveDomain`, `GoodDiveImport`, `GoodDivePersistence` (SwiftData/CloudKit models), `GoodDiveUI` shared SwiftUI; app targets build `App/GoodDive.xcodeproj` for macOS/iOS/iPadOS. Platforms iOS 18+/macOS 15+, Swift 6 strict concurrency; warnings-as-errors on domain/import/persistence. Packages and app build are wired in `.github/workflows/ci.yml`. |
| §6.2–6.4 navigation & UI | `AppShellNavigationTests`, `AppShellRenderTests` cover macOS sidebar, iPad wide sidebar, iPad mini 744 pt 72 pt icon rail, iPhone tab bar + pushed detail. Screens exist for Dive log, Dive detail, Equipment & weights, Gas plan, Import, Settings; weight-check entry on dive detail and Equipment & weights; pre-dive lookup in Equipment & weights and dive card. Settings export action now uses the real `StoreExportArchiveService` (see fixes). |
| §2.1 dives & records | Canonical identity `(serial, fingerprint)` + documented deterministic UUIDv8 (`IdentityTests`), immutable source records, in-water > 0.75 m window with trapezoidal average depth (`InWaterWindowTests`), surface intervals (`SurfaceIntervalTests`), manual split/merge/undo with aliases/tombstones (`DiveSplitTests`, `DiveMergeTests`, `DiveEditingServiceTests`, `DiveEditingServiceCoverageTests`), override provenance and re-import refresh. |
| §2.2 gas & cylinders | Presets/valve configuration/count, stored GUE rounded tank factors + derived fallback, rated-pressure fill only, gas-mix presets including NX32/Triox 30/30/21/35 and no EAN36 standard (`CylinderPresetTests`, `StandardGasTests`, `GasMatchingTests`). Imported tank serials now create deterministic `Transmitter` records linked to `GasSupply.transmitterID` (see fixes). |
| §2.3 equipment & weighting | Configurations, water types, weight checks (distribution sums to total, one linked check per dive), anchor median/recency/pin/exclude/Override, water/gas/manufacturer deltas, unknown-component and missing-body-mass withholding, Brackish documented withhold (`WeightingFixtureTests`, `RecommendationEngineTests`, `WaterDeltaTests`, `AnchorSelectionTests`, `WeightValidationTests`, `RoundingTests`; fixtures under `Tests/Fixtures/weighting/` all cite sources/basis). |
| §2.4 metadata & logbook | Reusable Dive site/Person/Operator/Trip/Label, case-insensitive unique labels, Entry, Operator type and Own role enums; one optional leadership relationship (Dive leader or Instructor, never both) with Own role unset meaning an ordinary dive; one optional Trip link and an Operator override whose effective Operator resolves live as override → linked Trip's Operator (Operator inheritance only); Trip start/end Local date ranges stored on the Trip; delete is unlink-only and bumps `logbookRevision`; filters by any-match labels + site + teammate + Dive leader + Instructor + Trip + effective Operator + computer + inclusive date, plus multi-select Add to Trip and the Person/Operator/Trip management surfaces (`MetadataEntityTests`, `MetadataFilterTests`, `DiveLeadershipTests`, `EffectiveOperatorTests`, `OperatorInheritanceTests`, `TripTests`, `LocalDateTests`, `DiveLogbookFieldsTests`, `DivePresentationTests`, `DiveMetadataInheritanceTests`; store contract `deletingPersonUnlinksAndBumpsRevisions` / `deletingOperatorClearsTripAndDiveOverrides` / `deletingTripUnlinksDives` on both the in-memory and SwiftData stores; `DiveLogViewModelTests`, `DiveLogControlsRenderTests`, `PersonManagementViewModelTests`, `OperatorManagementViewModelTests`, `TripManagementViewModelTests`). |
| §3 persistence, sync, units, archive | Canonical Int64 fixed-point SI units and exact conversion factors (`UnitConversionTests`); CloudKit-compatible SwiftData schema (optional/defaulted attributes, explicit inverses, raw enums, `schemaVersion` on root records; `SchemaCompatibilityTests`), store contract suite against in-memory and SwiftData (`InMemoryContractTests`, `SwiftDataContractTests`), the one-time archive rebaseline over a checked-in pre-rename store, retired in #119 with its fixture and suite (`LegacyStoreRebaselineTests`), its remaining behaviour covered by `StoreFactoryTests` and `StoreIdentityTests`, reconcile pass deterministic winner/unions/loser removal (`ReconcilePassTests`, `SwiftDataReconcileTests`), archive round-trip with raw PNF bytes and CSV summary (`ArchiveRoundTripTests`, `ArchiveRestoreTests`, `ArchiveZipTests`, persistence archive round-trip). |
| §4 import pipeline | BLE V1 over fake transport (`SlipFramingTests`, `BleSessionTests`, `FakeTransportTests`, transcript fixture + sha256); PNF grid/manifest/LRE+XOR (`PNFDecoderTests`, `ManifestTests`, `CompressionTests`); 61 observed fixtures golden-parsed; defensive rules (unknown types, gates, block numbering, device max response, sentinels, corrupt LRE/truncated, per-dive atomicity, cancellation, idempotent rerun) covered in `SyntheticRecordStreamTests` and `ImportPipelineTests`; failure policy, permission states, ephemeral summary, local-only diagnostics in `ImportProgressTests` and UI tests. |
| §5 GUE calculations & planning | Worked examples and golden GUE manifest fixtures (`GoldenFixtureTests`), CAT Minimum Gas with floor applied last (`MinimumGasTests`), SCR eligibility/overrides/display (`ScrTests`), Planning SCR aggregation + 75th percentile (`RecentDiveAggregationTests`), gas rules/rounding up (`GasRulesTests`), minimum fill (`MinimumFillTests`), team matching (`GasMatchingTests`), planning tables 13 rows and snapshots (`PlanningTableTests`), standard gases (`StandardGasTests`), notecard layout/PDF (`GasPlanNotecardLayoutTests`, `GasPlanNotecardPDFRendererTests`, `GasPlanTablePresentationTests`). |
| §7 testing strategies | Swift Testing throughout, deterministic clocks/data, no sleeps/network/hardware/iCloud; required `swift test` Linux + macOS CI jobs; coverage gates run per package (see §5 below); manual checklists documented in `docs/testing/cloudkit-manual.md` and `docs/testing/peregrine-tx-manual.md`. |

## 2. Golden tables (SPEC §5.3 worked examples)

Verified in committed fixtures and tests, and encoded in code:

- **D12 (24 L), 200 bar, 30 m (metric):** `Tests/Fixtures/gue/manifest.json`
  fixture `mg-d12-30m-table-row` and `PlanningTableTests`: MG **50 bar**, usable
  **150 bar**, consumption **17 bar / 5 min**, max gas time **45 min** (exact
  rational arithmetic; not the prototype's 44-min floating-point artefact),
  turns **50 / 130 / 150 bar**.
- **AL80 TF 2.5, 3000 psi, 100 ft (imperial):** fixture
  `mg-al80-100ft-table-row`: MG **1700 psi**, usable **1300 psi**, consumption
  **600 psi / 5 min** (nearest 50), max gas time **10 min**, turns **1700 /
  2400 / 2600 psi** (round up to next 100 psi).
- UI presentation tests assert the same row values in the notecard-layout table
  (`GasPlanTablePresentationTests`, `GasPlanViewModelTests`).

## 3. Notecard print geometry (Avery 5388)

`Avery5388Layout.standard` and `GasPlanNotecardPDFRenderer` implement and
`GasPlanNotecardLayoutTests` / `GasPlanNotecardPDFRendererTests` verify:

- US Letter portrait **612 × 792 pt** (8.5" × 11"), cards **360 × 216 pt**
  (5" × 3"), **3 per sheet** at top offsets 1" / 4" / 7" (72 / 288 / 504 pt),
  left offset 1.75" (126 pt), right margin 1.75", top/bottom margins 1", scale
  **1.0 (100%)**.
- **One full cylinder-set table per card** (13 rows), pagination 3 cards per
  sheet with `ceil(N/3)` sheets; ink-bounds test confirms no ink in the page
  margins and no footer content.
- Centered headers/values, multi-row stacked headers, grouped **`Turn pressure`**
  super-header over `All usable` / `½ usable` / `⅓ usable`; print dialog has
  multi-select checklist, card/sheet counts and Print, no preview; in-app table
  uses the notecard layout (`GasPlanScreenRenderTests`).

## 4. Fixture gaps (SPEC §4.4, §7.4)

`Tests/Fixtures/import/synthetic/manifest.json` holds 15 synthetic fixtures with
sha256 entries verified by `FixtureIntegrityTests`:

- metric flag (`metric-units`), AI on + pressure words (`gate7-ai-pressures`,
  `gate13`/`gate14`/`gate17`/`e1-tanks-2-3`), AI sentinels / Pressure gaps
  (`ai-sentinels`, plus pipeline gap assertions), `0xE1` tanks 2–3
  (`e1-tanks-2-3`, `gate13-tanks-e1`), gas mixes (`gas-mixes`), interval default
  (`interval-default`), unknown record types (`unknown-record-types`),
  failure cases (`truncated-33-bytes`, `missing-required-record`,
  `corrupt-lre-block`), and explicit logversion gates 7/8/9/13/14/17.
- **Multi-transmitter** is covered by `gate13-tanks-e1` (four tank serials
  T1–T4 with four pressure series including `0xE1`), plus a new pipeline test
  asserting four deterministic `Transmitter` records are linked to the four gas
  supplies (`ImportPipelineTests.importsMultiTransmitterTankSerialsIntoLinkedTransmitters`).
  The manifest purpose text and fixtures README were updated to document this;
  binary fixture bytes and sha256 values are unchanged and still verified.
- All 61 observed fixtures remain imperial/AI-off/FW105/logversion 17 as
  documented; synthetic cases fill the gaps until further hardware captures.

## 5. Automated gates run

| Command | Result |
| --- | --- |
| `bash scripts/check-coverage.sh GoodDiveDomain` | PASS — 250 tests / 43 suites; gas 1410/1425 = **98.95%**, weighting 1207/1225 = **98.53%**, archive/reconcile 1099/1108 = **99.19%**, package 6485/6640 = **97.67%** (all ≥ 95%). |
| `bash scripts/check-coverage.sh GoodDiveImport` | PASS — 128 tests / 13 suites; **2464/2483 = 99.23%** (≥ 95%); suite runs well under the ~5 s budget (~0.53 s test run). |
| `bash scripts/check-coverage.sh GoodDivePersistence` | PASS — 40 tests / 10 suites; SwiftData sources present; **1656/1714 = 96.62%** (≥ 90%). |
| `swift test --package-path Packages/GoodDiveUI` | PASS — 100 tests / 27 suites. |
| Golden snapshots | Read-only committed `Tests/Fixtures/tables/*.json` (12 preset×unit files) decode and match generator in `PlanningTableTests`; transcript fixture matches generator and sidecar SHA-256 in `FixtureIntegrityTests`/`BleSessionTests`. |

The local `xcodebuild` app build could not run in this environment because the
installed Xcode is missing the CoreSimulator plugin; the app target build steps
are covered by `.github/workflows/ci.yml` (macOS + iOS Simulator) on CI.

## 6. Manual checklists review

- `docs/testing/cloudkit-manual.md` reviewed: sections cover production schema
  deployment, two-device same-dive convergence, concurrent LWW + union, offline
  signed-out behaviour + sync chip, fresh-install archive restore and reporting.
  Restore steps now note that they use the build's restore entry point (or the
  release verification harness where no in-app restore action is exposed).
  These checks remain **manual/on-device** because CI has no iCloud account or
  network.
- `docs/testing/peregrine-tx-manual.md` reviewed: scan, connect/identity
  (`0x8010`/`0x8011`/`0x8060`/`0x8021`), manifest, compressed download,
  diagnostics and clean session end match the implemented protocol. Step 4 now
  also asks to verify the PNF final-record model byte 13. These checks remain
  **manual/on-device** on a physical Peregrine TX.
- Local-verifiable parts of both checklists are covered by automated suites
  above (reconcile, archive restore, protocol transcript, fixtures, store
  contract, diagnostics).

## 7. Decisions & fixes from this QA pass

1. **Transmitter mapping (fix).** `ImportBundleMapper` now turns PNF tank
   serials (six-digit BCD) into deterministic `Transmitter` records
   (`DeterministicUUID.transmitter(serialNumber:)`, documented in
   `DeterministicUUID`) and links each imported `GasSupply.transmitterID`; the
   bundle saves transmitters atomically in both store implementations. Covered
   by `ImportPipelineTests.importsMultiTransmitterTankSerialsIntoLinkedTransmitters`
   and `IdentityTests`.
2. **Real export archive service (fix).** Added `StoreExportArchiveService`
   using `ArchiveExporter` and wired it as the default export service in
   `GoodDiveRootView` (and therefore the app), so Settings → Export archive works
   offline instead of returning “not available yet”. Covered by
   `ArchiveExportServiceTests`.
3. **Launch and remote-change reconcile wiring (fix).** Added
   `ReconcileRunning`; `AppShellViewModel.load()` runs the app-level reconcile
   pass on launch (tested in `AppShellViewModelTests.launchReconcile`), and the
   app target observes `NSPersistentStoreRemoteChange` to run it again on remote
   changes.
4. **Brackish water-type density (decision recorded).** SPEC names Brackish but
   pins no numeric density. Good Dive keeps the withhold convention: exact
   Brackish anchors remain numeric; cross-water-type deltas involving Brackish
   withhold with `unknownWaterDensity` unless a documented density is supplied.
   Recorded in ADR-0006, SPEC §9 open assumptions, `WaterType` doc comment and
   weighting fixtures/tests (`water-brackish.json`, `WaterDeltaTests`,
   `RecommendationEngineTests`).
5. **Turn pressures and D12 max gas time (verified).** Turns round **up** to the
   next 10 bar / 100 psi (`GasRulesCalculator`, `PlanningTableGenerator`); D12
   30 m max gas time is **45 min** via exact rational arithmetic
   (`ExactArithmetic.swift`), verified in golden fixtures and snapshots.
6. **Checklist accuracy (docs).** `peregrine-tx-manual.md` step 4 mentions the
   final PNF model byte; `cloudkit-manual.md` §5 notes the restore entry-point
   expectation; `Tests/Fixtures/import/README.md` and synthetic manifest purpose
   mention multi-transmitter coverage.

## 8. Wave 0–4 acceptance review

- **Wave 0 (#27–#29):** workspace/CI, canonical units, domain model + store
  protocol — verified by package suites, coverage gates, `UnitConversionTests`,
  `DomainModelTests`, contract suites.
- **Wave 1 (#30–#34):** PNF/LRE/manifest, BLE V1 client, import pipeline,
  persistence, archive — verified by fixture/transcript/synthetic/import suites,
  contract + migration + reconcile + archive round-trip tests.
- **Wave 2 (#35–#38):** GUE rules/tables, weighting, metadata, editing — verified
  by golden fixtures, table snapshots, weighting fixtures, metadata and
  split/merge/undo suites.
- **Wave 3 (#39–#43):** app shell, dive log/detail UI, equipment/weights UI, gas
  plan/notecards, import UI — verified by UI unit/view-model/headless render
  tests and geometry/PDF tests; export/reconcile wiring fixed this pass.
- **Wave 4 (#44, #45):** test suites/CI gates, golden snapshot workflow, manual
  checklists — gates run green, this QA record added.

## 9. Remaining non-blocking follow-ups (not changed here)

- **Log-derived Planning SCR UI surfacing:** the domain API (last 10 valid
  dives, no cylinder-set filter, 75th percentile/mean/median, include/exclude,
  Override) is implemented and tested (`PlanningSCRBuilder`,
  `RecentDiveAggregationTests`), but the Gas plan screen currently pins the
  default/Override SCR only; surfacing per-dive include/exclude and underlying
  dives is a UI follow-up (not in ticket #42’s scope).
- **App restore action:** `ArchiveRestorer` is implemented and fully tested;
  the in-app Settings screen currently exposes export only. A restore file
  picker/confirmation flow is a follow-up; the manual checklist notes this.
- **Sync-status chip wiring:** the shell renders every `SyncStatus` state and
  stays offline-safe, but the app target does not yet observe live CloudKit
  account/sync state (currently starts `.localOnly`); validate and wire on
  device before release.
- **Sample chunk payloads:** source sample series are JSON-encoded and split
  into immutable ≤4 KiB `SampleChunk` records keyed by identity + index; no
  additional compression codec is applied (record sizes remain far below the
  CloudKit 1 MiB limit).

## 10. Code-review fix pass (integration/v1 vs main)

A two-axis code review (standards + spec) was closed in a follow-up branch.
Decisions and fixes applied:

- **Imported cylinder capacity / Dive SCR:** imported Gas supplies resolve
  identifiable PNF tank labels ("12", "AL80", …) to published Cylinder presets
  in `ImportMapping`; generic labels remain editable via dive detail's Gas
  supplies cylinder editor (persisted through `GoodDiveStore`). Manual dives
  can add a Gas supply and enter start/end pressure, duration, average depth or
  a direct SCR Override (provenance user+time), making SCR available end-to-end.
- **Durable split/merge:** `DiveDerivationRecord` persists split points and
  merge membership in the store (and archive) so sample resolution and
  Unsplit/Unmerge work after relaunch or on another device; aliases still
  resolve re-imports.
- **Bluetooth permissions:** App target declares
  `NSBluetoothAlwaysUsageDescription` for iOS/iPadOS/macOS and ships a macOS
  entitlements file with `com.apple.security.app-sandbox` +
  `com.apple.security.device.bluetooth`; CloudKit keys live in a separate
  opt-in `App/GoodDive-CloudKit.entitlements` so free-Personal-Team and ad-hoc
  local builds still launch (ad-hoc signing rejects restricted iCloud
  entitlements).
- **Manual dives and overrides:** Dive log has a New dive path; dive detail
  logbook editor saves SCR/pressure Overrides with provenance.
- **Log-derived Planning SCR:** Gas plan screen surfaces recent valid dives
  (last 10, per-dive include/exclude, 75th percentile default with mean/median
  selectable, underlying dives visible) and an Override that travels with the
  plan and print tables.
- **Dive-detail weighting + weight checks:** pre-dive lookup is reachable from
  the dive weight-check card prefilled from check/dive configuration + water
  type; weight-check entry is on dive detail; the form has date/time and
  neutral-check reserve gas.
- **Archive restore:** Settings exposes restore with merge/replace modes,
  schema validation and replace deletion confirmation via
  `StoreArchiveRestoreService`; `ArchiveRestorer` remains the implementation.
- **Sync chip:** `CloudKitSyncMonitor` in the app observes account status and
  `NSPersistentCloudKitContainer` events and feeds
  `AppShellViewModel.updateSyncStatus` through `SyncStatusReducer`; signed-out
  and local-only states remain graceful.
- **Metadata management:** Settings manages reusable Dive sites (location +
  coordinates), People (notes; a Person holds the Teammate role on a Dive) and
  Labels with rename/delete propagation.
- **Cancellation and timeouts:** CoreBluetooth connect/read honour task
  cancellation; cancelling connect stops cleanly with no error card; a
  mid-session timeout is `.sessionTimeout(importedCount:)` distinct from the
  ~20 s connect timeout guidance.
- **Sample chunks:** compressed `Data` payloads use the pure-Swift
  `SamplePayloadCodec` shared by import and editing; Dive number is populated
  from opening record 0 bytes +2..+3; preset cylinders derive tank factor.
- **Weighting inputs:** Equipment & weights wires gas mix, dry-gear mass and
  per-component offsets into `WeightingOptions`.
- **Scope/vocabulary/standards:** saved Gas plans removed from store + archive
  (domain planning table remains); merged metadata now fills blanks only
  (reconcile still unions collections); Gas supply/Cylinder, Water type and
  Label vocabulary corrected; gas-state pressure honours display units; tests
  use injected clocks; shared SHA-256/DiveQuery/unit symbols/presentation
  mapping/typed Override keys/generic upsert/MetadataService helpers/split
  DiveDetailViewModel concerns; dead formatters removed; coverage script runs
  each suite once; `Packages/GoodDiveUI/README.md` matches real seams/screens.
