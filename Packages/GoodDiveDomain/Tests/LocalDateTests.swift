import Foundation
import Testing
import GoodDiveDomain

@Suite("Local date (ADR-0015)")
struct LocalDateTests {
    @Test("a local date is a calendar day with no time of day or zone")
    func calendarDay() {
        let day = LocalDate(year: 2026, month: 1, day: 15)
        #expect(day.dateText == "2026-01-15")
        // Two instants on the same UTC day are the same local date.
        let morning = Date(timeIntervalSince1970: 1_768_486_800)
        let evening = Date(timeIntervalSince1970: 1_768_501_200)
        #expect(LocalDate(storedDate: morning) == day)
        #expect(LocalDate(storedDate: evening) == day)
        // The persisted representation is UTC midnight on that day.
        #expect(day.storedDate == Date(timeIntervalSince1970: 1_768_435_200))
    }

    @Test("local dates order by calendar day")
    func ordering() {
        let fifteenth = LocalDate(year: 2026, month: 1, day: 15)
        let sixteenth = LocalDate(year: 2026, month: 1, day: 16)
        #expect(fifteenth < sixteenth)
        #expect(!(sixteenth < fifteenth))
        #expect(max(fifteenth, sixteenth) == sixteenth)
    }

    @Test("encodes as year, month and day so archives and derivation payloads keep the day")
    func codable() throws {
        let day = LocalDate(year: 2026, month: 1, day: 15)
        let data = try JSONEncoder().encode(day)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Int])
        #expect(object == ["year": 2026, "month": 1, "day": 15])
        #expect(try JSONDecoder().decode(LocalDate.self, from: data) == day)
    }
}
