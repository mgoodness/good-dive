import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Effective Operator: dive override or linked Trip Operator")
struct EffectiveOperatorTests {
    @Test("the dive's own override wins over the linked Trip's Operator")
    func overrideWins() {
        let diveOperator = makeID("11")
        let tripOperator = makeID("12")
        let dive = Dive(
            id: makeID("01"),
            createdAt: referenceDate,
            tripID: makeID("02"),
            operatorOverrideID: diveOperator
        )
        let tripOperatorIDs = [dive.tripID!: tripOperator]

        #expect(EffectiveOperator.resolve(for: dive, tripOperatorIDs: tripOperatorIDs) == diveOperator)
        #expect(EffectiveOperator.isOverridden(dive))
    }

    @Test("a dive without an override inherits the linked Trip's Operator")
    func inheritsFromTrip() {
        let tripOperator = makeID("12")
        let dive = Dive(id: makeID("01"), createdAt: referenceDate, tripID: makeID("02"))

        #expect(EffectiveOperator.resolve(for: dive, tripOperatorIDs: [dive.tripID!: tripOperator]) == tripOperator)
        #expect(!EffectiveOperator.isOverridden(dive))
    }

    @Test("a dive with neither an override nor a Trip Operator has no effective Operator")
    func resolvesToNil() {
        let ungrouped = Dive(id: makeID("01"), createdAt: referenceDate)
        #expect(EffectiveOperator.resolve(for: ungrouped, tripOperatorIDs: [:]) == nil)

        let tripWithoutOperator = Dive(id: makeID("02"), createdAt: referenceDate, tripID: makeID("03"))
        #expect(EffectiveOperator.resolve(for: tripWithoutOperator, tripOperatorIDs: [:]) == nil)
    }

    @Test("unlinking a Trip drops an inherited Operator but keeps an explicit override")
    func unlinkBehaviour() {
        let tripOperator = makeID("12")
        let diveOperator = makeID("11")
        let tripID = makeID("02")
        let tripOperatorIDs = [tripID: tripOperator]

        var inheriting = Dive(id: makeID("01"), createdAt: referenceDate, tripID: tripID)
        #expect(EffectiveOperator.resolve(for: inheriting, tripOperatorIDs: tripOperatorIDs) == tripOperator)
        inheriting.tripID = nil
        #expect(EffectiveOperator.resolve(for: inheriting, tripOperatorIDs: tripOperatorIDs) == nil)

        var overridden = Dive(
            id: makeID("03"),
            createdAt: referenceDate,
            tripID: tripID,
            operatorOverrideID: diveOperator
        )
        overridden.tripID = nil
        #expect(EffectiveOperator.resolve(for: overridden, tripOperatorIDs: tripOperatorIDs) == diveOperator)
    }

    @Test("changing a Trip's Operator changes every inheriting dive's effective Operator live")
    func tripChangePropagates() {
        let tripID = makeID("02")
        var tripOperatorIDs = [tripID: makeID("12")]
        let inheriting = Dive(id: makeID("01"), createdAt: referenceDate, tripID: tripID)
        let overridden = Dive(
            id: makeID("03"),
            createdAt: referenceDate,
            tripID: tripID,
            operatorOverrideID: makeID("11")
        )

        #expect(EffectiveOperator.resolve(for: inheriting, tripOperatorIDs: tripOperatorIDs) == makeID("12"))
        #expect(EffectiveOperator.resolve(for: overridden, tripOperatorIDs: tripOperatorIDs) == makeID("11"))

        tripOperatorIDs[tripID] = makeID("13")
        #expect(EffectiveOperator.resolve(for: inheriting, tripOperatorIDs: tripOperatorIDs) == makeID("13"))
        #expect(EffectiveOperator.resolve(for: overridden, tripOperatorIDs: tripOperatorIDs) == makeID("11"))

        tripOperatorIDs[tripID] = nil
        #expect(EffectiveOperator.resolve(for: inheriting, tripOperatorIDs: tripOperatorIDs) == nil)
        #expect(EffectiveOperator.resolve(for: overridden, tripOperatorIDs: tripOperatorIDs) == makeID("11"))
    }

    @Test("the shared Trip→Operator map keeps only Trips that reference an Operator")
    func tripOperatorIDsMap() {
        let withOperator = Trip(id: makeID("02"), createdAt: referenceDate, name: "Baja", operatorID: makeID("12"))
        let withoutOperator = Trip(id: makeID("03"), createdAt: referenceDate, name: "Weekend")

        let map = EffectiveOperator.tripOperatorIDs(from: [withOperator, withoutOperator])

        #expect(map == [withOperator.id: makeID("12")])
        #expect(map[withoutOperator.id] == nil)
        #expect(EffectiveOperator.tripOperatorIDs(from: []) == [:])
    }

    @Test("the map's entries resolve a Dive's effective Operator")
    func mapResolvesDives() {
        let tripOperator = makeID("12")
        let trip = Trip(id: makeID("02"), createdAt: referenceDate, name: "Baja", operatorID: tripOperator)
        let inheriting = Dive(id: makeID("01"), createdAt: referenceDate, tripID: trip.id)

        #expect(
            EffectiveOperator.resolve(for: inheriting, tripOperatorIDs: EffectiveOperator.tripOperatorIDs(from: [trip]))
                == tripOperator
        )
    }
}
