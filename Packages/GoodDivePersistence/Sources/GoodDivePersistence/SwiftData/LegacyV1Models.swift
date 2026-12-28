#if canImport(SwiftData)
import Foundation
import SwiftData

// Frozen v1 models (SPEC §3; ADR-0008, ADR-0011, ADR-0019).
//
// These definitions exist only so `GoodDiveSchemaV1` and the v1 → v2 migration
// stage can still read stores written before Teammate became Person. The
// current schema (`GoodDiveSchemaV2`) and every store read/write use
// `PersonEntity`; nothing else may touch this file.
//
// This model is copied, not referenced, for a reason: SwiftData cannot rename
// an entity, so the historical name has to stay addressable for the migration
// stage while the live schema moves on.

/// A v1 store's reusable people record, still named for the Teammate role.
@Model
final class TeammateEntity {
    var id: UUID = UUID()
    var createdAt: Date = Date(timeIntervalSince1970: 0)
    var name: String = ""
    var notes: String?
    var schemaVersion: Int = 1

    init() {}
}

/// A teammate row read from a v1 store, detached from its `ModelContext` so it
/// can cross from the will-migrate to the did-migrate stage.
struct LegacyTeammateRow: Sendable {
    let id: UUID
    let createdAt: Date
    let name: String
    let notes: String?
}
#endif
