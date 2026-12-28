import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

private func calendar(offsetHours: Int) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: offsetHours * 3_600)!
    calendar.locale = Locale(identifier: "en_US_POSIX")
    return calendar
}

/// ADR-0015: a Dive start renders identically whatever zone the device is in.
@Suite("Dive start is zone-free")
@MainActor
struct DiveStartZoneTests {
    // PNF opening timestamp reading 09:00 on 2026-01-15.
    private let pnfStart = LocalDateTime(wallClockSeconds: 1_768_467_600)

    @Test("log list and display-name fallback show 09:00 in UTC+9, UTC and UTC-5", arguments: [9, 0, -5])
    func logList(offsetHours: Int) async throws {
        let store = InMemoryGoodDiveStore()
        try await store.saveDive(Dive(id: UUID(), createdAt: diveUITestReference, startDateTime: pnfStart))
        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: calendar(offsetHours: offsetHours),
            locale: diveUITestLocale()
        )
        await model.reload()
        let row = try #require(model.state.content?.rows.first)
        #expect(row.dateTimeText == "2026-01-15 09:00")
        #expect(row.displayName == "2026-01-15")
    }

    @Test("dive detail shows 09:00 in UTC+9, UTC and UTC-5", arguments: [9, 0, -5])
    func detail(offsetHours: Int) async throws {
        let store = InMemoryGoodDiveStore()
        let dive = Dive(id: UUID(), createdAt: diveUITestReference, startDateTime: pnfStart)
        try await store.saveDive(dive)
        let model = DiveDetailViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            diveID: dive.id,
            calendar: calendar(offsetHours: offsetHours),
            locale: diveUITestLocale()
        )
        await model.reload()
        #expect(model.state.content?.dateTimeText == "2026-01-15 09:00")
    }

    @Test("a new manual dive stores the device wall clock", arguments: [9, 0, -5])
    func manualDive(offsetHours: Int) async throws {
        let store = InMemoryGoodDiveStore()
        // 2026-01-15 00:30 UTC.
        let now = Date(timeIntervalSince1970: 1_768_437_000)
        let cal = calendar(offsetHours: offsetHours)
        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: cal,
            locale: diveUITestLocale(),
            now: { now }
        )
        await model.reload()
        let id = try #require(await model.createManualDive())
        let stored = try #require(try await store.dive(id: id)?.startDateTime)
        let clock = cal.dateComponents([.hour, .minute], from: now)
        #expect(stored.components.hour == clock.hour)
        #expect(stored.components.minute == clock.minute)
    }

    @Test("date filter picks the picker's calendar day on the Dive start axis")
    func filterQuery() {
        var filter = DiveLogFilter()
        // 2026-01-15 20:00 in UTC-5 is 2026-01-16 01:00 UTC; the diver means the 15th.
        let cal = calendar(offsetHours: -5)
        let pick = cal.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 20))!
        filter.startDay = pick
        filter.endDay = pick
        let query = filter.query(calendar: cal)
        #expect(query.startDate == LocalDateTime(year: 2026, month: 1, day: 15))
        #expect(query.endDate == LocalDateTime(year: 2026, month: 1, day: 15, hour: 23, minute: 59, second: 59))
    }
}
