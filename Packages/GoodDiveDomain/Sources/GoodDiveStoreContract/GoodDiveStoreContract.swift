import Foundation
import Testing
import GoodDiveDomain

/// Reusable contract suite for any `GoodDiveStore` implementation.
///
/// The same suite runs against the in-memory reference store on Linux and
/// macOS and against the SwiftData + CloudKit implementation on the macOS
/// runner (SPEC §7.3). Each method creates its own store through `makeStore`
/// and asserts observable behaviour through the repository protocol only.
public struct GoodDiveStoreContract<Store: GoodDiveStore>: Sendable {
    public typealias StoreFactory = @Sendable () async throws -> Store

    private let makeStore: StoreFactory

    public init(makeStore: @escaping StoreFactory) {
        self.makeStore = makeStore
    }

    // MARK: - Factories

    private static func start(_ offset: TimeInterval = 0) -> LocalDateTime {
        LocalDateTime(storedWallClock: date(offset))
    }

    private static func date(_ offset: TimeInterval = 0) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + offset)
    }

    private static func uuid(_ suffix: String) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-0000000000\(suffix)")!
    }

    private static func makeCylinder(_ name: String = "D12") -> Cylinder {
        Cylinder(
            id: uuid("10"),
            name: name,
            waterCapacity: Volume(millilitres: 12_000),
            ratedPressure: Pressure(millibars: 200_000),
            preset: .twelveLitre
        )
    }

    private static func makeCylinderSet() -> CylinderSet {
        CylinderSet(
            id: uuid("11"),
            label: "D12",
            cylinder: makeCylinder(),
            count: .doubles,
            valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
        )
    }

    private static func makeSourceRecord(
        serial: String = "00000000",
        fingerprint: UInt32 = 0x0000_0001,
        rawPNF: Data = Data([0x01, 0x02, 0x03, 0x04]),
        createdAt: Date = date()
    ) -> SourceRecord {
        SourceRecord(
            computerSerial: DiveComputerSerial(serial),
            fingerprint: PNFFingerprint(rawValue: fingerprint),
            rawPNF: rawPNF,
            createdAt: createdAt,
            startDateTime: LocalDateTime(storedWallClock: createdAt),
            modelCode: 13,
            logversion: 17,
            sampleIntervalMilliseconds: 10_000,
            deviceDuration: DeviceDuration(seconds: 1_800),
            sampleCount: 3
        )
    }

    private static func makeBundle(
        serial: String = "00000000",
        fingerprint: UInt32 = 0x0000_0001,
        createdAt: Date = date()
    ) -> SourceRecordBundle {
        let record = makeSourceRecord(serial: serial, fingerprint: fingerprint, createdAt: createdAt)
        let dive = Dive(
            id: record.id,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: createdAt,
            startDateTime: LocalDateTime(storedWallClock: createdAt),
            waterType: .salt,
            name: "Initial",
            diveNumber: 1
        )
        let chunks = [
            SampleChunk(sourceRecordID: record.id, chunkIndex: 1, payload: Data([0x02])),
            SampleChunk(sourceRecordID: record.id, chunkIndex: 0, payload: Data([0x01])),
        ]
        let transmitter = Transmitter(
            id: uuid("22"),
            serialNumber: "210634",
            tankSlot: .t1,
            createdAt: createdAt
        )
        let supply = GasSupply(
            id: uuid("20"),
            diveID: record.id,
            sourceRecordID: record.id,
            role: .primary,
            gasMix: GasMix(oxygenPercent: Decimal(32), heliumPercent: Decimal(0), preset: .nx32),
            cylinderSet: makeCylinderSet(),
            transmitterID: transmitter.id,
            createdAt: createdAt
        )
        let gap = PressureGap(
            id: uuid("21"),
            gasSupplyID: supply.id,
            sourceRecordID: record.id,
            startSampleIndex: 1,
            endSampleIndex: 2,
            reason: .aiOff
        )
        return SourceRecordBundle(
            sourceRecord: record,
            dive: dive,
            sampleChunks: chunks,
            gasSupplies: [supply],
            transmitters: [transmitter],
            pressureGaps: [gap]
        )
    }

    // MARK: - Contract tests

    /// A new store contains no entities, aliases, tombstones or settings.
    public func emptyStoreStartsEmpty() async throws {
        let store = try await makeStore()
        #expect(try await store.dives().isEmpty)
        #expect(try await store.allSourceRecords().isEmpty)
        #expect(try await store.allGasSupplies().isEmpty)
        #expect(try await store.allTransmitters().isEmpty)
        #expect(try await store.allPressureGaps().isEmpty)
        #expect(try await store.allDiveDerivations().isEmpty)
        #expect(try await store.allEquipmentConfigurations().isEmpty)
        #expect(try await store.allWeightChecks().isEmpty)
        #expect(try await store.allDiveSites().isEmpty)
        #expect(try await store.allPeople().isEmpty)
        #expect(try await store.allLabels().isEmpty)
        #expect(try await store.allOverrides().isEmpty)
        #expect(try await store.allAliases().isEmpty)
        #expect(try await store.allTombstones().isEmpty)
        #expect(try await store.allDiveComputers().isEmpty)
        #expect(try await store.settings() == nil)
        #expect(try await store.dive(id: Self.uuid("FF")) == nil)
        #expect(try await store.sourceRecord(id: Self.uuid("FF")) == nil)
        #expect(try await store.alias(sourceIdentity: Self.uuid("FF")) == nil)
        #expect(try await store.tombstone(absorbedDiveID: Self.uuid("FF")) == nil)
        #expect(try await store.diveComputer(serial: DiveComputerSerial("MISSING")) == nil)
        #expect(try await store.resolveIdentity(Self.uuid("FF")) == nil)
    }

    /// Dive CRUD, update and deterministic list ordering (newest start first,
    /// nil start last, UUID ascending as tie-break).
    public func diveCRUDAndOrdering() async throws {
        let store = try await makeStore()
        let idA = Self.uuid("A1")
        let idB = Self.uuid("B2")
        let idC = Self.uuid("C3")

        let diveA = Dive(id: idA, createdAt: Self.date(0), startDateTime: Self.start(0), name: "A")
        let diveB = Dive(id: idB, createdAt: Self.date(0), startDateTime: Self.start(60), name: "B")
        let diveC = Dive(id: idC, createdAt: Self.date(0), startDateTime: nil, name: "C")
        try await store.saveDive(diveA)
        try await store.saveDive(diveB)
        try await store.saveDive(diveC)

        #expect(try await store.dive(id: idA) == diveA)
        #expect(try await store.dives().map(\.id) == [idB, idA, idC])

        var updated = diveA
        updated.name = "A renamed"
        updated.notes = "updated"
        try await store.saveDive(updated)
        #expect(try await store.dive(id: idA) == updated)
        #expect(try await store.dives().count == 3)

        // Equal start times order by UUID ascending.
        let tieLow = Self.uuid("01")
        let tieHigh = Self.uuid("02")
        try await store.saveDive(Dive(id: tieHigh, createdAt: Self.date(0), startDateTime: Self.start(120)))
        try await store.saveDive(Dive(id: tieLow, createdAt: Self.date(0), startDateTime: Self.start(120)))
        let ordered = try await store.dives().map(\.id)
        #expect(ordered.prefix(2) == [tieLow, tieHigh])

        try await store.deleteDive(id: idA)
        #expect(try await store.dive(id: idA) == nil)
        #expect(try await store.dives().count == 4)
        // Deleting a missing dive is idempotent.
        try await store.deleteDive(id: idA)
    }

    /// Dive queries combine label any-match, site, teammate and date filters,
    /// and hide tombstoned dives unless asked.
    public func diveQueriesFilterByMetadataAndDates() async throws {
        let store = try await makeStore()
        let site1 = Self.uuid("31")
        let site2 = Self.uuid("32")
        let teammate1 = Self.uuid("41")
        let teammate2 = Self.uuid("42")
        let label1 = Self.uuid("51")
        let label2 = Self.uuid("52")
        let label3 = Self.uuid("53")

        let dive1ID = Self.uuid("61")
        let dive2ID = Self.uuid("62")
        let dive1 = Dive(
            id: dive1ID,
            createdAt: Self.date(0),
            startDateTime: Self.start(0),
            diveSiteID: site1,
            teammateIDs: [teammate1],
            labelIDs: [label1, label2]
        )
        let dive2 = Dive(
            id: dive2ID,
            createdAt: Self.date(0),
            startDateTime: Self.start(100),
            diveSiteID: site2,
            teammateIDs: [teammate2],
            labelIDs: [label2]
        )
        try await store.saveDive(dive1)
        try await store.saveDive(dive2)

        #expect(try await store.dives(matching: DiveQuery(labelIDs: [label1])).map(\.id) == [dive1ID])
        #expect(
            try await store.dives(matching: DiveQuery(labelIDs: [label1, label2])).map(\.id) == [dive2ID, dive1ID])
        #expect(try await store.dives(matching: DiveQuery(labelIDs: [label3])).isEmpty)
        #expect(try await store.dives(matching: DiveQuery(diveSiteID: site1)).map(\.id) == [dive1ID])
        #expect(try await store.dives(matching: DiveQuery(teammateID: teammate2)).map(\.id) == [dive2ID])
        #expect(try await store.dives(matching: DiveQuery(startDate: Self.start(50))).map(\.id) == [dive2ID])
        #expect(try await store.dives(matching: DiveQuery(endDate: Self.start(50))).map(\.id) == [dive1ID])
        #expect(
            try await store.dives(matching: DiveQuery(labelIDs: [label2], teammateID: teammate2)).map(\.id) == [dive2ID]
        )

        try await store.saveTombstone(
            DiveTombstone(absorbedDiveID: dive1ID, mergedIntoDiveID: dive2ID, createdAt: Self.date(200))
        )
        #expect(try await store.dives().map(\.id) == [dive2ID])
        #expect(try await store.dives(matching: DiveQuery(includeTombstoned: true)).map(\.id) == [dive2ID, dive1ID])

        // Computer filter matches dives with a source record from that serial
        // and excludes manual dives (which reference no source records).
        let recordA = Self.makeSourceRecord(serial: "ABC123", fingerprint: 0x101)
        let recordB = Self.makeSourceRecord(serial: "ZZ999", fingerprint: 0x102)
        try await store.saveSourceRecord(recordA)
        try await store.saveSourceRecord(recordB)
        let computerDiveA = Dive(
            id: Self.uuid("91"),
            identityKind: .computerSource,
            sourceRecordIDs: [recordA.id],
            createdAt: Self.date(0),
            startDateTime: Self.start(300)
        )
        let computerDiveB = Dive(
            id: Self.uuid("92"),
            identityKind: .computerSource,
            sourceRecordIDs: [recordB.id],
            createdAt: Self.date(0),
            startDateTime: Self.start(400)
        )
        try await store.saveDive(computerDiveA)
        try await store.saveDive(computerDiveB)
        #expect(
            try await store.dives(
                matching: DiveQuery(computerSerial: DiveComputerSerial("ABC123"))
            ).map(\.id) == [computerDiveA.id]
        )
        #expect(
            try await store.dives(
                matching: DiveQuery(computerSerial: DiveComputerSerial("ZZ999"))
            ).map(\.id) == [computerDiveB.id]
        )
        #expect(
            try await store.dives(
                matching: DiveQuery(computerSerial: DiveComputerSerial("MISSING"))
            ).isEmpty
        )
    }

    /// A Dive's leadership relationship (Dive leader or Instructor, never both)
    /// and its Own role persist, filter independently of Teammate, clear, and
    /// survive a re-import of their source record.
    public func diveLeadershipAndOwnRolePersist() async throws {
        let store = try await makeStore()
        let guide = Self.uuid("41")
        let coach = Self.uuid("42")
        try await store.savePerson(Person(id: guide, createdAt: Self.date(), name: "Guide"))
        try await store.savePerson(Person(id: coach, createdAt: Self.date(), name: "Coach"))

        let ledDiveID = Self.uuid("71")
        let taughtDiveID = Self.uuid("72")
        try await store.saveDive(
            Dive(
                id: ledDiveID,
                createdAt: Self.date(),
                startDateTime: Self.start(),
                teammateIDs: [guide],
                leadership: DiveLeadership(role: .diveLeader, personID: guide),
                ownRole: .diveLeader
            ))
        try await store.saveDive(
            Dive(
                id: taughtDiveID,
                createdAt: Self.date(),
                startDateTime: Self.start(100),
                leadership: DiveLeadership(role: .instructor, personID: coach),
                ownRole: .student
            ))

        #expect(try await store.dive(id: ledDiveID)?.leadership == DiveLeadership(role: .diveLeader, personID: guide))
        #expect(try await store.dive(id: ledDiveID)?.ownRole == .diveLeader)
        #expect(
            try await store.dive(id: taughtDiveID)?.leadership == DiveLeadership(role: .instructor, personID: coach))
        #expect(try await store.dive(id: taughtDiveID)?.ownRole == .student)

        // The single relationship cannot hold both roles: switching replaces it.
        var switched = try #require(try await store.dive(id: ledDiveID))
        switched.leadership = DiveLeadership(role: .instructor, personID: coach)
        switched.logbookRevision += 1
        try await store.saveDive(switched)
        #expect(try await store.dive(id: ledDiveID)?.leadership == DiveLeadership(role: .instructor, personID: coach))

        // Dive leader and Instructor filters are role-sensitive and distinct
        // from the Teammate filter.
        #expect(try await store.dives(matching: DiveQuery(leaderPersonID: guide)).isEmpty)
        #expect(
            try await store.dives(matching: DiveQuery(instructorPersonID: coach)).map(\.id) == [
                taughtDiveID, ledDiveID,
            ])
        #expect(try await store.dives(matching: DiveQuery(instructorPersonID: guide)).isEmpty)
        #expect(try await store.dives(matching: DiveQuery(leaderPersonID: coach)).isEmpty)
        #expect(try await store.dives(matching: DiveQuery(teammateID: guide)).map(\.id) == [ledDiveID])
        #expect(try await store.dives(matching: DiveQuery(teammateID: coach)).isEmpty)
        #expect(
            try await store.dives(
                matching: DiveQuery(teammateID: guide, instructorPersonID: coach)
            ).map(\.id) == [ledDiveID])

        // Clearing leadership and Own role works.
        var cleared = try #require(try await store.dive(id: ledDiveID))
        cleared.leadership = nil
        cleared.ownRole = nil
        try await store.saveDive(cleared)
        #expect(try await store.dive(id: ledDiveID)?.leadership == nil)
        #expect(try await store.dive(id: ledDiveID)?.ownRole == nil)

        // Re-import refreshes source-derived fields only, so the logbook's
        // leadership and Own role survive an upsert of the same identity.
        let bundle = Self.makeBundle(serial: "SYNC01", fingerprint: 0x201)
        _ = try await store.upsertImportedBundle(bundle)
        var imported = try #require(try await store.dive(id: bundle.dive.id))
        imported.leadership = DiveLeadership(role: .diveLeader, personID: guide)
        imported.ownRole = .instructor
        imported.logbookRevision += 1
        try await store.saveDive(imported)
        _ = try await store.upsertImportedBundle(bundle)
        #expect(
            try await store.dive(id: bundle.dive.id)?.leadership == DiveLeadership(role: .diveLeader, personID: guide))
        #expect(try await store.dive(id: bundle.dive.id)?.ownRole == .instructor)
    }

    /// A Dive's optional Operator override persists and the Operator filter
    /// matches the **effective** Operator — the override when set, otherwise the
    /// linked Trip's Operator, resolved live. Clearing the override restores the
    /// inherited value, unlinking drops the inherited value, and a re-import
    /// preserves the override.
    public func diveOperatorOverrideResolvesEffectiveOperator() async throws {
        let store = try await makeStore()
        let shop = Operator(id: Self.uuid("D1"), createdAt: Self.date(), name: "Monterey Dive Shop")
        let other = Operator(id: Self.uuid("D2"), createdAt: Self.date(), name: "Blue Water")
        try await store.saveOperator(shop)
        try await store.saveOperator(other)

        let tripID = Self.uuid("F1")
        try await store.saveTrip(
            Trip(
                id: tripID,
                createdAt: Self.date(),
                name: "Baja 2026",
                operatorID: shop.id
            ))

        let inheritingID = Self.uuid("61")
        let overriddenID = Self.uuid("62")
        let ungroupedID = Self.uuid("63")
        try await store.saveDive(
            Dive(
                id: inheritingID,
                createdAt: Self.date(),
                startDateTime: Self.start(100),
                tripID: tripID
            ))
        try await store.saveDive(
            Dive(
                id: overriddenID,
                createdAt: Self.date(),
                startDateTime: Self.start(200),
                tripID: tripID,
                operatorOverrideID: other.id
            ))
        try await store.saveDive(
            Dive(
                id: ungroupedID,
                createdAt: Self.date(),
                startDateTime: Self.start(300),
                operatorOverrideID: other.id
            ))

        // The override persists; the inherited value is never copied onto a dive.
        #expect(try await store.dive(id: overriddenID)?.operatorOverrideID == other.id)
        #expect(try await store.dive(id: inheritingID)?.operatorOverrideID == nil)
        #expect(try await store.dive(id: inheritingID)?.tripID == tripID)

        // Filtering by Operator matches the effective value.
        #expect(try await store.dives(matching: DiveQuery(operatorID: shop.id)).map(\.id) == [inheritingID])
        #expect(
            try await store.dives(matching: DiveQuery(operatorID: other.id)).map(\.id) == [ungroupedID, overriddenID])

        // Changing the Trip's Operator moves every inheriting dive immediately.
        var trip = try #require(try await store.trip(id: tripID))
        trip.operatorID = other.id
        try await store.saveTrip(trip)
        #expect(try await store.dives(matching: DiveQuery(operatorID: shop.id)).isEmpty)
        #expect(
            try await store.dives(matching: DiveQuery(operatorID: other.id)).map(\.id) == [
                ungroupedID, overriddenID, inheritingID,
            ])
        #expect(try await store.dive(id: inheritingID)?.operatorOverrideID == nil)

        // Clearing an override restores the inherited value.
        var clearing = try #require(try await store.dive(id: overriddenID))
        clearing.operatorOverrideID = nil
        try await store.saveDive(clearing)
        #expect(try await store.dive(id: overriddenID)?.operatorOverrideID == nil)

        // Unlinking drops the inherited value while an explicit override survives.
        var unlinking = try #require(try await store.dive(id: inheritingID))
        unlinking.tripID = nil
        try await store.saveDive(unlinking)
        #expect(
            try await store.dives(matching: DiveQuery(operatorID: other.id)).map(\.id) == [ungroupedID, overriddenID])
        #expect(try await store.dives(matching: DiveQuery(tripID: tripID)).map(\.id) == [overriddenID])

        // Re-import refreshes source-derived fields only, so the override survives.
        let bundle = Self.makeBundle(serial: "OPTRIP", fingerprint: 0x211)
        _ = try await store.upsertImportedBundle(bundle)
        var imported = try #require(try await store.dive(id: bundle.dive.id))
        imported.operatorOverrideID = shop.id
        imported.tripID = tripID
        imported.logbookRevision += 1
        try await store.saveDive(imported)
        _ = try await store.upsertImportedBundle(bundle)
        #expect(try await store.dive(id: bundle.dive.id)?.operatorOverrideID == shop.id)
        #expect(try await store.dive(id: bundle.dive.id)?.tripID == tripID)
    }

    /// Transactional bundle upsert commits source record, dive, chunks, gas
    /// supplies and gaps together; re-upserting the same canonical identity
    /// refreshes source-derived data without duplicating or clobbering logbook
    /// edits or overrides.
    public func sourceRecordBundleUpsertIsIdempotentAndPreservesLogbook() async throws {
        let store = try await makeStore()
        let bundle = Self.makeBundle()

        let firstOutcome = try await store.upsertImportedBundle(bundle)
        #expect(firstOutcome == .inserted)
        let recordID = bundle.sourceRecord.id
        #expect(try await store.dive(id: recordID) == bundle.dive)
        #expect(try await store.sourceRecord(id: recordID) == bundle.sourceRecord)
        #expect(try await store.sampleChunks(sourceRecordID: recordID).map(\.chunkIndex) == [0, 1])
        #expect(try await store.gasSupplies(diveID: recordID).map(\.id) == [Self.uuid("20")])
        #expect(try await store.allTransmitters().map(\.id) == [Self.uuid("22")])
        #expect(try await store.gasSupplies(diveID: recordID).first?.transmitterID == Self.uuid("22"))
        #expect(try await store.pressureGaps(gasSupplyID: Self.uuid("20")).map(\.startSampleIndex) == [1])

        var edited = bundle.dive
        edited.name = "Edited name"
        edited.notes = "Keep me"
        edited.labelIDs = [Self.uuid("71")]
        edited.diveSiteID = Self.uuid("72")
        edited.tripID = Self.uuid("73")
        edited.logbookRevision = 2
        // Weight carried and a Water type Override are Good Dive-owned and must
        // survive re-import (SPEC §3).
        edited.weightCarried = WeightCarried(
            total: Mass(grams: 8_500),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 4_000),
                backplate: Mass(grams: 2_500),
                trimPockets: Mass(grams: 1_500)
            ),
            note: "Steel plate"
        )
        edited.waterType = .brackish
        try await store.saveDive(edited)
        try await store.saveOverride(
            Override(
                id: Self.uuid("81"),
                targetID: recordID,
                fieldKey: "startPressure",
                value: .pressure(Pressure(millibars: 200_000)),
                recordedAt: Self.date(1)
            )
        )

        var refreshedBundle = bundle
        refreshedBundle.dive.name = "Should not overwrite"
        refreshedBundle.dive.notes = nil
        refreshedBundle.dive.labelIDs = []
        refreshedBundle.dive.logbookRevision = 0
        refreshedBundle.dive.sourceRecordIDs = []
        refreshedBundle.sampleChunks = [
            SampleChunk(sourceRecordID: recordID, chunkIndex: 0, payload: Data([0xAA])),
            SampleChunk(sourceRecordID: recordID, chunkIndex: 1, payload: Data([0xBB])),
            SampleChunk(sourceRecordID: recordID, chunkIndex: 2, payload: Data([0xCC])),
        ]

        let secondOutcome = try await store.upsertImportedBundle(refreshedBundle)
        #expect(secondOutcome == .refreshed)

        let storedDive = try await store.dive(id: recordID)
        #expect(storedDive?.name == "Edited name")
        #expect(storedDive?.notes == "Keep me")
        #expect(storedDive?.labelIDs == [Self.uuid("71")])
        #expect(storedDive?.diveSiteID == Self.uuid("72"))
        #expect(storedDive?.tripID == Self.uuid("73"))
        #expect(storedDive?.logbookRevision == 2)
        #expect(storedDive?.weightCarried == edited.weightCarried)
        #expect(storedDive?.waterType == .brackish)
        #expect(storedDive?.sourceRecordIDs == [recordID])
        #expect(try await store.dives().count == 1)
        #expect(try await store.allSourceRecords().count == 1)
        #expect(try await store.sampleChunks(sourceRecordID: recordID).map(\.chunkIndex) == [0, 1, 2])
        #expect(try await store.sampleChunks(sourceRecordID: recordID).first?.payload == Data([0xAA]))
        #expect(try await store.overrides(targetID: recordID).count == 1)
    }

    /// Re-import follows the computer only while the Dive start is still the
    /// previously imported value; a corrected start is kept (ADR-0015).
    public func reimportKeepsCorrectedDiveStart() async throws {
        let store = try await makeStore()
        let bundle = Self.makeBundle()
        let recordID = bundle.sourceRecord.id
        _ = try await store.upsertImportedBundle(bundle)

        // Unedited: a refreshed record start is followed.
        var moved = bundle
        let movedStart = Self.start(3_600)
        moved.sourceRecord.startDateTime = movedStart
        moved.dive.startDateTime = movedStart
        _ = try await store.upsertImportedBundle(moved)
        #expect(try await store.dive(id: recordID)?.startDateTime == movedStart)

        // Corrected: the correction survives a further re-import.
        var corrected = try #require(try await store.dive(id: recordID))
        let correctedStart = Self.start(7_200)
        corrected.startDateTime = correctedStart
        try await store.saveDive(corrected)
        var again = bundle
        again.sourceRecord.startDateTime = Self.start(10_800)
        again.dive.startDateTime = Self.start(10_800)
        _ = try await store.upsertImportedBundle(again)
        #expect(try await store.dive(id: recordID)?.startDateTime == correctedStart)

        // Reverting to the imported value tracks the computer again.
        var reverted = try #require(try await store.dive(id: recordID))
        reverted.startDateTime = Self.start(10_800)
        try await store.saveDive(reverted)
        var last = bundle
        last.sourceRecord.startDateTime = Self.start(14_400)
        last.dive.startDateTime = Self.start(14_400)
        _ = try await store.upsertImportedBundle(last)
        #expect(try await store.dive(id: recordID)?.startDateTime == Self.start(14_400))
    }

    /// An invalid bundle throws before writing anything, leaving the store
    /// unchanged (per-dive atomic commit).
    public func sourceRecordBundleCommitsAtomicallyAndRejectsInvalidChunks() async throws {
        let store = try await makeStore()
        var bundle = Self.makeBundle(fingerprint: 0x0000_0002)
        let wrongSourceID = Self.uuid("99")
        bundle.sampleChunks = [
            SampleChunk(sourceRecordID: wrongSourceID, chunkIndex: 0, payload: Data([0x01]))
        ]

        await #expect(throws: GoodDiveStoreError.self) {
            _ = try await store.upsertImportedBundle(bundle)
        }

        #expect(try await store.allDives().isEmpty)
        #expect(try await store.allSourceRecords().isEmpty)
        #expect(try await store.allGasSupplies().isEmpty)
        #expect(try await store.allPressureGaps().isEmpty)
        #expect(try await store.sampleChunks(sourceRecordID: bundle.sourceRecord.id).isEmpty)
    }

    /// Alias records resolve absorbed/split source identities to derived
    /// dives; re-importing an aliased identity refreshes sources but does not
    /// recreate the original dive. Tombstones hide absorbed dives.
    public func aliasResolutionAndTombstoneVisibility() async throws {
        let store = try await makeStore()
        let bundle = Self.makeBundle(fingerprint: 0x0000_0003)
        let sourceID = bundle.sourceRecord.id
        let primaryID = Self.uuid("D1")
        let primary = Dive(id: primaryID, createdAt: Self.date(0), startDateTime: Self.start(0), name: "Primary")
        try await store.saveDive(primary)

        let alias = IdentityAlias(
            sourceIdentity: sourceID,
            resolvedDiveIDs: [primaryID],
            kind: .mergedIntoPrimary,
            createdAt: Self.date(1)
        )
        try await store.saveAlias(alias)
        #expect(try await store.alias(sourceIdentity: sourceID) == alias)
        #expect(try await store.resolveIdentity(sourceID)?.diveIDs == [primaryID])
        #expect(try await store.resolveIdentity(sourceID)?.aliasKind == .mergedIntoPrimary)
        #expect(try await store.resolveIdentity(primaryID)?.diveIDs == [primaryID])

        let outcome = try await store.upsertImportedBundle(bundle)
        #expect(outcome == .resolvedToAlias([primaryID]))
        #expect(try await store.dive(id: sourceID) == nil)
        #expect(try await store.sourceRecord(id: sourceID) != nil)
        #expect(try await store.sampleChunks(sourceRecordID: sourceID).count == 2)
        #expect(try await store.dive(id: primaryID) == primary)

        // Split alias maps one source identity to both halves.
        let splitTarget = Self.uuid("D2")
        let splitAlias = IdentityAlias(
            sourceIdentity: primaryID,
            resolvedDiveIDs: [primaryID, splitTarget],
            kind: .split,
            createdAt: Self.date(2)
        )
        try await store.saveAlias(splitAlias)
        #expect(try await store.resolveIdentity(primaryID)?.diveIDs == [primaryID, splitTarget])
        #expect(try await store.resolveIdentity(primaryID)?.aliasKind == .split)
        try await store.deleteAlias(sourceIdentity: primaryID)
        #expect(try await store.alias(sourceIdentity: primaryID) == nil)

        // Tombstone hides an absorbed dive and resolves to the merged dive.
        let absorbedID = Self.uuid("D3")
        let absorbed = Dive(id: absorbedID, createdAt: Self.date(0), startDateTime: Self.start(-100))
        try await store.saveDive(absorbed)
        let tombstone = DiveTombstone(
            absorbedDiveID: absorbedID,
            mergedIntoDiveID: primaryID,
            createdAt: Self.date(3)
        )
        try await store.saveTombstone(tombstone)
        #expect(try await store.tombstone(absorbedDiveID: absorbedID) == tombstone)
        let resolved = try await store.resolveIdentity(absorbedID)
        #expect(resolved?.diveIDs == [primaryID])
        #expect(resolved?.isTombstoned == true)
        #expect(try await store.dives().map(\.id) == [primaryID])
        #expect(
            try await store.dives(matching: DiveQuery(includeTombstoned: true)).map(\.id) == [primaryID, absorbedID])
        try await store.deleteTombstone(absorbedDiveID: absorbedID)
        #expect(try await store.tombstone(absorbedDiveID: absorbedID) == nil)
        #expect(try await store.dives().map(\.id) == [primaryID, absorbedID])
    }

    /// Gas supplies, transmitters and pressure gaps round-trip with child
    /// lookups and ordered pressure-gap queries.
    public func gasDataCRUDAndChildQueries() async throws {
        let store = try await makeStore()
        let transmitter = Transmitter(
            id: Self.uuid("A0"),
            serialNumber: "123456",
            tankSlot: .t1,
            createdAt: Self.date(0)
        )
        try await store.saveTransmitter(transmitter)
        #expect(try await store.transmitter(id: transmitter.id) == transmitter)
        #expect(try await store.allTransmitters() == [transmitter])

        let diveID = Self.uuid("A1")
        let supply = GasSupply(
            id: Self.uuid("A2"),
            diveID: diveID,
            sourceRecordID: nil,
            role: .primary,
            gasMix: GasMix(oxygenPercent: Decimal(21), heliumPercent: Decimal(35), preset: .normoxicTriox21_35),
            cylinderSet: Self.makeCylinderSet(),
            transmitterID: transmitter.id,
            createdAt: Self.date(0)
        )
        try await store.saveGasSupply(supply)
        #expect(try await store.gasSupply(id: supply.id) == supply)
        #expect(try await store.gasSupplies(diveID: diveID) == [supply])
        #expect(try await store.allGasSupplies() == [supply])

        let gapLate = PressureGap(
            id: Self.uuid("A3"),
            gasSupplyID: supply.id,
            startSampleIndex: 10,
            endSampleIndex: 12,
            reason: .noSignal90SecondsPlus
        )
        let gapEarly = PressureGap(
            id: Self.uuid("A4"),
            gasSupplyID: supply.id,
            startSampleIndex: 2,
            endSampleIndex: 2,
            reason: .transmitterNotPaired
        )
        try await store.savePressureGap(gapLate)
        try await store.savePressureGap(gapEarly)
        #expect(try await store.pressureGap(id: gapLate.id) == gapLate)
        #expect(try await store.pressureGaps(gasSupplyID: supply.id).map(\.id) == [gapEarly.id, gapLate.id])
        #expect(try await store.allPressureGaps().count == 2)

        try await store.deletePressureGap(id: gapEarly.id)
        #expect(try await store.pressureGap(id: gapEarly.id) == nil)
        try await store.deleteGasSupply(id: supply.id)
        #expect(try await store.gasSupply(id: supply.id) == nil)
        // Deleting a Gas supply removes its Pressure gaps so no gap points at
        // a missing supply; Transmitters are shared by serial so they stay.
        #expect(try await store.pressureGaps(gasSupplyID: supply.id).isEmpty)
        #expect(try await store.allPressureGaps().isEmpty)
        #expect(try await store.transmitter(id: transmitter.id) == transmitter)
        try await store.deleteTransmitter(id: transmitter.id)
        #expect(try await store.transmitter(id: transmitter.id) == nil)
    }

    /// A user-deleted Gas supply stays deleted when the same source identity
    /// is refreshed by re-import; source records and chunks still refresh.
    public func reimportDoesNotResurrectDeletedGasSupply() async throws {
        let store = try await makeStore()
        let bundle = Self.makeBundle(fingerprint: 0x0000_0005)
        let recordID = bundle.sourceRecord.id
        let supplyID = Self.uuid("20")

        let first = try await store.upsertImportedBundle(bundle)
        #expect(first == .inserted)
        #expect(try await store.gasSupply(id: supplyID) != nil)
        #expect(try await store.pressureGaps(gasSupplyID: supplyID).count == 1)

        try await store.deleteGasSupply(id: supplyID)
        #expect(try await store.gasSupply(id: supplyID) == nil)

        var refreshed = bundle
        refreshed.sampleChunks = [
            SampleChunk(sourceRecordID: recordID, chunkIndex: 0, payload: Data([0xEE]))
        ]
        let second = try await store.upsertImportedBundle(refreshed)
        #expect(second == .refreshed)
        #expect(try await store.gasSupply(id: supplyID) == nil)
        #expect(try await store.gasSupplies(diveID: recordID).isEmpty)
        #expect(try await store.allPressureGaps().isEmpty)
        #expect(try await store.sourceRecord(id: recordID) != nil)
        #expect(try await store.sampleChunks(sourceRecordID: recordID).map(\.payload) == [Data([0xEE])])
    }

    /// Deleting a primary Gas supply promotes the earliest remaining supply on
    /// the same dive when none other is primary; non-primary deletes leave the
    /// primary unchanged.
    public func deleteGasSupplyPromotesEarliestRemainingPrimary() async throws {
        let store = try await makeStore()
        let diveID = Self.uuid("B1")

        func supply(id: UUID, role: GasSupplyRole, createdAt: Date) -> GasSupply {
            GasSupply(
                id: id,
                diveID: diveID,
                sourceRecordID: nil,
                role: role,
                gasMix: GasMix(oxygenPercent: Decimal(21), heliumPercent: Decimal(0), preset: .air),
                cylinderSet: Self.makeCylinderSet(),
                createdAt: createdAt
            )
        }

        let earlierStage = supply(
            id: Self.uuid("B2"),
            role: .stage,
            createdAt: Self.date(0)
        )
        let primary = supply(
            id: Self.uuid("B3"),
            role: .primary,
            createdAt: Self.date(10)
        )
        let laterStage = supply(
            id: Self.uuid("B4"),
            role: .stage,
            createdAt: Self.date(20)
        )
        for item in [laterStage, primary, earlierStage] {
            try await store.saveGasSupply(item)
        }

        try await store.deleteGasSupply(id: laterStage.id)
        #expect(try await store.gasSupply(id: primary.id)?.role == .primary)
        #expect(try await store.gasSupply(id: earlierStage.id)?.role == .stage)

        try await store.deleteGasSupply(id: primary.id)
        #expect(try await store.gasSupply(id: primary.id) == nil)
        #expect(try await store.gasSupply(id: earlierStage.id)?.role == .primary)

        try await store.deleteGasSupply(id: earlierStage.id)
        #expect(try await store.gasSupplies(diveID: diveID).isEmpty)
    }

    /// Split/merge derivation records persist and delete by derived dive ID.
    public func derivationRecordsCRUD() async throws {
        let store = try await makeStore()
        let primary = Dive(id: Self.uuid("A6"), createdAt: Self.date(0), startDateTime: Self.start(0))
        let absorbed = Dive(id: Self.uuid("A7"), createdAt: Self.date(0), startDateTime: Self.start(10))
        guard let plan = DiveMetadataInheritance.planMerge(of: [primary, absorbed]) else {
            Issue.record("Expected merge metadata plan")
            return
        }
        let mergeRecord = DiveMergeRecord(
            mergedDiveID: primary.id,
            orderedSourceDives: [primary, absorbed],
            metadataPlan: plan,
            mergedRevision: 0,
            aliasSourceIdentities: [absorbed.id],
            createdAt: Self.date(20)
        )
        let record = DiveDerivationRecord(mergeRecord: mergeRecord)
        try await store.saveDiveDerivation(record)
        #expect(try await store.diveDerivation(id: record.id) == record)
        #expect(try await store.allDiveDerivations() == [record])
        try await store.deleteDiveDerivation(id: record.id)
        #expect(try await store.diveDerivation(id: record.id) == nil)
        #expect(try await store.allDiveDerivations().isEmpty)
    }

    /// Equipment configurations, weight checks and reusable metadata entities
    /// support CRUD, relationship references and linked-dive lookups.
    public func equipmentWeightChecksAndMetadataCRUD() async throws {
        let store = try await makeStore()
        let configuration = EquipmentConfiguration(
            id: Self.uuid("B0"),
            createdAt: Self.date(0),
            name: "Wetsuit single",
            cylinderSet: Self.makeCylinderSet()
        )
        try await store.saveEquipmentConfiguration(configuration)
        #expect(try await store.equipmentConfiguration(id: configuration.id) == configuration)
        #expect(try await store.allEquipmentConfigurations() == [configuration])

        var renamedConfiguration = configuration
        renamedConfiguration.name = "Wetsuit AL80"
        try await store.saveEquipmentConfiguration(renamedConfiguration)
        #expect(try await store.equipmentConfiguration(id: configuration.id)?.name == "Wetsuit AL80")

        let diveID = Self.uuid("B1")
        let check = WeightCheck(
            id: Self.uuid("B2"),
            createdAt: Self.date(0),
            dateTime: Self.date(0),
            linkedDiveID: diveID,
            notes: "Neutral",
            equipmentConfigurationID: configuration.id,
            waterType: .fresh,
            totalWeight: Mass(grams: 12_000),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 4_000),
                backplate: Mass(grams: 4_000),
                trimPockets: Mass(grams: 4_000)
            ),
            tankGasState: .reserve,
            outcome: .neutral(stopDepth: Depth(millimetres: 3_000), reserveGas: Pressure(millibars: 5_000_000))
        )
        try await store.saveWeightCheck(check)
        #expect(try await store.weightCheck(id: check.id) == check)
        #expect(try await store.weightCheck(forDiveID: diveID) == check)
        #expect(try await store.allWeightChecks() == [check])
        try await store.deleteWeightCheck(id: check.id)
        #expect(try await store.weightCheck(id: check.id) == nil)
        #expect(try await store.weightCheck(forDiveID: diveID) == nil)

        let site = DiveSite(id: Self.uuid("C0"), createdAt: Self.date(0), name: "Site", location: "Bay")
        let person = Person(id: Self.uuid("C1"), createdAt: Self.date(0), name: "Sam")
        let label = Label(id: Self.uuid("C2"), createdAt: Self.date(0), name: "Deep")
        try await store.saveDiveSite(site)
        try await store.savePerson(person)
        try await store.saveLabel(label)
        #expect(try await store.diveSite(id: site.id) == site)
        #expect(try await store.person(id: person.id) == person)
        #expect(try await store.label(id: label.id) == label)

        var renamedLabel = label
        renamedLabel.name = "Deeper"
        try await store.saveLabel(renamedLabel)
        #expect(try await store.label(id: label.id)?.name == "Deeper")

        let dive = Dive(
            id: diveID,
            createdAt: Self.date(0),
            startDateTime: Self.start(0),
            diveSiteID: site.id,
            teammateIDs: [person.id],
            labelIDs: [label.id]
        )
        try await store.saveDive(dive)
        #expect(try await store.dive(id: diveID)?.labelIDs == [label.id])
        #expect(try await store.dives(matching: DiveQuery(labelIDs: [label.id])).map(\.id) == [diveID])
        #expect(try await store.dives(matching: DiveQuery(diveSiteID: site.id)).map(\.id) == [diveID])
        #expect(try await store.dives(matching: DiveQuery(teammateID: person.id)).map(\.id) == [diveID])

        try await store.deleteDiveSite(id: site.id)
        try await store.deletePerson(id: person.id)
        try await store.deleteLabel(id: label.id)
        try await store.deleteEquipmentConfiguration(id: configuration.id)
        #expect(try await store.allDiveSites().isEmpty)
        #expect(try await store.allPeople().isEmpty)
        #expect(try await store.allLabels().isEmpty)
        #expect(try await store.allEquipmentConfigurations().isEmpty)
    }

    /// Reusable Operator records - a name plus optional type, location and
    /// notes - support CRUD through the store seam (#107).
    public func operatorRecordsCRUD() async throws {
        let store = try await makeStore()
        #expect(try await store.allOperators().isEmpty)

        let shop = Operator(
            id: Self.uuid("D1"),
            createdAt: Self.date(0),
            name: "Monterey Dive Shop",
            type: .diveShop,
            location: "Monterey, CA",
            notes: "Fills Nitrox"
        )
        let bare = Operator(id: Self.uuid("D2"), createdAt: Self.date(10), name: "Blue Water")
        try await store.saveOperator(bare)
        try await store.saveOperator(shop)

        #expect(try await store.operator(id: shop.id) == shop)
        #expect(try await store.operator(id: bare.id) == bare)
        #expect(try await store.operator(id: bare.id)?.type == nil)
        #expect(try await store.allOperators().map(\.id) == [shop.id, bare.id])

        var edited = shop
        edited.name = "Monterey Dive Company"
        edited.type = .liveaboard
        edited.location = nil
        edited.notes = nil
        try await store.saveOperator(edited)
        #expect(try await store.operator(id: shop.id) == edited)
        #expect(try await store.allOperators().map(\.name) == ["Monterey Dive Company", "Blue Water"])

        try await store.deleteOperator(id: shop.id)
        #expect(try await store.operator(id: shop.id) == nil)
        #expect(try await store.allOperators() == [bare])
    }

    /// Trips support CRUD and a Dive references at most one Trip by stable id.
    public func tripRecordsCRUD() async throws {
        let store = try await makeStore()
        #expect(try await store.allTrips().isEmpty)

        let start = LocalDate(year: 2026, month: 1, day: 15)
        let end = LocalDate(year: 2026, month: 1, day: 22)
        let trip = Trip(
            id: Self.uuid("F1"),
            createdAt: Self.date(0),
            name: "Baja 2026",
            startDay: start,
            endDay: end,
            operatorID: Self.uuid("F2"),
            location: "Sea of Cortez",
            notes: "Liveaboard week"
        )
        let bare = Trip(id: Self.uuid("F3"), createdAt: Self.date(10), name: "Weekend")
        try await store.saveTrip(bare)
        try await store.saveTrip(trip)

        #expect(try await store.trip(id: trip.id) == trip)
        #expect(try await store.trip(id: bare.id) == bare)
        #expect(try await store.trip(id: bare.id)?.startDay == nil)
        #expect(try await store.trip(id: bare.id)?.endDay == nil)
        #expect(try await store.allTrips().map(\.id) == [trip.id, bare.id])

        var edited = trip
        edited.name = "Baja 2027"
        edited.endDay = nil
        edited.operatorID = nil
        edited.location = nil
        try await store.saveTrip(edited)
        #expect(try await store.trip(id: trip.id) == edited)
        #expect(try await store.allTrips().map(\.name) == ["Baja 2027", "Weekend"])

        // A Dive holds at most one Trip and the link clears by setting it to nil.
        let diveID = Self.uuid("F4")
        var dive = Dive(id: diveID, createdAt: Self.date(0), tripID: trip.id)
        try await store.saveDive(dive)
        #expect(try await store.dive(id: diveID)?.tripID == trip.id)
        dive.tripID = bare.id
        try await store.saveDive(dive)
        #expect(try await store.dive(id: diveID)?.tripID == bare.id)
        dive.tripID = nil
        try await store.saveDive(dive)
        #expect(try await store.dive(id: diveID)?.tripID == nil)

        try await store.deleteTrip(id: trip.id)
        #expect(try await store.trip(id: trip.id) == nil)
        #expect(try await store.allTrips() == [bare])
    }

    // MARK: - Delete propagation (Person, Operator, Trip)

    /// Deleting a Person unlinks them from every Dive's Teammates, Dive leader
    /// and Instructor role and bumps each changed Dive's `logbookRevision`,
    /// while renaming keeps the references and Own role is never derived.
    public func deletingPersonUnlinksAndBumpsRevisions() async throws {
        let store = try await makeStore()
        let service = MetadataService(store: store)
        let leader = try await service.createPerson(
            name: "Guide",
            id: Self.uuid("81"),
            createdAt: Self.date()
        )
        let instructor = try await service.createPerson(
            name: "Coach",
            id: Self.uuid("82"),
            createdAt: Self.date()
        )
        let bystander = try await service.createPerson(
            name: "Buddy",
            id: Self.uuid("83"),
            createdAt: Self.date()
        )

        let ledID = Self.uuid("91")
        let taughtID = Self.uuid("92")
        let bystanderID = Self.uuid("93")
        try await store.saveDive(
            Dive(
                id: ledID,
                createdAt: Self.date(),
                startDateTime: Self.start(),
                teammateIDs: [leader.id, bystander.id],
                leadership: DiveLeadership(role: .diveLeader, personID: leader.id),
                ownRole: .student
            ))
        try await store.saveDive(
            Dive(
                id: taughtID,
                createdAt: Self.date(),
                startDateTime: Self.start(-60),
                leadership: DiveLeadership(role: .instructor, personID: instructor.id)
            ))
        try await store.saveDive(
            Dive(
                id: bystanderID,
                createdAt: Self.date(),
                startDateTime: Self.start(-120),
                teammateIDs: [leader.id]
            ))

        _ = try await service.renamePerson(id: instructor.id, to: "Coach Smith")
        #expect(
            try await store.dive(id: taughtID)?.leadership == DiveLeadership(role: .instructor, personID: instructor.id)
        )

        try await service.deletePerson(id: leader.id)
        let led = try #require(try await store.dive(id: ledID))
        #expect(try await store.person(id: leader.id) == nil)
        #expect(led.leadership == nil)
        #expect(led.teammateIDs == [bystander.id])
        #expect(led.logbookRevision == 1)
        #expect(led.ownRole == .student)
        let bystanderDive = try #require(try await store.dive(id: bystanderID))
        #expect(bystanderDive.teammateIDs.isEmpty)
        #expect(bystanderDive.logbookRevision == 1)

        #expect(try await store.dive(id: taughtID)?.logbookRevision == 0)
        try await service.deletePerson(id: instructor.id)
        #expect(try await store.dive(id: taughtID)?.leadership == nil)
        #expect(try await store.dive(id: taughtID)?.logbookRevision == 1)

        try await service.deletePerson(id: Self.uuid("FE"))
    }

    /// Deleting an Operator clears its Trip references and every Dive override
    /// that pointed at it, bumping only the dives whose override changed; a Dive
    /// that merely inherited the value keeps its own metadata and revision.
    public func deletingOperatorClearsTripAndDiveOverrides() async throws {
        let store = try await makeStore()
        let service = MetadataService(store: store)
        let drop = try await service.createOperator(
            name: "Drop",
            id: Self.uuid("A1"),
            createdAt: Self.date()
        )
        let keep = try await service.createOperator(
            name: "Keep",
            id: Self.uuid("A2"),
            createdAt: Self.date()
        )
        let linkedTrip = try await service.createTrip(
            name: "Baja",
            operatorID: drop.id,
            id: Self.uuid("A3"),
            createdAt: Self.date()
        )
        let otherTrip = try await service.createTrip(
            name: "Red Sea",
            operatorID: keep.id,
            id: Self.uuid("A4"),
            createdAt: Self.date()
        )

        let inheritingID = Self.uuid("B1")
        let overriddenID = Self.uuid("B2")
        let untouchedID = Self.uuid("B3")
        try await store.saveDive(
            Dive(
                id: inheritingID,
                createdAt: Self.date(),
                tripID: linkedTrip.id,
                logbookRevision: 3
            ))
        try await store.saveDive(
            Dive(
                id: overriddenID,
                createdAt: Self.date(),
                tripID: linkedTrip.id,
                operatorOverrideID: drop.id,
                logbookRevision: 5
            ))
        try await store.saveDive(Dive(id: untouchedID, createdAt: Self.date()))

        try await service.deleteOperator(id: drop.id)

        #expect(try await store.operator(id: drop.id) == nil)
        let renamed = try #require(try await store.trip(id: linkedTrip.id))
        #expect(renamed.operatorID == nil)
        #expect(renamed.name == "Baja")
        #expect(try await store.trip(id: otherTrip.id)?.operatorID == keep.id)

        let overridden = try #require(try await store.dive(id: overriddenID))
        #expect(overridden.operatorOverrideID == nil)
        #expect(overridden.tripID == linkedTrip.id)
        #expect(overridden.logbookRevision == 6)

        let inheriting = try #require(try await store.dive(id: inheritingID))
        #expect(inheriting.operatorOverrideID == nil)
        #expect(inheriting.tripID == linkedTrip.id)
        #expect(inheriting.logbookRevision == 3)

        #expect(try await store.dive(id: untouchedID)?.logbookRevision == 0)
    }

    /// Deleting a Trip unlinks its Dives without deleting them or touching a
    /// Dive linked to another Trip, bumping only the changed Dive's revision.
    public func deletingTripUnlinksDives() async throws {
        let store = try await makeStore()
        let service = MetadataService(store: store)
        let trip = try await service.createTrip(
            name: "Baja 2026",
            id: Self.uuid("C1"),
            createdAt: Self.date()
        )
        let other = try await service.createTrip(
            name: "Red Sea",
            id: Self.uuid("C2"),
            createdAt: Self.date()
        )

        let linkedID = Self.uuid("D1")
        let otherID = Self.uuid("D2")
        try await store.saveDive(
            Dive(
                id: linkedID,
                createdAt: Self.date(),
                tripID: trip.id,
                logbookRevision: 4
            ))
        try await store.saveDive(
            Dive(
                id: otherID,
                createdAt: Self.date(),
                tripID: other.id
            ))

        try await service.deleteTrip(id: trip.id)

        #expect(try await store.trip(id: trip.id) == nil)
        let unlinked = try #require(try await store.dive(id: linkedID))
        #expect(unlinked.tripID == nil)
        #expect(unlinked.logbookRevision == 5)
        #expect(try await store.dive(id: otherID)?.tripID == other.id)
        #expect(try await store.dive(id: otherID)?.logbookRevision == 0)
        #expect(try await store.allTrips() == [other])
    }

    /// Overrides round-trip ordered by recorded time and survive a bundle
    /// refresh of their target.
    public func overridesPersistAcrossReimport() async throws {
        let store = try await makeStore()
        let bundle = Self.makeBundle(fingerprint: 0x0000_0004)
        let targetID = bundle.sourceRecord.id
        let late = Override(
            id: Self.uuid("E2"),
            targetID: targetID,
            fieldKey: "scr",
            value: .number(Decimal(18)),
            recordedAt: Self.date(20)
        )
        let early = Override(
            id: Self.uuid("E1"),
            targetID: targetID,
            fieldKey: "startPressure",
            value: .pressure(Pressure(millibars: 200_000)),
            recordedAt: Self.date(10)
        )
        try await store.saveOverride(late)
        try await store.saveOverride(early)
        #expect(try await store.override(id: early.id) == early)
        #expect(try await store.overrides(targetID: targetID).map(\.id) == [early.id, late.id])
        #expect(try await store.allOverrides().count == 2)

        _ = try await store.upsertImportedBundle(bundle)
        #expect(try await store.overrides(targetID: targetID).map(\.id) == [early.id, late.id])

        try await store.deleteOverride(id: early.id)
        #expect(try await store.override(id: early.id) == nil)
        #expect(try await store.overrides(targetID: targetID).map(\.id) == [late.id])
    }

    /// Dive deletion removes the dive with its source record, chunks,
    /// overrides, gas supplies and gaps, keeps shared transmitters and other
    /// dives, and leaves nothing that would stop a re-import recreating it.
    public func diveDeletionAllowsReimport() async throws {
        let store = try await makeStore()
        let doomed = Self.makeBundle(fingerprint: 0x0000_0005)
        var kept = Self.makeBundle(
            fingerprint: 0x0000_0006,
            createdAt: Self.date(7_200)
        )
        // makeBundle ids its gas rows by constant; give the bystander its own.
        kept.gasSupplies = kept.gasSupplies.map {
            GasSupply(
                id: Self.uuid("30"),
                diveID: $0.diveID,
                sourceRecordID: $0.sourceRecordID,
                role: $0.role,
                gasMix: $0.gasMix,
                cylinderSet: $0.cylinderSet,
                createdAt: $0.createdAt
            )
        }
        kept.pressureGaps = []
        _ = try await store.upsertImportedBundle(doomed)
        _ = try await store.upsertImportedBundle(kept)
        let override = Override(
            id: Self.uuid("E5"),
            targetID: doomed.dive.id,
            fieldKey: "diveNumber",
            value: .number(Decimal(9)),
            recordedAt: Self.date(1)
        )
        try await store.saveOverride(override)

        try await DiveDeletionService(store: store).deleteDive(id: doomed.dive.id)

        #expect(try await store.dive(id: doomed.dive.id) == nil)
        #expect(try await store.sourceRecord(id: doomed.sourceRecord.id) == nil)
        #expect(try await store.sampleChunks(sourceRecordID: doomed.sourceRecord.id).isEmpty)
        #expect(try await store.gasSupplies(diveID: doomed.dive.id).isEmpty)
        #expect(try await store.override(id: override.id) == nil)
        #expect(try await store.transmitter(id: Self.uuid("22")) != nil)
        #expect(try await store.dive(id: kept.dive.id) != nil)
        #expect(try await store.sampleChunks(sourceRecordID: kept.sourceRecord.id).count == 2)
        #expect(try await store.gasSupplies(diveID: kept.dive.id).count == 1)

        try await DiveDeletionService(store: store).deleteDive(id: doomed.dive.id)
        #expect(try await store.upsertImportedBundle(doomed) == .inserted)
        #expect(try await store.dive(id: doomed.dive.id)?.id == doomed.dive.id)
    }

    /// Deleting a merged dive removes its derivation group, so a re-import
    /// recreates the absorbed original instead of resolving to a dive that is
    /// gone.
    public func mergedDiveDeletionRemovesGroup() async throws {
        let store = try await makeStore()
        var bundles: [SourceRecordBundle] = []
        for (index, fingerprint) in [UInt32(0x0000_0007), 0x0000_0008].enumerated() {
            var bundle = Self.makeBundle(
                fingerprint: fingerprint,
                createdAt: Self.date(TimeInterval(index * 120))
            )
            bundle.sampleChunks = try SampleSeriesCodec.encode(
                [DiveSample(timeMilliseconds: 10_000, depth: Depth(millimetres: 5_000))],
                sourceRecordID: bundle.sourceRecord.id
            )
            bundle.gasSupplies = []
            bundle.pressureGaps = []
            bundle.transmitters = []
            bundles.append(bundle)
            _ = try await store.upsertImportedBundle(bundle)
        }
        let merged = try await DiveEditingService(store: store)
            .merge(diveIDs: bundles.map(\.dive.id)).mergedDive

        try await DiveDeletionService(store: store).deleteDive(id: merged.id)

        #expect(try await store.allDives().isEmpty)
        #expect(try await store.allSourceRecords().isEmpty)
        #expect(try await store.allAliases().isEmpty)
        #expect(try await store.allTombstones().isEmpty)
        #expect(try await store.allDiveDerivations().isEmpty)
        for bundle in bundles {
            #expect(try await store.upsertImportedBundle(bundle) == .inserted)
        }
        #expect(try await store.dives().count == 2)
    }

    /// Dive computers form a registry keyed by canonical serial: connect
    /// metadata creates/refreshes an unnamed record, naming persists, and
    /// clearing the name (forgetting) keeps the record and its metadata.
    public func diveComputerRegistryPersistsNameAndMetadata() async throws {
        let store = try await makeStore()
        let serial = DiveComputerSerial(" abc123 ")
        let canonical = DiveComputerSerial("ABC123")
        #expect(try await store.allDiveComputers().isEmpty)
        #expect(try await store.diveComputer(serial: serial) == nil)

        let firstSeen = Self.date(100)
        try await store.upsertDiveComputerMetadata(
            serial: serial,
            model: "Peregrine TX",
            firmware: "V105",
            lastSeen: firstSeen
        )
        let created = try #require(try await store.diveComputer(serial: canonical))
        #expect(created.serial == canonical)
        #expect(created.name == nil)
        #expect(created.model == "Peregrine TX")
        #expect(created.firmware == "V105")
        #expect(created.lastSeen == firstSeen)
        #expect(created.id == DeterministicUUID.diveComputer(serial: canonical))

        try await store.setDiveComputerName("  Backplate baby \n", for: serial)
        let named = try #require(try await store.diveComputer(serial: canonical))
        #expect(named.name == "Backplate baby")
        #expect(named.id == created.id)

        try await store.setDiveComputerName("Backup", for: serial)
        #expect(try await store.diveComputer(serial: canonical)?.name == "Backup")

        let later = Self.date(200)
        try await store.upsertDiveComputerMetadata(
            serial: canonical,
            model: "Peregrine TX",
            firmware: "V106",
            lastSeen: later
        )
        let refreshed = try #require(try await store.diveComputer(serial: canonical))
        #expect(refreshed.name == "Backup")
        #expect(refreshed.firmware == "V106")
        #expect(refreshed.lastSeen == later)

        try await store.clearDiveComputerName(for: canonical)
        let forgotten = try #require(try await store.diveComputer(serial: canonical))
        #expect(forgotten.name == nil)
        #expect(forgotten.model == "Peregrine TX")
        #expect(forgotten.firmware == "V106")
        #expect(forgotten.lastSeen == later)
        // Whitespace names also clear rather than persisting blank text.
        try await store.setDiveComputerName("   ", for: canonical)
        #expect(try await store.diveComputer(serial: canonical)?.name == nil)

        // Naming a serial that has not connected yet creates the record.
        let spareSerial = DiveComputerSerial("ZZ999")
        try await store.setDiveComputerName("Spare", for: spareSerial)
        let spare = try #require(try await store.diveComputer(serial: spareSerial))
        #expect(spare.name == "Spare")
        #expect(spare.model == nil)
        #expect(spare.firmware == nil)
        #expect(spare.lastSeen == nil)
        #expect(
            try await store.allDiveComputers().map(\.id)
                == [forgotten.id, spare.id].sorted { $0.uuidString < $1.uuidString }
        )

        // Direct save/delete backs archive restore and replace-mode deletion.
        let direct = DiveComputer(
            serial: DiveComputerSerial("SAVED"),
            name: "Direct",
            model: "Peregrine TX",
            firmware: "V107",
            lastSeen: Self.date(300)
        )
        try await store.saveDiveComputer(direct)
        #expect(try await store.diveComputer(serial: direct.serial) == direct)
        try await store.deleteDiveComputer(serial: direct.serial)
        #expect(try await store.diveComputer(serial: direct.serial) == nil)
        // Deleting a missing computer is idempotent.
        try await store.deleteDiveComputer(serial: DiveComputerSerial("MISSING"))
    }

    /// Settings round-trip through save, update and fetch.
    public func settingsRoundTrip() async throws {
        let store = try await makeStore()
        let settings = AppSettings(
            displayUnitSystem: .imperial,
            bodyMass: UnitConversion.mass(Decimal(180), in: .pounds),
            defaultPlanningSCR: SCR(value: Decimal(string: "0.75")!, unitSystem: .imperial),
            teamSize: 3,
            defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
            hasExplicitDefaultCylinder: true,
            syncComputerClockOnImport: true
        )
        try await store.saveSettings(settings)
        #expect(try await store.settings() == settings)

        var updated = settings
        updated.displayUnitSystem = .metric
        updated.teamSize = 2
        updated.defaultCylinder = DefaultCylinder(preset: .al80, count: .single)
        updated.hasExplicitDefaultCylinder = false
        updated.syncComputerClockOnImport = false
        try await store.saveSettings(updated)
        #expect(try await store.settings() == updated)
    }
}
