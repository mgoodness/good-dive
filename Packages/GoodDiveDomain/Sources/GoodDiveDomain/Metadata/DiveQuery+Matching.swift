import Foundation

/// Pure matching rules for `DiveQuery`: labels match when **any** selected
/// label is present, combined with site, teammate, Dive leader, Instructor and
/// inclusive date bounds (SPEC §2.4, §7.3). The leadership filters are
/// role-sensitive, so a Person who only led a dive is not matched by the
/// Instructor filter or the Teammate filter (GLOSSARY: Dive leader,
/// Instructor, Teammate).
public extension DiveQuery {
    /// Returns whether `dive` satisfies every active filter. `isTombstoned`
    /// says whether the dive is hidden by a merge tombstone; tombstoned dives
    /// are excluded unless `includeTombstoned` is set. `computerSerials` are
    /// the serials of the dive's source records; a manual dive has none and
    /// therefore matches no computer filter. `tripOperatorIDs` maps a Trip id to
    /// its Operator so the Operator filter can match the **effective** value,
    /// including one inherited from the dive's Trip.
    func matches(
        _ dive: Dive,
        isTombstoned: Bool = false,
        computerSerials: Set<DiveComputerSerial> = [],
        tripOperatorIDs: [UUID: UUID] = [:]
    ) -> Bool {
        if !includeTombstoned, isTombstoned {
            return false
        }
        if !labelIDs.isEmpty {
            let selected = Set(labelIDs)
            guard !selected.isDisjoint(with: dive.labelIDs) else {
                return false
            }
        }
        if let diveSiteID, dive.diveSiteID != diveSiteID {
            return false
        }
        if let teammateID, !dive.teammateIDs.contains(teammateID) {
            return false
        }
        if let leaderPersonID, dive.leadership != DiveLeadership(role: .diveLeader, personID: leaderPersonID) {
            return false
        }
        if let instructorPersonID, dive.leadership != DiveLeadership(role: .instructor, personID: instructorPersonID) {
            return false
        }
        if let tripID, dive.tripID != tripID {
            return false
        }
        if let operatorID,
            EffectiveOperator.resolve(for: dive, tripOperatorIDs: tripOperatorIDs) != operatorID
        {
            return false
        }
        if let computerSerial, !computerSerials.contains(computerSerial) {
            return false
        }
        if let startDate {
            guard let diveStart = dive.startDateTime, diveStart >= startDate else {
                return false
            }
        }
        if let endDate {
            guard let diveStart = dive.startDateTime, diveStart <= endDate else {
                return false
            }
        }
        return true
    }
}

public extension Dive {
    /// Canonical serials of this dive's source records, looked up by record id;
    /// empty for a manual dive.
    func computerSerials(
        sourceRecordSerials: [UUID: DiveComputerSerial]
    ) -> Set<DiveComputerSerial> {
        Set(sourceRecordIDs.compactMap { sourceRecordSerials[$0] })
    }

    /// Serial of the first resolved source record, used for the dive's single
    /// computer label; nil for a manual dive.
    func primaryComputerSerial(
        sourceRecordSerials: [UUID: DiveComputerSerial]
    ) -> DiveComputerSerial? {
        for recordID in sourceRecordIDs {
            if let serial = sourceRecordSerials[recordID] {
                return serial
            }
        }
        return nil
    }

    /// Dives-list ordering: `startDateTime` descending (nil last), then `id`
    /// ascending (SPEC §7.3 / store contract).
    static func ordering(_ lhs: Dive, _ rhs: Dive) -> Bool {
        switch (lhs.startDateTime, rhs.startDateTime) {
        case let (left?, right?):
            if left != right {
                return left > right
            }
        case (nil, _?):
            return false
        case (_?, nil):
            return true
        case (nil, nil):
            break
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}
