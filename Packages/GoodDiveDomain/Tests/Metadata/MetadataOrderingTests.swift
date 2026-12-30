import Foundation
import Testing
import GoodDiveDomain

private let orderingReferenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func orderingID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Reusable metadata records share one name ordering")
struct MetadataOrderingTests {
    @Test("Person, Operator and Trip sort case-insensitively by name")
    func sortsByNameCaseInsensitively() {
        let apple = Person(id: orderingID("01"), createdAt: orderingReferenceDate, name: "apple")
        let zebra = Person(id: orderingID("02"), createdAt: orderingReferenceDate, name: "Zebra")
        #expect([zebra, apple].sorted(by: Person.ordering) == [apple, zebra])

        let shop = Operator(id: orderingID("03"), createdAt: orderingReferenceDate, name: "aqua shop")
        let resort = Operator(id: orderingID("04"), createdAt: orderingReferenceDate, name: "Blue Resort")
        #expect([resort, shop].sorted(by: Operator.ordering) == [shop, resort])

        let baja = Trip(id: orderingID("05"), createdAt: orderingReferenceDate, name: "baja")
        let weekend = Trip(id: orderingID("06"), createdAt: orderingReferenceDate, name: "Weekend")
        #expect([weekend, baja].sorted(by: Trip.ordering) == [baja, weekend])
    }

    @Test("Names that differ only by case tie-break on id, not on code point")
    func breaksCaseInsensitiveTiesByID() {
        let lower = Person(id: orderingID("01"), createdAt: orderingReferenceDate, name: "alice")
        let upper = Person(id: orderingID("02"), createdAt: orderingReferenceDate, name: "Alice")

        // "Alice" < "alice" by code point, but the shared ordering treats the
        // names as equal and breaks the tie on id.
        #expect([upper, lower].sorted(by: Person.ordering) == [lower, upper])
    }
}
