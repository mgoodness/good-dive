import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Trip date presentation")
struct TripDatePresentationTests {
    private let start = LocalDate(year: 2026, month: 1, day: 15)
    private let end = LocalDate(year: 2026, month: 1, day: 22)

    @Test("Both stored days render as one range")
    func range() {
        #expect(DiveDisplayFormat.tripDays(startDay: start, endDay: end) == "2026-01-15 – 2026-01-22")
    }

    @Test("A single stored day renders as an open range")
    func openRange() {
        #expect(DiveDisplayFormat.tripDays(startDay: start, endDay: nil) == "From 2026-01-15")
        #expect(DiveDisplayFormat.tripDays(startDay: nil, endDay: end) == "Until 2026-01-22")
    }

    @Test("No stored days render nothing")
    func undated() {
        #expect(DiveDisplayFormat.tripDays(startDay: nil, endDay: nil) == nil)
    }
}
