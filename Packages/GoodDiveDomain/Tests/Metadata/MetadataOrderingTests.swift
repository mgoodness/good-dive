import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Reusable metadata records share one name ordering")
struct MetadataOrderingTests {
    @Test("every reusable metadata record sorts case-insensitively by name")
    func sortsByNameCaseInsensitively() {
        let apple = Person(id: makeID("01"), createdAt: referenceDate, name: "apple")
        let zebra = Person(id: makeID("02"), createdAt: referenceDate, name: "Zebra")
        #expect([zebra, apple].sorted(by: Person.ordering) == [apple, zebra])

        let shop = Operator(id: makeID("03"), createdAt: referenceDate, name: "aqua shop")
        let resort = Operator(id: makeID("04"), createdAt: referenceDate, name: "Blue Resort")
        #expect([resort, shop].sorted(by: Operator.ordering) == [shop, resort])

        let baja = Trip(id: makeID("05"), createdAt: referenceDate, name: "baja")
        let weekend = Trip(id: makeID("06"), createdAt: referenceDate, name: "Weekend")
        #expect([weekend, baja].sorted(by: Trip.ordering) == [baja, weekend])

        let cove = DiveSite(id: makeID("07"), createdAt: referenceDate, name: "cove")
        let wall = DiveSite(id: makeID("08"), createdAt: referenceDate, name: "Wall")
        #expect([wall, cove].sorted(by: DiveSite.ordering) == [cove, wall])

        let deep = Label(id: makeID("09"), createdAt: referenceDate, name: "deep")
        let wreck = Label(id: makeID("0A"), createdAt: referenceDate, name: "Wreck")
        #expect([wreck, deep].sorted(by: Label.ordering) == [deep, wreck])
    }

    @Test("equal names tie-break on id")
    func breaksEqualNamesByID() {
        let first = Person(id: makeID("01"), createdAt: referenceDate, name: "Same Name")
        let second = Person(id: makeID("02"), createdAt: referenceDate, name: "Same Name")

        #expect([second, first].sorted(by: Person.ordering) == [first, second])
    }
}
