# GoodDiveUI

Shared SwiftUI implementation of the Variant A app shell (SPEC §6.1–6.4,
ADR-0010, ADR-0008). The macOS, iOS and iPadOS app targets render
`GoodDiveRootView`; this package owns navigation chrome, the Settings screen,
the sync-status chip and the environment seams that feature screens build
against.

## Navigation (Variant A)

- **macOS**: full sidebar (220 pt) + window toolbar.
- **iPad**: full sidebar (240 pt) at wide widths; below 800 pt available width
  (iPad mini portrait is 744 pt) the sidebar collapses to a 72 pt icon rail.
  Both portrait and landscape are supported.
- **iPhone**: bottom tab bar for the four primary sections plus Settings, with
  dive detail pushed from the dive log.

### Route/screen enums

| Type | Purpose |
| --- | --- |
| `AppSection` | Top-level destinations in order: `.diveLog`, `.equipmentAndWeights`, `.gasPlan`, `.importDives`, `.settings`. `primarySections` is the first four; `tabBarSections` adds Settings. |
| `AppRoute` | Pushed destinations in a section's `NavigationStack`; `.diveDetail(id:)` is the route #40 fills in. |
| `AppScreen` | Currently visible screen: `.section(AppSection)` or `.diveDetail(id:)`; `highlightedSection` resolves dive detail back to Dive log. |
| `AppPlatform` | `.macOS`, `.iPad`, `.iPhone` (`.current` uses UIKit idiom under `#if canImport(UIKit)`). |
| `NavigationLayout` | Resolved chrome for platform + available width: `.sidebar(width:)`, `.iconRail(width:)`, `.tabBar`. |

### Shell view model and store seam

`GoodDiveRootView(store:platform:syncStatus:exportService:restoreService:initialSection:syncStatusUpdates:importCentral:)`
creates the `@MainActor` `AppShellViewModel` and injects:

- the model with `.environment(model)` (`@Environment(AppShellViewModel.self)`);
- the `GoodDiveStore` seam through `\.goodDiveStore`
  (`@Environment(\.goodDiveStore)`), defaulting to the offline
  `InMemoryGoodDiveStore`;
- the archive export seam through `\.exportArchiveService`, defaulting to the
  real `StoreExportArchiveService`, and the matching restore seam on the shell
  (`StoreArchiveRestoreService`, validating schema and requiring confirmation
  for replace-mode deletions);
- a shared `DiveEditingService` through `\.diveEditingService` so split/merge
  derivations stay durable across dive log and dive detail;
- the foreground import seams `\.importSessionDriver` (default
  `PipelineImportSession`), `\.importDiagnosticsLog`, and an injectable
  `importCentral` (`BleCentral`: scan and connect-by-identifier — CoreBluetooth
  in the app, unavailable offline). Device-local, unsynced scan state
  (`PeripheralPreferences`: peripheral identifier→serial map and the preferred
  computer) lives in `UserDefaults`, never in the store or archive;
- optional `syncStatusUpdates` from the app layer's CloudKit monitor so the
  sync-status chip reflects real account/sync state while remaining graceful
  offline or signed out.

Feature screens read `GoodDiveStore` value types only — never SwiftData model
classes (ADR-0008). Navigation methods on `AppShellViewModel`:

- `select(_ section:)` — switch top-level section and clear the pushed path.
- `openDive(id:)` — switch to Dive log and push `.diveDetail(id:)`.
- `navigateBack()` / `returnToDiveLog()` — pop the pushed route or return to
  the Dive log root (the "‹ Dive log" control appears on every platform).

Settings methods (`setDisplayUnitSystem`, `setBodyMass`, `setPlanningSCR`,
`setTeamSize`) persist through `store.saveSettings`; changing display units
converts presentation only and never rewrites stored body mass (ADR-0009).

## Feature screens (#39–#43)

These public views are routed by the shell and render the implemented features,
not placeholders. Keep the public view name/init so navigation and app wiring
do not change:

| Screen | Implementation | Entry point |
| --- | --- | --- |
| Dive log | Filters, manual dive creation, merge selection, display-name fallback | `DiveLogScreen()` |
| Dive detail | Profile, logbook + SCR Override entry, gas supply cylinder capacity, weight-check entry + pre-dive lookup, split/merge/undo | `DiveDetailScreen(diveID:)` (route `.diveDetail(id:)`) |
| Equipment & weights | Configurations, weight recommendation with gas mix/dry-gear/component-offset inputs, weight-check entry (date/time + neutral reserve gas), pre-dive lookup | `EquipmentAndWeightsScreen()` |
| Gas plan | Single-select cylinder-set picker (notecard layout), log-derived Planning SCR with include/exclude and method selection, print dialog | `GasPlanScreen()` |
| Import | BLE foreground flow, per-dive progress, cancel through connect/read, summary, diagnostics | `ImportScreen()` |
| Settings | Units/profile, sync + archive export/restore (with replace confirmation) | `SettingsScreen()` |

Each screen can read `@Environment(AppShellViewModel.self)` and
`@Environment(\.goodDiveStore)`; the shell owns all routes, tabs, sidebar,
toolbar and the "‹ Dive log" back control.

## Loading before display (global rule)

Every store-backed screen, sheet and panel loads its data before rendering its
fields. This is a global rule new screens must follow:

- Each view model exposes one `LoadState<Presentation>` value with three cases:
  `.initialLoading` (nothing loaded yet), `.loaded(Presentation)` (the fully
  built presentation value) and `.failed(String)` (the explicit load error).
  Do not add per-screen `isLoaded` / `hasLoaded` / `isLoading` booleans or
  optional-model gates; refreshing after `.loaded` keeps the existing
  `Presentation` visible and never re-enters `.initialLoading`.
- Views render the shared `LoadStateView` (in `Views/LoadState.swift`) around
  their content, consuming the loaded presentation non-optionally. It shows the
  shared `LoadingView` (`ProgressView` with the "Loading…" accessibility label
  and `loading-state` identifier), the explicit `LoadErrorView` for `.failed`,
  or the content closure for `.loaded`.
- While `.initialLoading`, never render default or empty field values (`—`,
  empty logbook/pickers, "0 dives", default settings, empty recent-dives copy)
  and never enable field actions (Edit logbook, gas-supply edits, weight-check
  editing, merge/split/undo, filters, New dive, print). Sheets present only
  from `.loaded` so prefilled drafts are the loaded fields.
- A failed initial load shows the explicit error state instead of placeholder
  or misleading empty content. A reload after `.loaded` keeps the current
  content visible while refreshing and surfaces any reload failure inline.

All current screens and panels follow this convention: Dive detail, Dive log,
Settings, Equipment & weights, Pre-dive lookup, Gas plan
(including its recent-dive SCR load) and Import.

## Offline previews and platform notes

- `PreviewFixtures.store()` returns an in-memory `GoodDiveStore`; all
  `#Preview` blocks and tests use it, so previews need no network or iCloud
  account. `GoodDiveApp` falls back from CloudKit to a local SwiftData store
  and then to in-memory if the CloudKit container cannot be created.
- The layout resolver measures available width via `GeometryReader` instead of
  size classes, so iPad mini portrait (744 pt) and landscape both behave per
  SPEC §6.2. The breakpoint is documented on
  `NavigationLayout.iPadSidebarBreakpoint`.
- iOS-only modifiers (`navigationBarBackButtonHidden`, `keyboardType`) and
  `UIDevice` idiom detection are guarded with `#if os(iOS)` /
  `#if canImport(UIKit)` so `swift test` and `swift build` work on macOS.
- `AppShellRenderTests` (macOS-only) renders the root shell headlessly with
  `NSHostingView` at macOS, iPad, iPad mini and iPhone sizes.
