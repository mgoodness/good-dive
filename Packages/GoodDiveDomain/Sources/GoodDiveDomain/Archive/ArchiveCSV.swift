import Foundation

/// Optional dives-only CSV summary (SPEC §3; ADR-0011).
///
/// Export-only convenience file: it contains visible dives and logbook fields
/// only, never recommendations, computed values, cards or diagnostics.
enum ArchiveCSV {
    static let header =
        "id,dive_number,start_time,name,site,teammates,labels,water_type,unit_system,entry,notes,"
        + "weight_carried_kg,weight_carried_ditchable_kg,weight_carried_backplate_kg,"
        + "weight_carried_trim_pockets_kg,weight_carried_note"

    /// The CSV column keeps its original `teammates` name: it lists the people
    /// linked to each dive in the Teammate role (ADR-0011 compatibility).
    static func divesSummary(
        dives: [Dive],
        sites: [DiveSite],
        people: [Person],
        labels: [Label]
    ) -> Data {
        let siteNames = Dictionary(uniqueKeysWithValues: sites.map { ($0.id, $0.name) })
        let personNames = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0.name) })
        let labelNames = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, $0.name) })

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        var lines = [header]
        for dive in dives {
            let teammateList = dive.teammateIDs
                .compactMap { personNames[$0] }
                .sorted()
                .joined(separator: "; ")
            let labelList = dive.labelIDs
                .compactMap { labelNames[$0] }
                .sorted()
                .joined(separator: "; ")
            let fields: [String] = [
                dive.id.uuidString.lowercased(),
                dive.diveNumber.map(String.init) ?? "",
                dive.startDateTime.map { formatter.string(from: $0.storedWallClock) } ?? "",
                dive.name ?? "",
                dive.diveSiteID.flatMap { siteNames[$0] } ?? "",
                teammateList,
                labelList,
                dive.waterType?.rawValue ?? "",
                dive.unitSystem.rawValue,
                dive.entry?.rawValue ?? "",
                dive.notes ?? "",
                kilograms(dive.weightCarried?.total),
                kilograms(dive.weightCarried?.distribution?.ditchable),
                kilograms(dive.weightCarried?.distribution?.backplate),
                kilograms(dive.weightCarried?.distribution?.trimPockets),
                dive.weightCarried?.note ?? "",
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    /// Canonical kilograms as a plain decimal (grams ÷ 1000); blank when absent.
    private static func kilograms(_ mass: Mass?) -> String {
        guard let mass else { return "" }
        return (Decimal(mass.grams) / 1_000).description
    }

    static func escape(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
