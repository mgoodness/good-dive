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

`GoodDiveRootView(store:platform:syncStatus:exportService:initialSection:)`
creates the `@MainActor` `AppShellViewModel` and injects:

- the model with `.environment(model)` (`@Environment(AppShellViewModel.self)`);
- the `GoodDiveStore` seam through `\.goodDiveStore`
  (`@Environment(\.goodDiveStore)`), defaulting to the offline
  `InMemoryGoodDiveStore`;
- the export archive seam through `\.exportArchiveService`, defaulting to
  `UnavailableExportArchiveService` (ticket #34 supplies the real archive
  implementation).

Feature screens read `GoodDiveStore` value types only — never SwiftData model
classes (ADR-0008). Navigation methods on `AppShellViewModel`:

- `select(_ section:)` — switch top-level section and clear the pushed path.
- `openDive(id:)` — switch to Dive log and push `.diveDetail(id:)`.
- `navigateBack()` / `returnToDiveLog()` — pop the pushed route or return to
  the Dive log root (the "‹ Dive log" control appears on every platform).

Settings methods (`setDisplayUnitSystem`, `setBodyMass`, `setPlanningSCR`,
`setTeamSize`) persist through `store.saveSettings`; changing display units
converts presentation only and never rewrites stored body mass (ADR-0009).

## Feature screen seams (#40–#43)

These public views are routed by the shell today and render placeholders.
Replace each body in place; keep the public view name/init so navigation and
app wiring do not change:

| Screen | Owner | Entry point |
| --- | --- | --- |
| Dive log | #40 | `DiveLogScreen()` |
| Dive detail | #40 | `DiveDetailScreen(diveID:)` (route `.diveDetail(id:)`) |
| Equipment & weights | #41 | `EquipmentAndWeightsScreen()` |
| Gas plan | #42 | `GasPlanScreen()` |
| Import | #43 | `ImportScreen()` |
| Settings | #39 | `SettingsScreen()` |

Each screen can read `@Environment(AppShellViewModel.self)` and
`@Environment(\.goodDiveStore)`; the shell owns all routes, tabs, sidebar,
toolbar and the "‹ Dive log" back control.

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
