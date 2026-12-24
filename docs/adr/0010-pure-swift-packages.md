# Pure-Swift domain and import packages, shared SwiftUI app targets

The codebase splits into pure Swift packages and a thin app layer: `GoodDiveDomain` (value types, canonical units, identity, merge/split derivations, GUE SCR and Minimum Gas, weight recommendations, equipment metadata) and `GoodDiveImport` (PNF decoder and BLE V1 protocol logic behind a transport protocol with a fake transport) have no SwiftUI, SwiftData or CoreBluetooth dependency and run under `swift test` in CI; `GoodDivePersistence` owns the SwiftData models and CloudKit configuration behind `GoodDiveStore`; `GoodDiveUI` holds shared SwiftUI views for the macOS, iOS and iPadOS app targets. Deployment floor is iOS/iPadOS 18+ and macOS 15+, Swift 6 with strict concurrency: `@MainActor` UI contexts, background `ModelActor`/task contexts for import, parsing and reconciliation, and `Sendable` domain value types separated from SwiftData model classes at the store seam.

**Considered Options**

- Logic inside the app target — rejected: every parser, GUE and weight test would need Xcode UI test harnesses and BLE hardware.
- A multiplatform UI framework (Kotlin/Flutter) now — rejected: the target product is a native Swift/SwiftUI Apple app, and Android is a someday-maybe.
