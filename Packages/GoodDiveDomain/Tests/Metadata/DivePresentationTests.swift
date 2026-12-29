import Foundation
import Testing
import GoodDiveDomain

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

private func makeID(_ suffix: String) -> UUID {
    UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
}

@Suite("Dive display name, list row and detail grouping")
struct DivePresentationTests {
    @Test("display name prefers name, then site, then Dive #N, then date")
    func displayNameFallbackChain() {
        let site = "Monterey Breakwater"
        let base = Dive(
            id: makeID("01"), createdAt: referenceDate, startDateTime: LocalDateTime(storedWallClock: referenceDate))

        var dive = base
        dive.name = "  Morning wall  "
        dive.diveSiteID = makeID("02")
        dive.diveNumber = 12
        var resolved = DiveDisplayNameResolver.resolve(for: dive, siteName: site, dateFormatter: .utcTesting)
        #expect(resolved == DiveDisplayName(value: "Morning wall", source: .name))

        dive.name = "   "
        resolved = DiveDisplayNameResolver.resolve(for: dive, siteName: site, dateFormatter: .utcTesting)
        #expect(resolved == DiveDisplayName(value: "Monterey Breakwater", source: .diveSite))

        resolved = DiveDisplayNameResolver.resolve(for: dive, siteName: "  ", dateFormatter: .utcTesting)
        #expect(resolved == DiveDisplayName(value: "Dive #12", source: .diveNumber))

        dive.diveNumber = nil
        resolved = DiveDisplayNameResolver.resolve(for: dive, siteName: nil, dateFormatter: .utcTesting)
        #expect(resolved == DiveDisplayName(value: "2027-01-15", source: .date))

        dive.startDateTime = nil
        resolved = DiveDisplayNameResolver.resolve(for: dive, siteName: nil, dateFormatter: .utcTesting)
        #expect(resolved == DiveDisplayName(value: "Dive", source: .placeholder))
    }

    @Test("an empty dive still displays from its imported start date")
    func emptyDiveDisplaysFromImportedData() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let dive = Dive(
            id: makeID("03"), createdAt: referenceDate, startDateTime: LocalDateTime(storedWallClock: referenceDate))
        try await store.saveDive(dive)

        let display = try await service.displayName(for: dive, dateFormatter: .utcTesting)
        #expect(display == DiveDisplayName(value: "2027-01-15", source: .date))
    }

    @Test("display resolves a renamed site through the store and tolerates a missing site")
    func displayResolvesSiteThroughStore() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let site = try await service.createDiveSite(name: "Original site", id: makeID("04"), createdAt: referenceDate)
        let dive = Dive(
            id: makeID("05"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: site.id
        )
        try await store.saveDive(dive)
        _ = try await service.renameDiveSite(id: site.id, to: "Renamed site")
        let display = try await service.displayName(for: dive, dateFormatter: .utcTesting)
        #expect(display == DiveDisplayName(value: "Renamed site", source: .diveSite))

        var dangling = dive
        dangling.diveSiteID = makeID("FE")
        let missing = try await service.displayName(for: dangling, dateFormatter: .utcTesting)
        #expect(missing == DiveDisplayName(value: "2027-01-15", source: .date))
    }

    @Test("list row shows the site only when it is not already the display name")
    func listRowSiteDistinctRule() async throws {
        let store = InMemoryGoodDiveStore()
        let service = MetadataService(store: store)
        let site = try await service.createDiveSite(name: "Breakwater", id: makeID("10"), createdAt: referenceDate)

        let siteNamedDive = Dive(
            id: makeID("11"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveSiteID: site.id
        )
        let namedDive = Dive(
            id: makeID("12"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            name: "Night dive",
            diveSiteID: site.id
        )
        let noSiteDive = Dive(
            id: makeID("13"),
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            diveNumber: 7
        )

        let rowA = try await service.listRow(for: siteNamedDive, dateFormatter: .utcTesting)
        #expect(rowA.displayName == DiveDisplayName(value: "Breakwater", source: .diveSite))
        #expect(rowA.siteName == nil)

        let rowB = try await service.listRow(for: namedDive, dateFormatter: .utcTesting)
        #expect(rowB.displayName == DiveDisplayName(value: "Night dive", source: .name))
        #expect(rowB.siteName == "Breakwater")

        let rowC = try await service.listRow(for: noSiteDive, dateFormatter: .utcTesting)
        #expect(rowC.displayName == DiveDisplayName(value: "Dive #7", source: .diveNumber))
        #expect(rowC.siteName == nil)

        // A dive whose name matches the site name hides the duplicate site.
        var sameName = namedDive
        sameName.name = "Breakwater"
        let rowD = try await service.listRow(for: sameName, dateFormatter: .utcTesting)
        #expect(rowD.siteName == nil)
    }

    @Test("leadership, Own role and Operator type have stable user-facing names")
    func roleDisplayNames() {
        #expect(DiveLeadershipRole.diveLeader.displayName == "Dive leader")
        #expect(DiveLeadershipRole.instructor.displayName == "Instructor")
        #expect(OwnRole.diveLeader.displayName == "Dive leader")
        #expect(OwnRole.instructor.displayName == "Instructor")
        #expect(OwnRole.student.displayName == "Student")
        #expect(OperatorType.diveShop.displayName == "Dive shop")
        #expect(OperatorType.resort.displayName == "Resort")
        #expect(OperatorType.liveaboard.displayName == "Liveaboard")
        #expect(OperatorType.other.displayName == "Other")
        #expect(OperatorType.allCases.count == 4)
    }

    @Test("list and detail groupings follow the spec order without legacy strings")
    func listAndDetailGroupings() {
        #expect(DiveListLayout.fields == [.displayName, .dateTime, .duration, .maxDepth, .siteName])
        #expect(
            DiveDetailLayout.sections == [
                .header,
                .logbook,
                .equipmentAndWeightCheck,
                .derivedValues,
                .profile,
            ])
        #expect(DiveDetailLayout.fields(in: .header) == [.name, .site, .date, .duration, .maxDepth])
        #expect(
            DiveDetailLayout.fields(in: .logbook) == [
                .diveNumber, .teammates, .leadership, .ownRole, .conditions, .entry, .labels, .notes,
            ])
        #expect(DiveDetailLayout.fields(in: .equipmentAndWeightCheck) == [.equipmentConfiguration, .weightCheck])
        #expect(DiveDetailLayout.fields(in: .derivedValues) == [.scr, .surfaceInterval])
        #expect(DiveDetailLayout.fields(in: .profile) == [.profile])
    }
}
