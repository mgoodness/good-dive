import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Dive leadership and Own role")
struct DiveLeadershipTests {
    @Test("a dive starts with no leadership and no Own role, so it is an ordinary recreational dive")
    func defaults() {
        let dive = Dive(id: makeID("01"), createdAt: referenceDate)
        #expect(dive.leadership == nil)
        #expect(dive.ownRole == nil)
        #expect(DiveLeadershipRole.allCases == [.diveLeader, .instructor])
        #expect(OwnRole.allCases == [.diveLeader, .instructor, .student])
    }

    @Test("one optional relationship carries the role and the Person, so both roles cannot be set")
    func singleLeadershipRelationship() {
        let leader = makeID("02")
        let instructor = makeID("03")

        var dive = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            leadership: DiveLeadership(role: .diveLeader, personID: leader)
        )
        #expect(dive.leadership == DiveLeadership(role: .diveLeader, personID: leader))

        // Choosing the other role replaces the relationship rather than adding one.
        dive.leadership = DiveLeadership(role: .instructor, personID: instructor)
        #expect(dive.leadership == DiveLeadership(role: .instructor, personID: instructor))
        #expect(dive.leadership?.role == .instructor)

        // Clearing works.
        dive.leadership = nil
        #expect(dive.leadership == nil)
    }

    @Test("leadership and Own role survive the in-memory store and JSON")
    func roundTrip() async throws {
        let store = InMemoryGoodDiveStore()
        let leadership = DiveLeadership(role: .instructor, personID: makeID("12"))
        let diveID = makeID("11")
        try await store.saveDive(
            Dive(
                id: diveID,
                createdAt: referenceDate,
                startDateTime: LocalDateTime(storedWallClock: referenceDate),
                leadership: leadership,
                ownRole: .student
            ))

        let stored = try await store.dive(id: diveID)
        #expect(stored?.leadership == leadership)
        #expect(stored?.ownRole == .student)

        let data = try JSONEncoder().encode(stored)
        let decoded = try JSONDecoder().decode(Dive.self, from: data)
        #expect(decoded == stored)

        // A dive JSON written before these fields existed decodes with both unset.
        let legacy = """
            {"id":"00000000-0000-0000-0000-000000000013","identityKind":"manual",\
            "sourceRecordIDs":[],"createdAt":0,"unitSystem":"metric",\
            "teammateIDs":[],"labelIDs":[],"conditions":{},"logbookRevision":0}
            """
        let legacyDive = try JSONDecoder().decode(Dive.self, from: Data(legacy.utf8))
        #expect(legacyDive.leadership == nil)
        #expect(legacyDive.ownRole == nil)
    }
}
