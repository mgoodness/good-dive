import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Log list query and filter combinations")
struct MetadataFilterTests {
    private func makeDives() -> (
        dives: [Dive],
        ids: (siteA: UUID, siteB: UUID, mateA: UUID, mateB: UUID, labelA: UUID, labelB: UUID, labelC: UUID)
    ) {
        let siteA = makeID("01")
        let siteB = makeID("02")
        let mateA = makeID("11")
        let mateB = makeID("12")
        let labelA = makeID("21")
        let labelB = makeID("22")
        let labelC = makeID("23")
        let dives = [
            Dive(
                id: makeID("31"),
                createdAt: referenceDate,
                startDateTime: LocalDateTime(storedWallClock: referenceDate),
                diveSiteID: siteA,
                teammateIDs: [mateA],
                labelIDs: [labelA, labelB]
            ),
            Dive(
                id: makeID("32"),
                createdAt: referenceDate,
                startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(3_600)),
                diveSiteID: siteB,
                teammateIDs: [mateB],
                labelIDs: [labelB]
            ),
            Dive(
                id: makeID("33"),
                createdAt: referenceDate,
                startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(7_200)),
                diveSiteID: siteA,
                teammateIDs: [mateA, mateB],
                labelIDs: [labelC]
            ),
        ]
        return (dives, (siteA, siteB, mateA, mateB, labelA, labelB, labelC))
    }

    @Test("label filter matches any selected label")
    func labelsAnyMatch() {
        let fixture = makeDives()
        let labelA = fixture.ids.labelA
        let labelB = fixture.ids.labelB
        let labelC = fixture.ids.labelC

        #expect(fixture.dives.filter { DiveQuery(labelIDs: [labelA]).matches($0) }.map(\.id) == [makeID("31")])
        #expect(
            fixture.dives.filter { DiveQuery(labelIDs: [labelA, labelC]).matches($0) }.map(\.id) == [
                makeID("31"), makeID("33"),
            ])
        #expect(
            fixture.dives.filter { DiveQuery(labelIDs: [labelB]).matches($0) }.map(\.id) == [
                makeID("31"), makeID("32"),
            ])
        #expect(fixture.dives.filter { DiveQuery(labelIDs: [makeID("FF")]).matches($0) }.isEmpty)
        // Empty label filter does not filter.
        #expect(DiveQuery().matches(fixture.dives[0]))
    }

    @Test("Dive leader and Instructor filters match the leadership role and stay distinct from Teammate")
    func leadershipFilters() {
        let guide = makeID("41")
        let coach = makeID("42")
        let buddy = makeID("43")

        let led = Dive(
            id: makeID("51"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            teammateIDs: [guide],
            leadership: DiveLeadership(role: .diveLeader, personID: guide)
        )
        let taught = Dive(
            id: makeID("52"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(60)),
            leadership: DiveLeadership(role: .instructor, personID: coach)
        )
        let taughtWithTeammates = Dive(
            id: makeID("53"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(120)),
            teammateIDs: [coach, guide],
            leadership: DiveLeadership(role: .instructor, personID: coach)
        )
        let dives = [led, taught, taughtWithTeammates]

        func ids(_ query: DiveQuery) -> [UUID] {
            dives.filter { query.matches($0) }.map(\.id)
        }

        #expect(ids(DiveQuery(leaderPersonID: guide)) == [led.id])
        #expect(ids(DiveQuery(instructorPersonID: coach)) == [taught.id, taughtWithTeammates.id])

        // The filters are role-sensitive: the same Person in the other role does not match.
        #expect(ids(DiveQuery(leaderPersonID: coach)).isEmpty)
        #expect(ids(DiveQuery(instructorPersonID: guide)).isEmpty)
        #expect(ids(DiveQuery(leaderPersonID: buddy)).isEmpty)

        // Teammate stays its own filter: being a Teammate does not imply leading or teaching.
        #expect(ids(DiveQuery(teammateID: guide)) == [led.id, taughtWithTeammates.id])
        #expect(ids(DiveQuery(teammateID: buddy)).isEmpty)

        // Leadership filters combine with the other filters.
        #expect(ids(DiveQuery(teammateID: guide, leaderPersonID: guide)) == [led.id])
        #expect(ids(DiveQuery(teammateID: coach, instructorPersonID: coach)) == [taughtWithTeammates.id])
        #expect(ids(DiveQuery(teammateID: buddy, leaderPersonID: guide)).isEmpty)
    }

    @Test("Operator filter matches the effective Operator, including values inherited from a Trip")
    func operatorFilterMatchesEffectiveOperator() {
        let tripID = makeID("61")
        let tripOperator = makeID("62")
        let otherOperator = makeID("63")
        let diveOperator = makeID("64")
        let tripOperatorIDs = [tripID: tripOperator]

        let inheriting = Dive(
            id: makeID("71"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: makeID("01"),
            tripID: tripID
        )
        let overridden = Dive(
            id: makeID("72"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(60)),
            diveSiteID: makeID("01"),
            tripID: tripID,
            operatorOverrideID: diveOperator
        )
        let ungrouped = Dive(
            id: makeID("73"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(120)),
            diveSiteID: makeID("01"),
            operatorOverrideID: otherOperator
        )
        let dives = [inheriting, overridden, ungrouped]

        func ids(_ query: DiveQuery) -> [UUID] {
            dives.filter { query.matches($0, tripOperatorIDs: tripOperatorIDs) }.map(\.id)
        }

        // The inherited value matches the Trip's Operator.
        #expect(ids(DiveQuery(operatorID: tripOperator)) == [inheriting.id])
        // An explicit override replaces the inherited value for filtering.
        #expect(ids(DiveQuery(operatorID: diveOperator)) == [overridden.id])
        #expect(ids(DiveQuery(operatorID: otherOperator)) == [ungrouped.id])
        #expect(ids(DiveQuery(operatorID: makeID("65"))).isEmpty)
        // An ungrouped dive with no override matches no Operator filter.
        #expect(
            DiveQuery(operatorID: tripOperator).matches(
                Dive(id: makeID("74"), createdAt: referenceDate)
            ) == false)

        // The filter combines with the existing filters.
        #expect(ids(DiveQuery(diveSiteID: makeID("01"), operatorID: tripOperator)) == [inheriting.id])
        #expect(ids(DiveQuery(diveSiteID: makeID("02"), operatorID: tripOperator)).isEmpty)
    }

    @Test("site, teammate and inclusive date filters combine with labels in any-match")
    func combinedFilters() {
        let fixture = makeDives()
        let siteA = fixture.ids.siteA
        let siteB = fixture.ids.siteB
        let mateA = fixture.ids.mateA
        let mateB = fixture.ids.mateB
        let labelA = fixture.ids.labelA
        let labelB = fixture.ids.labelB
        let labelC = fixture.ids.labelC

        func ids(_ query: DiveQuery) -> [UUID] {
            fixture.dives.filter { query.matches($0) }.map(\.id)
        }

        #expect(ids(DiveQuery(diveSiteID: siteA)) == [makeID("31"), makeID("33")])
        #expect(ids(DiveQuery(diveSiteID: siteB)) == [makeID("32")])
        #expect(ids(DiveQuery(teammateID: mateB)) == [makeID("32"), makeID("33")])
        #expect(
            ids(DiveQuery(startDate: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(3_600)))) == [
                makeID("32"), makeID("33"),
            ])
        #expect(
            ids(DiveQuery(endDate: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(3_600)))) == [
                makeID("31"), makeID("32"),
            ])
        #expect(
            ids(
                DiveQuery(
                    startDate: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(3_600)),
                    endDate: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(7_200))
                )) == [makeID("32"), makeID("33")])

        #expect(ids(DiveQuery(labelIDs: [labelA, labelB], diveSiteID: siteA)) == [makeID("31")])
        #expect(ids(DiveQuery(labelIDs: [labelB], teammateID: mateB)) == [makeID("32")])
        #expect(
            ids(
                DiveQuery(
                    labelIDs: [labelB, labelC],
                    diveSiteID: siteA,
                    teammateID: mateA,
                    startDate: LocalDateTime(storedWallClock: referenceDate),
                    endDate: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(7_200))
                )) == [makeID("31"), makeID("33")])
    }

    @Test("date bounds exclude dives with no start time")
    func dateBoundsRequireStartTime() {
        let undated = Dive(id: makeID("40"), createdAt: referenceDate)
        #expect(DiveQuery().matches(undated))
        #expect(!DiveQuery(startDate: LocalDateTime(storedWallClock: referenceDate)).matches(undated))
        #expect(!DiveQuery(endDate: LocalDateTime(storedWallClock: referenceDate)).matches(undated))
    }

    @Test("computer filter matches dives by any source serial and excludes manual dives")
    func computerFilter() {
        let serialA = DiveComputerSerial("ABC123")
        let serialB = DiveComputerSerial("ZZ999")
        let recordA = makeID("A1")
        let recordB = makeID("A2")
        let sourceRecordSerials = [recordA: serialA, recordB: serialB]
        let diveA = Dive(id: makeID("B1"), sourceRecordIDs: [recordA], createdAt: referenceDate)
        let diveB = Dive(id: makeID("B2"), sourceRecordIDs: [recordB], createdAt: referenceDate)
        let merged = Dive(
            id: makeID("B3"),
            sourceRecordIDs: [recordA, recordB],
            createdAt: referenceDate
        )
        let manual = Dive(id: makeID("B4"), createdAt: referenceDate)

        #expect(diveA.computerSerials(sourceRecordSerials: sourceRecordSerials) == [serialA])
        #expect(diveA.primaryComputerSerial(sourceRecordSerials: sourceRecordSerials) == serialA)
        #expect(
            merged.primaryComputerSerial(sourceRecordSerials: sourceRecordSerials) == serialA
        )
        #expect(manual.primaryComputerSerial(sourceRecordSerials: sourceRecordSerials) == nil)
        #expect(manual.computerSerials(sourceRecordSerials: sourceRecordSerials).isEmpty)
        #expect(
            DiveQuery(computerSerial: serialA).matches(diveA, computerSerials: [serialA])
        )
        #expect(
            !DiveQuery(computerSerial: serialA).matches(diveB, computerSerials: [serialB])
        )
        #expect(
            DiveQuery(computerSerial: serialA).matches(merged, computerSerials: [serialA, serialB])
        )
        #expect(!DiveQuery(computerSerial: serialA).matches(manual))
        #expect(DiveQuery().matches(manual))
    }

    @Test("tombstoned dives are hidden unless explicitly included")
    func tombstoneFilter() {
        let dive = Dive(
            id: makeID("50"), createdAt: referenceDate, startDateTime: LocalDateTime(storedWallClock: referenceDate))
        #expect(!DiveQuery().matches(dive, isTombstoned: true))
        #expect(DiveQuery().matches(dive, isTombstoned: false))
        #expect(DiveQuery(includeTombstoned: true).matches(dive, isTombstoned: true))
    }

    @Test("service queries combine label any-match with site, teammate and date over the store")
    func storeBackedFilterCombinations() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let site = try await service.createDiveSite(name: "Breakwater", id: makeID("60"), createdAt: referenceDate)
        let otherSite = try await service.createDiveSite(name: "Kelp bed", id: makeID("61"), createdAt: referenceDate)
        let mate = try await service.createPerson(name: "Sam", id: makeID("62"), createdAt: referenceDate)
        let deep = try await service.createLabel(name: "Deep", id: makeID("63"), createdAt: referenceDate)
        let training = try await service.createLabel(name: "Training", id: makeID("64"), createdAt: referenceDate)

        let dive1 = Dive(
            id: makeID("70"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: site.id,
            teammateIDs: [mate.id],
            labelIDs: [deep.id, training.id]
        )
        let dive2 = Dive(
            id: makeID("71"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(1_000)),
            diveSiteID: otherSite.id,
            teammateIDs: [mate.id],
            labelIDs: [training.id]
        )
        let dive3 = Dive(
            id: makeID("72"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(2_000)),
            diveSiteID: site.id,
            labelIDs: [deep.id]
        )
        try await store.saveDive(dive1)
        try await store.saveDive(dive2)
        try await store.saveDive(dive3)

        let labelMatches = try await store.dives(matching: DiveQuery(labelIDs: [deep.id, training.id]))
        #expect(labelMatches.map(\.id) == [dive3.id, dive2.id, dive1.id])

        let combined = try await store.dives(
            matching: DiveQuery(
                labelIDs: [training.id],
                diveSiteID: site.id,
                teammateID: mate.id
            ))
        #expect(combined.map(\.id) == [dive1.id])

        let dateRange = try await store.dives(
            matching: DiveQuery(
                labelIDs: [deep.id],
                diveSiteID: site.id,
                startDate: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(500)),
                endDate: LocalDateTime(storedWallClock: referenceDate.addingTimeInterval(2_500))
            ))
        #expect(dateRange.map(\.id) == [dive3.id])

        // Deleting a label removes it from dives, so filtering by it yields nothing.
        try await service.deleteLabel(id: deep.id)
        #expect(try await store.dives(matching: DiveQuery(labelIDs: [deep.id])).isEmpty)
        #expect(try await store.dives(matching: DiveQuery(labelIDs: [training.id])).map(\.id) == [dive2.id, dive1.id])
    }
}
