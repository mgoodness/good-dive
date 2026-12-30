import Foundation

/// A reusable metadata record listed by name.
///
/// **Person**, **Operator** and **Trip** sort the same way everywhere — a
/// localized, case-insensitive name comparison with a stable id tie-break — so
/// management lists, pickers and trip editors never disagree on order.
public protocol NamedMetadataRecord: Identifiable where ID == UUID {
    /// The name the record is listed and sorted by.
    var name: String { get }
}

extension NamedMetadataRecord {
    /// List ordering shared by every reusable metadata record.
    public static func ordering(_ lhs: Self, _ rhs: Self) -> Bool {
        let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if comparison == .orderedSame {
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return comparison == .orderedAscending
    }
}
