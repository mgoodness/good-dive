import Foundation

/// Pure matching rules for `DiveQuery`: labels match when **any** selected
/// label is present, combined with site, teammate and inclusive date bounds
/// (SPEC §2.4, §7.3).
public extension DiveQuery {
    /// Returns whether `dive` satisfies every active filter. `isTombstoned`
    /// says whether the dive is hidden by a merge tombstone; tombstoned dives
    /// are excluded unless `includeTombstoned` is set.
    func matches(_ dive: Dive, isTombstoned: Bool = false) -> Bool {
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
