import Foundation

/// Pure resolution of a Dive's effective Operator (GLOSSARY: Operator; ADR-0019).
///
/// The effective Operator is the Dive's own override when set, otherwise the
/// Operator of the Trip it is linked to. It is derived on demand and never
/// copied onto the Dive, so changing a Trip's Operator updates every linked
/// Dive without an override immediately, and unlinking drops an inherited value
/// while an explicit override survives.
///
/// Every consumer — store queries, archive and UI — resolves through these
/// rules so they all agree on the inherited value, and builds the Trip→Operator
/// map with `tripOperatorIDs(from:)` rather than in its own loop.
public enum EffectiveOperator {
    /// The effective Operator id for a Dive with this override and Trip link.
    ///
    /// `tripOperatorIDs` maps a Trip id to the Operator it references; a Trip
    /// with no Operator simply has no entry.
    public static func resolve(
        overrideID: UUID?,
        tripID: UUID?,
        tripOperatorIDs: [UUID: UUID]
    ) -> UUID? {
        if let overrideID {
            return overrideID
        }
        guard let tripID else {
            return nil
        }
        return tripOperatorIDs[tripID]
    }

    /// The effective Operator id for `dive`.
    public static func resolve(for dive: Dive, tripOperatorIDs: [UUID: UUID]) -> UUID? {
        resolve(
            overrideID: dive.operatorOverrideID,
            tripID: dive.tripID,
            tripOperatorIDs: tripOperatorIDs
        )
    }

    /// Whether the Dive holds its own Operator rather than inheriting it.
    public static func isOverridden(_ dive: Dive) -> Bool {
        dive.operatorOverrideID != nil
    }

    /// The Trip→Operator map `resolve` reads, built from the loaded Trips.
    ///
    /// Every consumer builds it here, so stores and UI cannot disagree about
    /// which Operator a Trip supplies; a Trip with no Operator has no entry.
    public static func tripOperatorIDs(from trips: [Trip]) -> [UUID: UUID] {
        trips.reduce(into: [:]) { map, trip in
            if let operatorID = trip.operatorID {
                map[trip.id] = operatorID
            }
        }
    }
}
