import Foundation

/// A reusable metadata record listed by name (GLOSSARY: Reusable metadata record).
///
/// **Dive site**, **Person**, **Operator**, **Trip** and **Label** sort the same
/// way everywhere — a localized, case-insensitive name comparison with a stable
/// id tie-break — so management lists, pickers and trip editors never disagree
/// on order.
public protocol ReusableMetadataRecord: Identifiable where ID == UUID {
    /// The name the record is listed and sorted by.
    var name: String { get }
}

extension ReusableMetadataRecord {
    /// List ordering shared by every reusable metadata record.
    public static func ordering(_ lhs: Self, _ rhs: Self) -> Bool {
        let comparison = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
        if comparison == .orderedSame {
            return lhs.id.uuidString < rhs.id.uuidString
        }
        return comparison == .orderedAscending
    }
}
