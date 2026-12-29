#if canImport(SwiftData)
    import Foundation
    import Testing
    import GoodDiveDomain
    @testable import GoodDivePersistence

    private let swiftDataArchiveExportDate = Date(timeIntervalSince1970: 1_800_000_000)
    private let swiftDataArchiveCreatedAt = Date(timeIntervalSince1970: 1_700_000_000)
    private let swiftDataArchiveNow = Date(timeIntervalSince1970: 1_800_000_500)

    private func swiftDataArchiveUUID(_ value: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
    }

    @Suite("Archive round-trip with SwiftData store")
    struct SwiftDataArchiveTests {
        @Test("export from SwiftData and restore into a fresh SwiftData store reproduces raw PNF and entities")
        func swiftDataRoundTrip() async throws {
            let source = try SwiftDataGoodDiveStore.inMemory()
            let rawPNF = Data([0x10, 0x20, 0x00, 0xFF, 0x80])
            let record = SourceRecord(
                computerSerial: DiveComputerSerial("SD123"),
                fingerprint: PNFFingerprint(rawValue: 0x1122_3344),
                rawPNF: rawPNF,
                createdAt: swiftDataArchiveCreatedAt,
                startDateTime: LocalDateTime(storedWallClock: swiftDataArchiveCreatedAt),
                modelCode: 13,
                logversion: 17,
                sourceUnitSystem: .imperial,
                sampleCount: 2
            )
            let chunk = SampleChunk(
                sourceRecordID: record.id,
                chunkIndex: 0,
                payload: Data([0xDE, 0xAD, 0xBE, 0xEF])
            )
            let label = Label(
                id: swiftDataArchiveUUID(1),
                createdAt: swiftDataArchiveCreatedAt,
                name: "Archive"
            )
            let operatorRecord = Operator(
                id: swiftDataArchiveUUID(3),
                createdAt: swiftDataArchiveCreatedAt,
                name: "Monterey Dive Shop",
                type: .diveShop,
                location: "Monterey, CA",
                notes: "Fills Nitrox"
            )
            let trip = Trip(
                id: swiftDataArchiveUUID(4),
                createdAt: swiftDataArchiveCreatedAt,
                name: "Baja 2026",
                startDay: LocalDate(year: 2026, month: 1, day: 15),
                endDay: LocalDate(year: 2026, month: 1, day: 22),
                operatorID: operatorRecord.id,
                location: "Sea of Cortez",
                notes: "Liveaboard week"
            )

            let dive = Dive(
                id: record.id,
                identityKind: .computerSource,
                sourceRecordIDs: [record.id],
                createdAt: swiftDataArchiveCreatedAt,
                startDateTime: LocalDateTime(storedWallClock: swiftDataArchiveCreatedAt),
                name: "SwiftData dive",
                labelIDs: [label.id],
                notes: "Restored through SwiftData",
                tripID: trip.id
            )
            let override = Override(
                id: swiftDataArchiveUUID(2),
                targetID: dive.id,
                fieldKey: "scr",
                value: .pressure(Pressure(millibars: 18_500)),
                recordedAt: swiftDataArchiveCreatedAt
            )
            let settings = AppSettings(
                displayUnitSystem: .imperial,
                bodyMass: UnitConversion.mass(Decimal(180), in: .pounds),
                teamSize: 2,
                defaultCylinder: DefaultCylinder(preset: .hp100, count: .doubles),
                hasExplicitDefaultCylinder: true
            )

            try await source.saveSourceRecord(record)
            try await source.saveSampleChunk(chunk)
            try await source.saveLabel(label)
            try await source.saveOperator(operatorRecord)
            try await source.saveTrip(trip)
            try await source.saveDive(dive)
            try await source.saveOverride(override)
            try await source.saveSettings(settings)

            let data = try await ArchiveExporter().export(
                from: source,
                exportedAt: swiftDataArchiveExportDate,
                appVersion: "1.0.0"
            )
            let target = try SwiftDataGoodDiveStore.inMemory()
            let outcome = try await ArchiveRestorer().restore(
                data,
                into: target,
                options: ArchiveRestoreOptions(mode: .merge, now: swiftDataArchiveNow)
            )
            guard case .restored(let report) = outcome else {
                Issue.record("Expected SwiftData restore to complete")
                return
            }
            #expect(report.deleted.isEmpty)
            #expect(try await target.allSourceRecords() == [record])
            #expect(try await target.sourceRecord(id: record.id)?.rawPNF == rawPNF)
            #expect(try await target.sampleChunks(sourceRecordID: record.id) == [chunk])
            #expect(try await target.allDives() == [dive])
            #expect(try await target.allLabels() == [label])
            #expect(try await target.allOperators() == [operatorRecord])
            #expect(try await target.allTrips() == [trip])
            #expect(try await target.dive(id: dive.id)?.tripID == trip.id)
            #expect(try await target.allOverrides() == [override])
            #expect(try await target.settings() == settings)

            let again = try await ArchiveRestorer().restore(
                data,
                into: target,
                options: ArchiveRestoreOptions(mode: .merge, now: swiftDataArchiveNow)
            )
            guard case .restored(let againReport) = again else {
                Issue.record("Expected second SwiftData restore to complete")
                return
            }
            #expect(againReport.removedDiveIDs.isEmpty)
            #expect(try await target.allDives() == [dive])
            #expect(try await target.allOverrides() == [override])
        }

        @Test("replace restore into SwiftData requires confirmation before deleting local data")
        func swiftDataReplaceRequiresConfirmation() async throws {
            let archiveStore = try SwiftDataGoodDiveStore.inMemory()
            let archived = Dive(
                id: swiftDataArchiveUUID(10),
                identityKind: .manual,
                createdAt: swiftDataArchiveCreatedAt,
                name: "Archived"
            )
            try await archiveStore.saveDive(archived)
            let data = try await ArchiveExporter().export(
                from: archiveStore,
                exportedAt: swiftDataArchiveExportDate,
                appVersion: "1.0.0"
            )

            let target = try SwiftDataGoodDiveStore.inMemory()
            let extra = Dive(
                id: swiftDataArchiveUUID(11),
                identityKind: .manual,
                createdAt: swiftDataArchiveCreatedAt,
                name: "Local"
            )
            try await target.saveDive(archived)
            try await target.saveDive(extra)

            let blocked = try await ArchiveRestorer().restore(
                data,
                into: target,
                options: ArchiveRestoreOptions(mode: .replace, now: swiftDataArchiveNow)
            )
            guard case .requiresConfirmation(let confirmation) = blocked else {
                Issue.record("Expected confirmation before deleting SwiftData records")
                return
            }
            #expect(confirmation.deletionPlan.diveIDs == [extra.id])
            #expect(Set(try await target.allDives().map(\.id)) == [archived.id, extra.id])
        }
    }
#endif
