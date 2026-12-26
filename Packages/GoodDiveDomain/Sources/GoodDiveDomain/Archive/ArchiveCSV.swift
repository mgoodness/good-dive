import Foundation

/// Optional dives-only CSV summary (SPEC §3; ADR-0011).
///
/// Export-only convenience file: it contains visible dives and logbook fields
/// only, never recommendations, computed values, cards or diagnostics.
enum ArchiveCSV {
    static let header =
        "id,dive_number,start_time,name,site,teammates,labels,water_type,unit_system,entry,notes,"
        + "weight_carried_kg,weight_carried_ditchable_kg,weight_carried_backplate_kg,"
        + "weight_carried_trim_pockets_kg,weight_carried_ankle_other_kg,weight_carried_note"

    static func divesSummary(
        dives: [Dive],
        sites: [DiveSite],
        teammates: [Teammate],
        labels: [Label]
    ) -> Data {
        let siteNames = Dictionary(uniqueKeysWithValues: sites.map { ($0.id, $0.name) })
        let teammateNames = Dictionary(uniqueKeysWithValues: teammates.map { ($0.id, $0.name) })
        let labelNames = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, $0.name) })

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)

        var lines = [header]
        for dive in dives {
            let teammateList = dive.teammateIDs
                .compactMap { teammateNames[$0] }
                .sorted()
                .joined(separator: "; ")
            let labelList = dive.labelIDs
                .compactMap { labelNames[$0] }
                .sorted()
                .joined(separator: "; ")
            let fields: [String] = [
                dive.id.uuidString.lowercased(),
                dive.diveNumber.map(String.init) ?? "",
                dive.startTime.map { formatter.string(from: $0) } ?? "",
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
                kilograms(dive.weightCarried?.distribution?.ankleOther),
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
