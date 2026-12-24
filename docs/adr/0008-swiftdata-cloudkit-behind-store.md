# SwiftData + CloudKit behind a GoodDiveStore seam

Good Dive v1 persists through **SwiftData with CloudKit**, with the schema designed CloudKit-compatible from day one: every stored property optional or defaulted, every relationship optional with an explicit inverse, no unique constraints, enums stored as raw values, and no field renames after production (additive changes only). All UI and features talk to a `GoodDiveStore` repository protocol over `Sendable` value types, so the SwiftData/CloudKit implementation is swappable; canonical identities are deterministic UUIDs derived from source identity, and same-dive duplicates created on two offline devices are reconciled by an app-level pass (winner: earliest `createdAt`, then lowest UUID; unions for labels, teammates and source references). Scalar metadata uses the container's automatic last-writer-wins; collections are sets. The app remains fully functional offline or signed out of iCloud. Android is a someday-maybe: the pure-Swift domain/import packages and the versioned export archive are the portability seam, not a second sync implementation.

**Considered Options**

- Core Data + CloudKit — rejected: same schema limits and sync engine with more boilerplate, and no older-OS requirement.
- CKSyncEngine + GRDB/SQLiteData — rejected: deterministic `CKRecord.ID` conflict merge is attractive, but owning record mapping, sync state, account changes and conflict tests is too much for a solo personal app; kept as the escape hatch if the reconcile pass proves unreliable on device.
- Designing a cross-platform sync backend now — rejected: extra cost for an unconfirmed future Android platform.
