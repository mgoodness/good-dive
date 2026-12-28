import Foundation
import Testing
import GoodDiveDomain

@Suite("Local date-time (ADR-0015)")
struct LocalDateTimeTests {
    // 2026-01-15 09:00:00 read as UTC.
    private let nineAM = LocalDateTime(year: 2026, month: 1, day: 15, hour: 9)

    @Test("components and text come from the fixed UTC calendar")
    func rendering() {
        #expect(nineAM.dateText == "2026-01-15")
        #expect(nineAM.dateTimeText == "2026-01-15 09:00")
        #expect(nineAM.components.hour == 9)
    }

    @Test("device instant converts to the wall clock in its zone")
    func fromInstant() throws {
        // 2026-01-15 00:30 UTC is 09:30 in UTC+9 and 19:30 the day before in UTC-5.
        let instant = Date(timeIntervalSince1970: 1_768_437_000)
        let plus9 = try #require(TimeZone(secondsFromGMT: 9 * 3_600))
        let minus5 = try #require(TimeZone(secondsFromGMT: -5 * 3_600))
        #expect(LocalDateTime(instant: instant, in: plus9).dateTimeText == "2026-01-15 09:30")
        #expect(LocalDateTime(instant: instant, in: minus5).dateTimeText == "2026-01-14 19:30")
    }

    @Test("ordering, arithmetic and same-day follow wall-clock seconds")
    func arithmetic() {
        let later = nineAM.addingTimeInterval(3_600)
        #expect(nineAM < later)
        #expect(later.timeIntervalSince(nineAM) == 3_600)
        #expect(nineAM.isSameDay(as: later))
        #expect(!nineAM.isSameDay(as: nineAM.addingTimeInterval(86_400)))
        #expect(nineAM.startOfDay == LocalDateTime(year: 2026, month: 1, day: 15))
    }

    @Test("Dive and SourceRecord keep the persisted startTime key; pre-change JSON decodes as imported")
    func legacyKeyDecodes() throws {
        let dive = Dive(id: UUID(), createdAt: createdAt, startDateTime: nineAM)
        let json = try JSONEncoder().encode(dive)
        let object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect(object["startTime"] != nil)
        #expect(object["startDateTime"] == nil)
        #expect(try JSONDecoder().decode(Dive.self, from: json).startDateTime == nineAM)

        var legacy = object
        legacy["startTime"] = nineAM.storedWallClock.timeIntervalSinceReferenceDate
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        #expect(try JSONDecoder().decode(Dive.self, from: legacyData).startDateTime == nineAM)
    }

    @Test("encodes as the stored Date so older archives and stores decode unchanged")
    func codableMatchesDate() throws {
        let stored = Date(timeIntervalSince1970: 1_768_467_600)
        let encoder = JSONEncoder()
        let asDate = try encoder.encode([stored])
        let asLocal = try encoder.encode([LocalDateTime(storedWallClock: stored)])
        #expect(asDate == asLocal)
        let decoded = try JSONDecoder().decode([LocalDateTime].self, from: asDate)
        #expect(decoded.first?.storedWallClock == stored)
    }

    private let createdAt = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("DiveQuery date bounds select dives by local calendar day")
    func queryByDay() {
        let morning = Dive(id: UUID(), createdAt: createdAt, startDateTime: LocalDateTime(year: 2026, month: 1, day: 15, hour: 0, minute: 5))
        let night = Dive(id: UUID(), createdAt: createdAt, startDateTime: LocalDateTime(year: 2026, month: 1, day: 15, hour: 23, minute: 55))
        let nextDay = Dive(id: UUID(), createdAt: createdAt, startDateTime: LocalDateTime(year: 2026, month: 1, day: 16))
        let query = DiveQuery(
            startDate: LocalDateTime(year: 2026, month: 1, day: 15),
            endDate: LocalDateTime(year: 2026, month: 1, day: 15, hour: 23, minute: 59, second: 59)
        )
        #expect(query.matches(morning))
        #expect(query.matches(night))
        #expect(!query.matches(nextDay))
    }

    @Test("no Dive start code path formats through the device zone")
    func noDeviceZoneInSources() throws {
        let packages = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // GoodDiveDomain
            .deletingLastPathComponent() // Packages
        let forbidden = ["TimeZone.current", "timeZone: .current", "timeZone: TimeZone = .current"]
        var offenders: [String] = []
        for package in ["GoodDiveDomain", "GoodDiveImport", "GoodDivePersistence", "GoodDiveUI"] {
            let sources = packages.appendingPathComponent(package).appendingPathComponent("Sources")
            let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
            while let url = files?.nextObject() as? URL {
                guard url.pathExtension == "swift" else { continue }
                let text = try String(contentsOf: url, encoding: .utf8)
                for term in forbidden where text.contains(term) {
                    offenders.append("\(url.lastPathComponent): \(term)")
                }
            }
        }
        #expect(offenders.isEmpty, "\(offenders)")
    }
}
