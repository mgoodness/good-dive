import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@MainActor
private func loadedLogContent(_ model: DiveLogViewModel) throws -> DiveLogPresentation {
    try #require(model.state.content)
}

@Suite("Dive log view model")
@MainActor
struct DiveLogViewModelTests {
    @Test("Log rows resolve display-name fallback and hide the site when it is the display name")
    func displayNameFallback() async throws {
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(createdAt: diveUITestReference, name: "Blue Hole")
        try await store.saveDiveSite(site)

        let named = diveUITestDive(name: "Warm-up", startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 9, 0)))
        let siteDive = diveUITestDive(
            siteName: "Blue Hole",
            startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 8, 0))
        )
        var siteDiveResolved = siteDive
        siteDiveResolved.diveSiteID = site.id
        let numbered = diveUITestDive(
            diveNumber: 7,
            startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 14, 9, 0))
        )
        let dated = diveUITestDive(startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 13, 9, 0)))
        for dive in [named, siteDiveResolved, numbered, dated] {
            try await store.saveDive(dive)
        }
        let service = DiveEditingService(store: store)
        let model = DiveLogViewModel(
            store: store,
            editingService: service,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        #expect(try loadedLogContent(model).rows.count == 4)
        let namedRow = try #require(try loadedLogContent(model).rows.first { $0.diveID == named.id })
        #expect(namedRow.displayName == "Warm-up")
        #expect(namedRow.displayNameSource == .name)
        #expect(namedRow.siteName == nil)

        let siteRow = try #require(try loadedLogContent(model).rows.first { $0.diveID == siteDiveResolved.id })
        #expect(siteRow.displayName == "Blue Hole")
        #expect(siteRow.displayNameSource == .diveSite)
        #expect(siteRow.siteName == nil)

        let numberedRow = try #require(try loadedLogContent(model).rows.first { $0.diveID == numbered.id })
        #expect(numberedRow.displayName == "Dive #7")
        #expect(numberedRow.displayNameSource == .diveNumber)

        let datedRow = try #require(try loadedLogContent(model).rows.first { $0.diveID == dated.id })
        #expect(datedRow.displayName == "2026-01-13")
        #expect(datedRow.displayNameSource == .date)
    }
    @Test("Log filters combine any-match labels with site, teammate and inclusive date bounds")
    func filtersAndSummaryRows() async throws {
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(createdAt: diveUITestReference, name: "Blue Hole")
        let teammate = Person(createdAt: diveUITestReference, name: "Alex")
        let labelA = Label(createdAt: diveUITestReference, name: "Training")
        let labelB = Label(createdAt: diveUITestReference, name: "FUN")
        try await store.saveDiveSite(site)
        try await store.savePerson(teammate)
        try await store.saveLabel(labelA)
        try await store.saveLabel(labelB)

        let start1 = diveUITestDate(2026, 1, 15, 9, 0)
        var dive1 = diveUITestDive(
            startDateTime: LocalDateTime(storedWallClock: start1),
            waterType: .salt
        )
        dive1.diveSiteID = site.id
        dive1.teammateIDs = [teammate.id]
        dive1.labelIDs = [labelA.id]
        let imported1 = try diveUITestBundle(
            fingerprint: 0x1001,
            start: start1,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 20, pressure: 160),
            ],
            dive: dive1
        )
        _ = try await store.upsertImportedBundle(imported1.bundle)

        let start2 = diveUITestDate(2026, 1, 15, 10, 0)
        var dive2 = diveUITestDive(startDateTime: LocalDateTime(storedWallClock: start2), waterType: .salt)
        dive2.diveSiteID = site.id
        dive2.labelIDs = [labelB.id]
        let imported2 = try diveUITestBundle(
            fingerprint: 0x1002,
            start: start2,
            samples: [
                diveUITestSample(0, depthMetres: 5, pressure: 200),
                diveUITestSample(300, depthMetres: 10, pressure: 170),
            ],
            dive: dive2
        )
        _ = try await store.upsertImportedBundle(imported2.bundle)

        let start3 = diveUITestDate(2026, 1, 16, 9, 0)
        var dive3 = diveUITestDive(startDateTime: LocalDateTime(storedWallClock: start3))
        dive3.teammateIDs = [teammate.id]
        dive3.labelIDs = [labelA.id]
        try await store.saveDive(dive3)

        let service = DiveEditingService(store: store)
        let model = DiveLogViewModel(
            store: store,
            editingService: service,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()
        #expect(try loadedLogContent(model).rows.count == 3)
        let row1 = try #require(try loadedLogContent(model).rows.first { $0.diveID == imported1.diveID })
        #expect(row1.durationText == "10:00")
        #expect(row1.maxDepthText == "20 m")
        #expect(row1.dateTimeText == "2026-01-15 09:00")
        let row2 = try #require(try loadedLogContent(model).rows.first { $0.diveID == imported2.diveID })
        #expect(row2.durationText == "5:00")
        #expect(row2.maxDepthText == "10 m")
        #expect(row2.surfaceIntervalText == "50:00")
        #expect(row1.surfaceIntervalText == nil)

        await model.setFilter(
            DiveLogFilter(labelIDs: [labelA.id, labelB.id], diveSiteID: site.id)
        )
        #expect(Set(try loadedLogContent(model).rows.map(\.diveID)) == [imported1.diveID, imported2.diveID])

        await model.setFilter(DiveLogFilter(labelIDs: [labelA.id], diveSiteID: site.id))
        #expect(try loadedLogContent(model).rows.map(\.diveID) == [imported1.diveID])

        await model.setFilter(
            DiveLogFilter(
                teammateID: teammate.id,
                startDay: diveUITestDate(2026, 1, 15),
                endDay: diveUITestDate(2026, 1, 15)
            )
        )
        #expect(try loadedLogContent(model).rows.map(\.diveID) == [imported1.diveID])

        await model.setDateRange(from: diveUITestDate(2026, 1, 16), to: diveUITestDate(2026, 1, 16))
        #expect(try loadedLogContent(model).rows.map(\.diveID) == [dive3.id])

        await model.clearFilters()
        #expect(try loadedLogContent(model).rows.count == 3)
        #expect(try loadedLogContent(model).labels.map(\.name).sorted() == ["FUN", "Training"])
        #expect(try loadedLogContent(model).sites.map(\.name) == ["Blue Hole"])
        #expect(try loadedLogContent(model).teammates.map(\.name) == ["Alex"])
    }
    @Test("Log filters by Dive leader and Instructor separately from Teammate")
    func leadershipFilters() async throws {
        let store = InMemoryGoodDiveStore()
        let guide = Person(createdAt: diveUITestReference, name: "Guide")
        let coach = Person(createdAt: diveUITestReference, name: "Coach")
        try await store.savePerson(guide)
        try await store.savePerson(coach)

        var led = diveUITestDive(
            name: "Led",
            startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 9, 0))
        )
        led.teammateIDs = [guide.id]
        led.leadership = DiveLeadership(role: .diveLeader, personID: guide.id)
        var taught = diveUITestDive(
            name: "Taught",
            startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 10, 0))
        )
        taught.leadership = DiveLeadership(role: .instructor, personID: coach.id)
        var social = diveUITestDive(
            name: "Social",
            startDateTime: LocalDateTime(storedWallClock: diveUITestDate(2026, 1, 15, 11, 0))
        )
        social.teammateIDs = [coach.id]
        for dive in [led, taught, social] {
            try await store.saveDive(dive)
        }

        let service = DiveEditingService(store: store)
        let model = DiveLogViewModel(
            store: store,
            editingService: service,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()
        #expect(try loadedLogContent(model).rows.count == 3)
        // Both filters pick from the one shared Person list.
        #expect(try loadedLogContent(model).teammates.map(\.name) == ["Coach", "Guide"])
        #expect(!model.filter.isActive)

        func rowIDs() throws -> [UUID] {
            try loadedLogContent(model).rows.map(\.diveID)
        }

        await model.setLeader(guide.id)
        #expect(try rowIDs() == [led.id])
        #expect(model.filter.isActive)

        // Role-sensitive: coaching a dive does not make the Person its Dive leader.
        await model.setLeader(coach.id)
        #expect(try rowIDs().isEmpty)

        await model.setLeader(nil)
        #expect(try rowIDs().count == 3)

        await model.setInstructor(coach.id)
        #expect(try rowIDs() == [taught.id])

        await model.setInstructor(guide.id)
        #expect(try rowIDs().isEmpty)

        // Teammate stays its own filter: a Person can be a Teammate without leading or teaching.
        await model.setInstructor(nil)
        await model.setTeammate(coach.id)
        #expect(try rowIDs() == [social.id])

        await model.setTeammate(nil)
        await model.setTeammate(guide.id)
        #expect(try rowIDs() == [led.id])

        // The new filters combine with each other and with the existing ones.
        await model.setInstructor(coach.id)
        #expect(try rowIDs().isEmpty)
        await model.setLeader(guide.id)
        await model.setInstructor(nil)
        await model.setTeammate(guide.id)
        #expect(try rowIDs() == [led.id])

        await model.clearFilters()
        #expect(try rowIDs().count == 3)
        #expect(!model.filter.isActive)
        #expect(model.filter.leaderID == nil)
        #expect(model.filter.instructorID == nil)
    }

    @Test("The log filter maps leadership selections onto the Dive query")
    func leadershipFilterQuery() {
        let leader = UUID()
        let instructor = UUID()
        let calendar = diveUITestCalendar()

        let query = DiveLogFilter(leaderID: leader, instructorID: instructor).query(calendar: calendar)
        #expect(query.leaderPersonID == leader)
        #expect(query.instructorPersonID == instructor)
        #expect(query.teammateID == nil)

        let empty = DiveLogFilter().query(calendar: calendar)
        #expect(empty.leaderPersonID == nil)
        #expect(empty.instructorPersonID == nil)
    }

    @Test("Log list merge selection requires two dives and merges into the earliest")
    func mergeSelection() async throws {
        let store = InMemoryGoodDiveStore()
        let startA = diveUITestDate(2026, 1, 15, 9, 0)
        let startB = diveUITestDate(2026, 1, 15, 10, 0)
        var diveA = diveUITestDive(name: "First", startDateTime: LocalDateTime(storedWallClock: startA))
        let importedA = try diveUITestBundle(
            fingerprint: 0x1101,
            start: startA,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(600, depthMetres: 12, pressure: 160),
            ],
            dive: diveA
        )
        diveA = importedA.dive
        _ = try await store.upsertImportedBundle(importedA.bundle)
        var diveB = diveUITestDive(name: "Second", startDateTime: LocalDateTime(storedWallClock: startB))
        let importedB = try diveUITestBundle(
            fingerprint: 0x1102,
            start: startB,
            samples: [
                diveUITestSample(0, depthMetres: 8, pressure: 190),
                diveUITestSample(300, depthMetres: 9, pressure: 165),
            ],
            dive: diveB
        )
        diveB = importedB.dive
        _ = try await store.upsertImportedBundle(importedB.bundle)

        let service = DiveEditingService(store: store)
        let model = DiveLogViewModel(
            store: store,
            editingService: service,
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()
        model.setMergeSelectionMode(true)
        model.toggleMergeSelection(importedB.diveID)
        #expect(model.canMergeSelection == false)
        #expect(await model.mergeSelected() == nil)
        #expect(model.errorMessage != nil)

        model.setMergeSelectionMode(false)
        await model.reload()
        model.setMergeSelectionMode(true)
        model.toggleMergeSelection(importedA.diveID)
        model.toggleMergeSelection(importedB.diveID)
        #expect(model.canMergeSelection == true)
        let mergedID = await model.mergeSelected()
        #expect(mergedID == importedA.diveID)
        #expect(try await store.dives().count == 1)
        #expect(model.isSelectingForMerge == false)
        #expect(model.selectedDiveIDs.isEmpty)
        #expect(try loadedLogContent(model).rows.count == 1)
        #expect(model.statusMessage?.contains("Merged 2") == true)
    }

    @Test("Log rows show named, unnamed and manual computers and filter by computer")
    func computerNamesAndFilter() async throws {
        let store = InMemoryGoodDiveStore()
        let namedSerial = DiveComputerSerial("ABC123")
        let unnamedSerial = DiveComputerSerial("ZZ999")
        try await store.setDiveComputerName("My Peregrine TX", for: namedSerial)

        let start1 = diveUITestDate(2026, 1, 15, 9, 0)
        let namedImport = try diveUITestBundle(
            fingerprint: 0x3001,
            start: start1,
            samples: [
                diveUITestSample(0, depthMetres: 10, pressure: 200),
                diveUITestSample(300, depthMetres: 12, pressure: 170),
            ],
            serial: namedSerial
        )
        _ = try await store.upsertImportedBundle(namedImport.bundle)

        let start2 = diveUITestDate(2026, 1, 15, 10, 0)
        let unnamedImport = try diveUITestBundle(
            fingerprint: 0x3002,
            start: start2,
            samples: [
                diveUITestSample(0, depthMetres: 8, pressure: 200),
                diveUITestSample(200, depthMetres: 9, pressure: 170),
            ],
            serial: unnamedSerial
        )
        _ = try await store.upsertImportedBundle(unnamedImport.bundle)

        let start3 = diveUITestDate(2026, 1, 15, 11, 0)
        let manual = diveUITestDive(
            name: "Manual dive",
            startDateTime: LocalDateTime(storedWallClock: start3)
        )
        try await store.saveDive(manual)

        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale()
        )
        await model.reload()

        func row(_ id: UUID) throws -> DiveLogRowPresentation {
            try #require(try loadedLogContent(model).rows.first { $0.diveID == id })
        }
        #expect(try row(namedImport.diveID).computerName == "My Peregrine TX")
        #expect(try row(unnamedImport.diveID).computerName == "Serial ZZ999")
        #expect(try row(manual.id).computerName == nil)
        #expect(
            try loadedLogContent(model).computers.map(\.displayName)
                == ["My Peregrine TX", "Serial ZZ999"]
        )

        await model.setFilter(DiveLogFilter(computerSerial: namedSerial))
        #expect(try loadedLogContent(model).rows.map(\.diveID) == [namedImport.diveID])

        await model.setFilter(DiveLogFilter(computerSerial: unnamedSerial))
        #expect(try loadedLogContent(model).rows.map(\.diveID) == [unnamedImport.diveID])

        await model.setDiveComputer(namedSerial)
        #expect(try loadedLogContent(model).rows.map(\.diveID) == [namedImport.diveID])
        #expect(model.filter.isActive == true)

        await model.clearFilters()
        #expect(try loadedLogContent(model).rows.count == 3)

        // Renaming updates every dive of that serial, including one imported
        // before the registry record existed.
        let start4 = diveUITestDate(2026, 1, 15, 12, 0)
        let secondNamedImport = try diveUITestBundle(
            fingerprint: 0x3003,
            start: start4,
            samples: [diveUITestSample(0, depthMetres: 5, pressure: 200)],
            serial: namedSerial
        )
        _ = try await store.upsertImportedBundle(secondNamedImport.bundle)
        await model.reload()
        #expect(try row(secondNamedImport.diveID).computerName == "My Peregrine TX")

        try await store.setDiveComputerName("Renamed computer", for: namedSerial)
        await model.reload()
        #expect(try row(namedImport.diveID).computerName == "Renamed computer")
        #expect(try row(secondNamedImport.diveID).computerName == "Renamed computer")

        try await store.clearDiveComputerName(for: namedSerial)
        await model.reload()
        #expect(try row(namedImport.diveID).computerName == "Serial ABC123")
        #expect(try row(secondNamedImport.diveID).computerName == "Serial ABC123")
    }

    @Test("Manual dive creation saves a local-UUID manual dive and appears in the log")
    func createManualDive() async throws {
        let store = InMemoryGoodDiveStore()
        let fixedNow = diveUITestDate(2026, 2, 1, 9, 30)
        let model = DiveLogViewModel(
            store: store,
            editingService: DiveEditingService(store: store),
            calendar: diveUITestCalendar(),
            locale: diveUITestLocale(),
            now: { fixedNow }
        )
        await model.reload()
        let id = try #require(await model.createManualDive(
            name: "Pool session",
            waterType: .fresh
        ))
        let stored = try #require(try await store.dive(id: id))
        #expect(stored.identityKind == .manual)
        #expect(stored.sourceRecordIDs.isEmpty)
        #expect(stored.name == "Pool session")
        #expect(stored.startDateTime == LocalDateTime(storedWallClock: fixedNow))
        #expect(stored.waterType == .fresh)
        #expect(try loadedLogContent(model).rows.map(\.diveID) == [id])
        #expect(model.errorMessage == nil)
    }
}
