import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
    let data = try JSONEncoder().encode(value)
    return try JSONDecoder().decode(T.self, from: data)
}

@Suite("Dive logbook fields")
struct DiveLogbookFieldsTests {
    @Test("all Good Dive-owned logbook fields are optional and editable, except a site name")
    func logbookFieldsEditable() async throws {
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(id: makeID("01"), createdAt: referenceDate, name: "Breakwater")
        let teammate = Teammate(id: makeID("02"), createdAt: referenceDate, name: "Sam")
        let label = Label(id: makeID("03"), createdAt: referenceDate, name: "Training")
        try await store.saveDiveSite(site)
        try await store.saveTeammate(teammate)
        try await store.saveLabel(label)

        let diveID = makeID("04")
        var dive = Dive(id: diveID, createdAt: referenceDate, startTime: referenceDate)
        #expect(dive.name == nil)
        #expect(dive.diveNumber == nil)
        #expect(dive.notes == nil)
        #expect(dive.conditions.weather == nil)
        #expect(dive.conditions.visibility == nil)
        #expect(dive.conditions.airTemperature == nil)
        #expect(dive.entry == nil)
        #expect(dive.diveSiteID == nil)
        #expect(dive.teammateIDs.isEmpty)
        #expect(dive.labelIDs.isEmpty)
        #expect(dive.equipmentConfigurationID == nil)
        #expect(dive.weightCheckID == nil)

        let air = EnteredTemperature(value: Decimal(68), unit: .fahrenheit)
        dive.name = "Morning wall"
        dive.diveNumber = 42
        dive.notes = "Current pushed us off the wall"
        dive.conditions = DiveConditions(
            weather: "Sunny",
            visibility: "20 m",
            airTemperature: air
        )
        dive.entry = .boat
        dive.diveSiteID = site.id
        dive.teammateIDs = [teammate.id]
        dive.labelIDs = [label.id]
        dive.equipmentConfigurationID = makeID("05")
        dive.weightCheckID = makeID("06")
        try await store.saveDive(dive)

        let stored = try await store.dive(id: diveID)
        #expect(stored?.name == "Morning wall")
        #expect(stored?.diveNumber == 42)
        #expect(stored?.notes == "Current pushed us off the wall")
        #expect(stored?.conditions.weather == "Sunny")
        #expect(stored?.conditions.visibility == "20 m")
        #expect(stored?.conditions.airTemperature?.value == Decimal(68))
        #expect(stored?.conditions.airTemperature?.unit == .fahrenheit)
        #expect(stored?.conditions.airTemperature?.canonical == Temperature(centidegreesCelsius: 2_000))
        #expect(stored?.entry == .boat)
        #expect(stored?.diveSiteID == site.id)
        #expect(stored?.teammateIDs == [teammate.id])
        #expect(stored?.labelIDs == [label.id])
        #expect(stored?.equipmentConfigurationID == makeID("05"))
        #expect(stored?.weightCheckID == makeID("06"))

        // Dive number (seeded from the computer record) is editable.
        var edited = stored!
        edited.diveNumber = 43
        edited.name = nil
        try await store.saveDive(edited)
        #expect(try await store.dive(id: diveID)?.diveNumber == 43)
        #expect(try await store.dive(id: diveID)?.name == nil)
        #expect(try roundTrip(edited) == edited)
    }

    @Test("entry is a closed optional enum of Shore, Boat and Other")
    func entryEnum() throws {
        #expect(Entry.allCases == [.shore, .boat, .other])
        #expect(Entry.shore.rawValue == "shore")
        #expect(Entry.boat.rawValue == "boat")
        #expect(Entry.other.rawValue == "other")
        let dive = Dive(id: makeID("10"), createdAt: referenceDate, entry: .shore)
        #expect(dive.entry == .shore)
        #expect(try roundTrip(dive).entry == .shore)

        for entry in Entry.allCases {
            var value = dive
            value.entry = entry
            let encoded = try JSONEncoder().encode(value)
            let decoded = try JSONDecoder().decode(Dive.self, from: encoded)
            #expect(decoded.entry == entry)
        }
    }

    @Test("a dive with no metadata is still valid and displays from imported data")
    func emptyDiveValid() async throws {
        let store = InMemoryGoodDiveStore()
        let dive = Dive(id: makeID("20"), createdAt: referenceDate, startTime: referenceDate)
        try await store.saveDive(dive)
        let stored = try await store.dive(id: dive.id)
        #expect(stored == dive)
        #expect(stored?.diveSiteID == nil)
        #expect(stored?.labelIDs.isEmpty == true)
        #expect(stored?.teammateIDs.isEmpty == true)

        let display = DiveDisplayNameResolver.resolve(
            for: stored!,
            siteName: nil,
            dateFormatter: .utcTesting
        )
        #expect(display.value == "2027-01-15")
    }
}
