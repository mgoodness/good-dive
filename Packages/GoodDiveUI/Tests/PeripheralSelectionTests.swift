import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

/// Selection policy for the scan picker (#87): when a scan that collected every
/// matching peripheral connects automatically and when it asks the diver.
@Suite("Scan picker selection policy")
struct PeripheralSelectionTests {
    private let near = PeripheralDiscovery(
        identifier: "peripheral-a",
        rssi: -42,
        advertisedName: "Peregrine"
    )
    private let far = PeripheralDiscovery(
        identifier: "peripheral-b",
        rssi: -67,
        advertisedName: "Peregrine"
    )

    @Test("two matching peripherals and no preference ask the diver, nothing connects")
    func twoMatchesNoPreferenceAsks() {
        let decision = PeripheralSelection.decide(
            discoveries: [far, near],
            preferredIdentifier: nil
        )
        #expect(decision == .askUser([near, far]))
    }

    @Test("one match and no preference connects to it, as before")
    func singleMatchConnects() {
        let decision = PeripheralSelection.decide(
            discoveries: [near],
            preferredIdentifier: nil
        )
        #expect(decision == .connect(identifier: "peripheral-a"))
    }

    @Test("preferred peripheral in range among several connects to it")
    func preferredInRangeWins() {
        let decision = PeripheralSelection.decide(
            discoveries: [near, far],
            preferredIdentifier: "peripheral-b"
        )
        #expect(decision == .connect(identifier: "peripheral-b"))
    }

    @Test("preferred peripheral in range alone connects to it")
    func preferredAloneConnects() {
        let decision = PeripheralSelection.decide(
            discoveries: [far],
            preferredIdentifier: "peripheral-b"
        )
        #expect(decision == .connect(identifier: "peripheral-b"))
    }

    @Test("a single match that is not the preferred peripheral asks the diver")
    func conflictingSingleMatchAsks() {
        let decision = PeripheralSelection.decide(
            discoveries: [near],
            preferredIdentifier: "peripheral-b"
        )
        #expect(decision == .askUser([near]))
    }

    @Test("preferred peripheral out of range among several asks the diver")
    func preferredOutOfRangeAsks() {
        let decision = PeripheralSelection.decide(
            discoveries: [near, far],
            preferredIdentifier: "peripheral-c"
        )
        #expect(decision == .askUser([near, far]))
    }

    @Test("no matching peripherals reports no matches")
    func noMatches() {
        let decision = PeripheralSelection.decide(discoveries: [], preferredIdentifier: "peripheral-a")
        #expect(decision == .noMatches)
    }

    @Test("duplicate advertisements for one peripheral count once, strongest signal kept")
    func duplicateAdvertisementsDedupe() {
        let weaker = PeripheralDiscovery(
            identifier: "peripheral-a",
            rssi: -80,
            advertisedName: "Peregrine"
        )
        let decision = PeripheralSelection.decide(
            discoveries: [near, weaker],
            preferredIdentifier: nil
        )
        #expect(decision == .connect(identifier: "peripheral-a"))
        #expect(
            PeripheralSelection.offers(
                for: [near, weaker],
                serial: { _ in nil },
                name: { _ in nil }
            ).map(\.rssi) == [-42]
        )
    }

    @Test("offer labels use the known computer's name and never the advertised name")
    func offerLabelsUseRegistryNeverAdvertisedName() {
        let serial = DiveComputerSerial("AB12CD34")
        let offers = PeripheralSelection.offers(
            for: [near, far],
            serial: { $0 == "peripheral-a" ? serial : nil },
            name: { $0 == serial ? "My Peregrine TX" : nil }
        )

        #expect(offers.count == 2)
        #expect(offers[0].displayName == "My Peregrine TX")
        #expect(offers[0].signalText == "-42 dBm")
        #expect(offers[1].displayName == "Unknown computer")
        #expect(offers.allSatisfy { $0.displayName != "Peregrine" })
    }

    @Test("a known serial without a name is offered as its serial label")
    func offerLabelForUnnamedKnownComputer() {
        let serial = DiveComputerSerial("AB12CD34")
        let offers = PeripheralSelection.offers(
            for: [near],
            serial: { _ in serial },
            name: { _ in nil }
        )
        #expect(offers.first?.displayName == "Serial AB12CD34")
    }
}
