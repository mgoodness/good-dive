import Foundation
import Testing
import GoodDiveDomain

private let propagationReferenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func propagationID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Trip link propagation bumps the logbook revision")
struct MetadataPropagationTests {
    @Test("linking a Dive to a Trip bumps the revision and sets the link")
    func linkingBumpsRevision() throws {
        let tripID = propagationID("02")
        let dive = Dive(id: propagationID("01"), createdAt: propagationReferenceDate, logbookRevision: 4)

        let linked = try #require(MetadataPropagation.linkingTrip(to: tripID, in: dive))

        #expect(linked.tripID == tripID)
        #expect(linked.logbookRevision == 5)
        #expect(linked.id == dive.id)
        #expect(dive.tripID == nil)
        #expect(dive.logbookRevision == 4)
    }

    @Test("a Dive already linked to the Trip is unchanged")
    func relinkingIsANoOp() {
        let tripID = propagationID("02")
        let dive = Dive(
            id: propagationID("01"),
            createdAt: propagationReferenceDate,
            tripID: tripID,
            logbookRevision: 4
        )

        #expect(MetadataPropagation.linkingTrip(to: tripID, in: dive) == nil)
    }

    @Test("clearing the Trip and linking again are inverse transitions")
    func clearingAndLinkingAreInverse() throws {
        let tripID = propagationID("02")
        let linked = Dive(id: propagationID("01"), createdAt: propagationReferenceDate, tripID: tripID)

        let cleared = try #require(MetadataPropagation.clearingTrip(id: tripID, in: linked))
        #expect(cleared.tripID == nil)
        #expect(cleared.logbookRevision == linked.logbookRevision + 1)

        let relinked = try #require(MetadataPropagation.linkingTrip(to: tripID, in: cleared))
        #expect(relinked.tripID == tripID)
        #expect(relinked.logbookRevision == cleared.logbookRevision + 1)
    }
}
