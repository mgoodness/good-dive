#if canImport(SwiftData)
    import Foundation
    import SwiftData
    import Testing
    import GoodDiveDomain
    @testable import GoodDivePersistence

    private let coverageEpoch = Date(timeIntervalSince1970: 1_800_000_000)

    private func coverageUUID(_ value: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", value))!
    }

    private func makeCylinderSet() -> CylinderSet {
        CylinderSet(
            id: coverageUUID(100),
            label: "D12",
            cylinder: Cylinder(
                id: coverageUUID(101),
                name: "D12",
                waterCapacity: Volume(millilitres: 12_000),
                ratedPressure: Pressure(millibars: 200_000),
                nominalGasVolume: Volume(millilitres: 4_800_000),
                preset: .twelveLitre,
                gueTankFactor: GUETankFactor(hundredths: 250)
            ),
            count: .doubles,
            valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
        )
    }

    @Suite("SwiftData store coverage branches")
    struct StoreCoverageTests {
        // MARK: - Source records and chunks

        @Test("source records and sample chunks support direct CRUD, ordering, updates and cascade delete")
        func sourceRecordAndChunkLifecycle() async throws {
            let store = try SwiftDataGoodDiveStore.inMemory()
            let record = SourceRecord(
                computerSerial: DiveComputerSerial("serial-1"),
                fingerprint: PNFFingerprint(rawValue: 0x0102_0304),
                rawPNF: Data([0xAA, 0xBB]),
                createdAt: coverageEpoch,
                startDateTime: LocalDateTime(storedWallClock: coverageEpoch.addingTimeInterval(1)),
                modelCode: 13,
                firmwareVersion: "V105",
                firmwareNumber: 105,
                logversion: 17,
                sampleIntervalMilliseconds: 10_000,
                sourceUnitSystem: .imperial,
                densityKilogramsPerCubicMetre: 1030,
                deviceDuration: DeviceDuration(seconds: 1_800),
                deviceMaxDepth: DeviceDepthValue,
                deviceAverageDepth: Depth(millimetres: 8_000),
                diveNumber: 7,
                sampleCount: 4
            )

            try await store.saveSourceRecord(record)
            #expect(try await store.sourceRecord(id: record.id) == record)
            #expect(try await store.allSourceRecords() == [record])

            var updated = record
            updated.firmwareVersion = "V106"
            updated.startDateTime = nil
            try await store.saveSourceRecord(updated)
            #expect(try await store.sourceRecord(id: record.id)?.firmwareVersion == "V106")
            #expect(try await store.sourceRecord(id: record.id)?.startDateTime == nil)

            let chunkLate = SampleChunk(sourceRecordID: record.id, chunkIndex: 2, payload: Data([0x02]))
            let chunkEarly = SampleChunk(sourceRecordID: record.id, chunkIndex: 1, payload: Data([0x01]))
            try await store.saveSampleChunk(chunkLate)
            try await store.saveSampleChunk(chunkEarly)
            try await store.saveSampleChunk(
                SampleChunk(sourceRecordID: record.id, chunkIndex: 2, payload: Data([0x03])))
            #expect(try await store.sampleChunks(sourceRecordID: record.id).map(\.chunkIndex) == [1, 2])
            #expect(try await store.sampleChunks(sourceRecordID: record.id)[1].payload == Data([0x03]))

            // Standalone chunk without a parent source record.
            let orphan = SampleChunk(sourceRecordID: coverageUUID(200), chunkIndex: 0, payload: Data([0x09]))
            try await store.saveSampleChunk(orphan)
            #expect(try await store.sampleChunks(sourceRecordID: orphan.sourceRecordID).count == 1)

            try await store.deleteSampleChunk(id: orphan.id)
            #expect(try await store.sampleChunks(sourceRecordID: orphan.sourceRecordID).isEmpty)
            // Deleting missing chunk IDs is a no-op.
            try await store.deleteSampleChunk(id: coverageUUID(999))
            try await store.deleteSampleChunks(sourceRecordID: coverageUUID(998))

            try await store.deleteSampleChunks(sourceRecordID: record.id)
            #expect(try await store.sampleChunks(sourceRecordID: record.id).isEmpty)

            try await store.saveSampleChunk(chunkEarly)
            try await store.deleteSourceRecord(id: record.id)
            #expect(try await store.sourceRecord(id: record.id) == nil)
            #expect(try await store.sampleChunks(sourceRecordID: record.id).isEmpty)
            try await store.deleteSourceRecord(id: coverageUUID(997))
            try await store.deleteSampleChunk(id: coverageUUID(996))
        }

        @Test("bundle upsert validates chunks, gaps and source references atomically")
        func bundleUpsertValidationBranches() async throws {
            let store = try SwiftDataGoodDiveStore.inMemory()
            let record = SourceRecord(
                computerSerial: DiveComputerSerial("00000001"),
                fingerprint: PNFFingerprint(rawValue: 0x55),
                rawPNF: Data([0x01]),
                createdAt: coverageEpoch,
                sampleCount: 1
            )
            let recordID = record.id
            let dive = Dive(
                id: recordID,
                identityKind: .computerSource,
                sourceRecordIDs: [recordID],
                createdAt: coverageEpoch
            )

            // Duplicate chunk index.
            let duplicateChunks = SourceRecordBundle(
                sourceRecord: record,
                dive: dive,
                sampleChunks: [
                    SampleChunk(sourceRecordID: recordID, chunkIndex: 0, payload: Data([0x01])),
                    SampleChunk(sourceRecordID: recordID, chunkIndex: 0, payload: Data([0x02])),
                ],
                gasSupplies: [],
                pressureGaps: []
            )
            await #expect(throws: GoodDiveStoreError.self) {
                _ = try await store.upsertImportedBundle(duplicateChunks)
            }
            #expect(try await store.dive(id: recordID) == nil)

            // Pressure gap belonging to a different source record.
            let wrongGap = PressureGap(
                id: coverageUUID(300),
                gasSupplyID: coverageUUID(301),
                sourceRecordID: coverageUUID(302),
                startSampleIndex: 0,
                endSampleIndex: 1,
                reason: .aiOff
            )
            let gapBundle = SourceRecordBundle(
                sourceRecord: record,
                dive: dive,
                sampleChunks: [],
                gasSupplies: [],
                pressureGaps: [wrongGap]
            )
            await #expect(throws: GoodDiveStoreError.self) {
                _ = try await store.upsertImportedBundle(gapBundle)
            }
            #expect(try await store.allPressureGaps().isEmpty)

            // New dive that does not reference its source record.
            var unreferencedDive = dive
            unreferencedDive.sourceRecordIDs = []
            let unreferencedBundle = SourceRecordBundle(
                sourceRecord: record,
                dive: unreferencedDive,
                sampleChunks: [],
                gasSupplies: [],
                pressureGaps: []
            )
            await #expect(throws: GoodDiveStoreError.self) {
                _ = try await store.upsertImportedBundle(unreferencedBundle)
            }
            #expect(try await store.allSourceRecords().isEmpty)
        }

        @Test("upsert refreshes an existing source record by creating the dive when only the record exists")
        func upsertRefreshesWhenOnlySourceRecordExists() async throws {
            let store = try SwiftDataGoodDiveStore.inMemory()
            let record = SourceRecord(
                computerSerial: DiveComputerSerial("00000002"),
                fingerprint: PNFFingerprint(rawValue: 0x66),
                rawPNF: Data([0x01]),
                createdAt: coverageEpoch,
                sampleCount: 1
            )
            try await store.saveSourceRecord(record)
            let dive = Dive(
                id: record.id,
                identityKind: .computerSource,
                sourceRecordIDs: [record.id],
                createdAt: coverageEpoch
            )
            let bundle = SourceRecordBundle(
                sourceRecord: record,
                dive: dive,
                sampleChunks: [SampleChunk(sourceRecordID: record.id, chunkIndex: 0, payload: Data([0x01]))],
                gasSupplies: [],
                pressureGaps: []
            )

            let outcome = try await store.upsertImportedBundle(bundle)
            #expect(outcome == .refreshed)
            #expect(try await store.dive(id: record.id) == dive)
            #expect(try await store.sampleChunks(sourceRecordID: record.id).count == 1)
        }

        // MARK: - Entity update/delete branches

        @Test("every entity save updates existing rows and every delete removes them")
        func entityUpdatesAndDeletes() async throws {
            let store = try SwiftDataGoodDiveStore.inMemory()
            let cylinderSet = makeCylinderSet()

            // Transmitter
            var transmitter = Transmitter(
                id: coverageUUID(400),
                serialNumber: "111111",
                tankSlot: .t1,
                createdAt: coverageEpoch
            )
            try await store.saveTransmitter(transmitter)
            transmitter.tankSlot = .t4
            transmitter.serialNumber = "222222"
            try await store.saveTransmitter(transmitter)
            #expect(try await store.transmitter(id: transmitter.id) == transmitter)

            // Gas supply
            var supply = GasSupply(
                id: coverageUUID(401),
                diveID: coverageUUID(402),
                sourceRecordID: coverageUUID(403),
                role: .primary,
                gasMix: GasMix(oxygenPercent: Decimal(32), heliumPercent: Decimal(0), preset: .nx32),
                cylinderSet: cylinderSet,
                transmitterID: transmitter.id,
                createdAt: coverageEpoch
            )
            try await store.saveGasSupply(supply)
            supply.role = .stage
            supply.transmitterID = nil
            try await store.saveGasSupply(supply)
            #expect(try await store.gasSupply(id: supply.id) == supply)

            // Pressure gap
            var gap = PressureGap(
                id: coverageUUID(404),
                gasSupplyID: supply.id,
                sourceRecordID: coverageUUID(403),
                startSampleIndex: 0,
                endSampleIndex: 0,
                reason: .aiOff
            )
            try await store.savePressureGap(gap)
            gap.endSampleIndex = 5
            gap.reason = .noSignal30Seconds
            try await store.savePressureGap(gap)
            #expect(try await store.pressureGap(id: gap.id) == gap)

            // Equipment configuration
            var configuration = EquipmentConfiguration(
                id: coverageUUID(406),
                createdAt: coverageEpoch,
                name: "Config",
                cylinderSet: nil
            )
            try await store.saveEquipmentConfiguration(configuration)
            configuration.name = "Updated config"
            configuration.cylinderSet = cylinderSet
            configuration.exposureSuit = ExposureSuit(
                kind: .drysuit, thicknessMillimetres: nil,
                undergarment: Undergarment(name: "Base", thicknessMillimetres: 200))
            configuration.rig = Rig(name: "Rig", backplateMaterial: .stainlessSteel, wing: "Wing", harness: "Harness")
            configuration.accessories = [Accessory(id: coverageUUID(407), name: "Light", category: .canisterLight)]
            try await store.saveEquipmentConfiguration(configuration)
            #expect(try await store.equipmentConfiguration(id: configuration.id) == configuration)

            // Weight checks (with ordering)
            var check = WeightCheck(
                id: coverageUUID(408),
                createdAt: coverageEpoch,
                dateTime: coverageEpoch,
                linkedDiveID: coverageUUID(409),
                notes: "First",
                equipmentConfigurationID: configuration.id,
                waterType: .fresh,
                totalWeight: Mass(grams: 12_000),
                distribution: WeightDistribution(
                    ditchable: Mass(grams: 4_000),
                    backplate: Mass(grams: 4_000),
                    trimPockets: Mass(grams: 4_000)
                ),
                tankGasState: .reserve,
                outcome: .neutral(stopDepth: Depth(millimetres: 3_000), reserveGas: Pressure(millibars: 50_000)),
                provenance: .legacyImported,
                isConfirmed: false,
                isPinned: true,
                isExcluded: true
            )
            try await store.saveWeightCheck(check)
            check.notes = "Updated"
            check.outcome = .overweighted(amount: Mass(grams: 500))
            check.tankGasState = .pressure(Pressure(millibars: 100_000))
            try await store.saveWeightCheck(check)
            #expect(try await store.weightCheck(id: check.id) == check)
            let earlierCheck = WeightCheck(
                id: coverageUUID(410),
                createdAt: coverageEpoch,
                dateTime: coverageEpoch.addingTimeInterval(-100),
                linkedDiveID: check.linkedDiveID,
                equipmentConfigurationID: configuration.id,
                waterType: .salt,
                totalWeight: Mass(grams: 11_000),
                distribution: check.distribution,
                tankGasState: .full,
                outcome: .underweighted(amount: Mass(grams: 500))
            )
            try await store.saveWeightCheck(earlierCheck)
            #expect(try await store.weightCheck(forDiveID: coverageUUID(409)) == check)
            #expect(
                try await store.allWeightChecks().map(\.id)
                    == [check.id, earlierCheck.id].sorted { $0.uuidString < $1.uuidString })
            #expect(try await store.weightCheck(forDiveID: coverageUUID(999)) == nil)

            // Metadata
            var site = DiveSite(
                id: coverageUUID(411),
                createdAt: coverageEpoch,
                name: "Site",
                location: "Bay",
                coordinates: GeoCoordinates(latitude: Decimal(1), longitude: Decimal(2))
            )
            try await store.saveDiveSite(site)
            site.location = "Cove"
            try await store.saveDiveSite(site)
            #expect(try await store.diveSite(id: site.id) == site)

            var person = Person(id: coverageUUID(412), createdAt: coverageEpoch, name: "Sam", notes: "Buddy")
            try await store.savePerson(person)
            person.notes = nil
            try await store.savePerson(person)
            #expect(try await store.person(id: person.id) == person)

            var label = Label(id: coverageUUID(413), createdAt: coverageEpoch, name: "Deep")
            try await store.saveLabel(label)
            label.name = "Deeper"
            try await store.saveLabel(label)
            #expect(try await store.label(id: label.id) == label)

            // Overrides
            var override = Override(
                id: coverageUUID(414),
                targetID: coverageUUID(402),
                fieldKey: "scr",
                value: .number(Decimal(18)),
                recordedAt: coverageEpoch
            )
            try await store.saveOverride(override)
            override = Override(
                id: override.id,
                targetID: override.targetID,
                fieldKey: "scr",
                value: .text("updated"),
                source: .imported,
                recordedAt: coverageEpoch.addingTimeInterval(5)
            )
            try await store.saveOverride(override)
            #expect(try await store.override(id: override.id) == override)
            #expect(try await store.allOverrides() == [override])

            // Alias and tombstone updates
            let alias = IdentityAlias(
                sourceIdentity: coverageUUID(415),
                resolvedDiveIDs: [coverageUUID(416)],
                kind: .mergedIntoPrimary,
                createdAt: coverageEpoch
            )
            try await store.saveAlias(alias)
            let updatedAlias = IdentityAlias(
                sourceIdentity: alias.sourceIdentity,
                resolvedDiveIDs: [coverageUUID(416), coverageUUID(417)],
                kind: .split,
                createdAt: coverageEpoch.addingTimeInterval(1)
            )
            try await store.saveAlias(updatedAlias)
            #expect(try await store.alias(sourceIdentity: alias.sourceIdentity) == updatedAlias)
            #expect(try await store.allAliases() == [updatedAlias])

            let tombstone = DiveTombstone(
                absorbedDiveID: coverageUUID(418),
                mergedIntoDiveID: coverageUUID(416),
                createdAt: coverageEpoch
            )
            try await store.saveTombstone(tombstone)
            let updatedTombstone = DiveTombstone(
                absorbedDiveID: tombstone.absorbedDiveID,
                mergedIntoDiveID: coverageUUID(419),
                createdAt: coverageEpoch.addingTimeInterval(2)
            )
            try await store.saveTombstone(updatedTombstone)
            #expect(try await store.tombstone(absorbedDiveID: tombstone.absorbedDiveID) == updatedTombstone)
            #expect(try await store.allTombstones() == [updatedTombstone])

            // Delete everything, then verify missing-ID deletes are no-ops.
            try await store.deleteTombstone(absorbedDiveID: tombstone.absorbedDiveID)
            try await store.deleteAlias(sourceIdentity: alias.sourceIdentity)
            try await store.deleteOverride(id: override.id)
            try await store.deleteLabel(id: label.id)
            try await store.deletePerson(id: person.id)
            try await store.deleteDiveSite(id: site.id)
            try await store.deleteWeightCheck(id: check.id)
            try await store.deleteWeightCheck(id: earlierCheck.id)
            try await store.deleteEquipmentConfiguration(id: configuration.id)
            try await store.deletePressureGap(id: gap.id)
            try await store.deleteGasSupply(id: supply.id)
            try await store.deleteTransmitter(id: transmitter.id)

            try await store.deleteTombstone(absorbedDiveID: coverageUUID(900))
            try await store.deleteAlias(sourceIdentity: coverageUUID(901))
            try await store.deleteOverride(id: coverageUUID(902))
            try await store.deleteLabel(id: coverageUUID(903))
            try await store.deletePerson(id: coverageUUID(904))
            try await store.deleteDiveSite(id: coverageUUID(905))
            try await store.deleteWeightCheck(id: coverageUUID(906))
            try await store.deleteEquipmentConfiguration(id: coverageUUID(907))
            try await store.deletePressureGap(id: coverageUUID(909))
            try await store.deleteGasSupply(id: coverageUUID(910))
            try await store.deleteTransmitter(id: coverageUUID(911))
            try await store.deleteDive(id: coverageUUID(912))

            #expect(try await store.allTransmitters().isEmpty)
            #expect(try await store.allGasSupplies().isEmpty)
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
        }

        @Test("dive queries handle nil start times and full metadata round-trips")
        func diveQueryNilStartAndFullRoundTrip() async throws {
            let store = try SwiftDataGoodDiveStore.inMemory()
            let siteID = coverageUUID(500)
            let teammateID = coverageUUID(501)
            let labelID = coverageUUID(502)
            let equipmentID = coverageUUID(503)
            let weightCheckID = coverageUUID(504)
            let dive = Dive(
                id: coverageUUID(505),
                identityKind: .computerSource,
                sourceRecordIDs: [coverageUUID(506), coverageUUID(507)],
                createdAt: coverageEpoch,
                startDateTime: LocalDateTime(storedWallClock: coverageEpoch.addingTimeInterval(100)),
                unitSystem: .imperial,
                waterType: .brackish,
                name: "Full dive",
                diveNumber: 12,
                diveSiteID: siteID,
                teammateIDs: [teammateID],
                labelIDs: [labelID],
                notes: "Notes",
                conditions: DiveConditions(
                    weather: "Sunny",
                    visibility: UnitConversion.depth(20, in: .metres),
                    airTemperature: UnitConversion.temperature(Decimal(80), in: .fahrenheit)
                ),
                entry: .boat,
                equipmentConfigurationID: equipmentID,
                weightCheckID: weightCheckID,
                logbookRevision: 3
            )
            let undated = Dive(
                id: coverageUUID(508),
                identityKind: .manual,
                createdAt: coverageEpoch
            )
            try await store.saveDive(dive)
            try await store.saveDive(undated)
            #expect(try await store.dive(id: dive.id) == dive)

            #expect(
                try await store.dives(matching: DiveQuery(startDate: LocalDateTime(storedWallClock: coverageEpoch)))
                    .map(\.id) == [dive.id])
            #expect(
                try await store.dives(
                    matching: DiveQuery(endDate: LocalDateTime(storedWallClock: coverageEpoch.addingTimeInterval(1000)))
                ).map(\.id) == [dive.id])
            #expect(try await store.dives(matching: DiveQuery(diveSiteID: siteID)).map(\.id) == [dive.id])
            #expect(try await store.dives(matching: DiveQuery(teammateID: teammateID)).map(\.id) == [dive.id])
            #expect(try await store.dives(matching: DiveQuery(labelIDs: [labelID])).map(\.id) == [dive.id])
        }

        // MARK: - Mapping and degraded rows

        @Test("mapping falls back safely when persisted rows carry missing or corrupt payloads")
        func mappingFallbacks() async throws {
            let (store, container) = try makeStoreWithContainer()
            let context = ModelContext(container)

            let diveID = coverageUUID(600)
            let diveRow = DiveRecord()
            diveRow.id = diveID
            diveRow.identityKindRaw = "bogus"
            diveRow.unitSystemRaw = "bogus"
            diveRow.waterTypeRaw = "bogus"
            diveRow.entryRaw = "bogus"
            diveRow.conditionsAirTemperatureData = Data([0xFF])
            diveRow.sourceRecordIDsData = Data([0xFF])
            diveRow.teammateIDsData = Data([0xFF])
            diveRow.labelIDsData = Data([0xFF])
            context.insert(diveRow)

            let recordID = coverageUUID(601)
            let recordRow = SourceRecordEntity()
            recordRow.id = recordID
            recordRow.sourceUnitSystemRaw = "bogus"
            recordRow.fingerprintRaw = Int64(UInt32.max)  // truncation path
            context.insert(recordRow)

            let supplyID = coverageUUID(602)
            let supplyRow = GasSupplyEntity()
            supplyRow.id = supplyID
            supplyRow.roleRaw = "bogus"
            supplyRow.gasMixData = Data([0xFF])
            supplyRow.cylinderSetData = Data([0xFF])
            context.insert(supplyRow)

            let gapID = coverageUUID(603)
            let gapRow = PressureGapEntity()
            gapRow.id = gapID
            gapRow.reasonRaw = "bogus"
            context.insert(gapRow)

            let transmitterID = coverageUUID(604)
            let transmitterRow = TransmitterEntity()
            transmitterRow.id = transmitterID
            transmitterRow.tankSlotRaw = 99
            context.insert(transmitterRow)

            let configID = coverageUUID(606)
            let configRow = EquipmentConfigurationEntity()
            configRow.id = configID
            configRow.cylinderSetData = Data([0xFF])
            configRow.exposureSuitData = Data([0xFF])
            configRow.rigData = Data([0xFF])
            configRow.accessoriesData = Data([0xFF])
            context.insert(configRow)

            let checkID = coverageUUID(607)
            let checkRow = WeightCheckEntity()
            checkRow.id = checkID
            checkRow.waterTypeRaw = "bogus"
            checkRow.provenanceRaw = "bogus"
            checkRow.distributionData = Data([0xFF])
            checkRow.tankGasStateData = Data([0xFF])
            checkRow.outcomeData = Data([0xFF])
            context.insert(checkRow)

            let siteID = coverageUUID(608)
            let siteRow = DiveSiteEntity()
            siteRow.id = siteID
            siteRow.coordinatesData = Data([0xFF])
            context.insert(siteRow)

            let aliasID = coverageUUID(609)
            let aliasRow = IdentityAliasEntity()
            aliasRow.id = aliasID
            aliasRow.kindRaw = "bogus"
            aliasRow.resolvedDiveIDsData = Data([0xFF])
            context.insert(aliasRow)
            let aliasSource = aliasRow.sourceIdentity

            let overrideID = coverageUUID(610)
            let overrideRow = OverrideEntity()
            overrideRow.id = overrideID
            overrideRow.sourceRaw = "bogus"
            overrideRow.valueData = Data([0xFF])
            context.insert(overrideRow)

            let labelID = coverageUUID(611)
            let labelRow = LabelEntity()
            labelRow.id = labelID
            context.insert(labelRow)

            let personID = coverageUUID(612)
            let personRow = PersonEntity()
            personRow.id = personID
            context.insert(personRow)

            let tombstoneAbsorbed = coverageUUID(613)
            let tombstoneRow = DiveTombstoneEntity()
            tombstoneRow.absorbedDiveID = tombstoneAbsorbed
            context.insert(tombstoneRow)

            let settingsRow = AppSettingsEntity()
            settingsRow.id = coverageUUID(614)
            settingsRow.displayUnitSystemRaw = "bogus"
            settingsRow.bodyMassData = Data([0xFF])
            settingsRow.defaultPlanningSCRData = Data([0xFF])
            context.insert(settingsRow)

            try context.save()

            let dive = try #require(try await store.dive(id: diveID))
            #expect(dive.identityKind == .manual)
            #expect(dive.unitSystem == .metric)
            #expect(dive.waterType == nil)
            #expect(dive.entry == nil)
            #expect(dive.sourceRecordIDs.isEmpty)
            #expect(dive.conditions.airTemperature == nil)
            #expect(try await store.sourceRecord(id: recordID) != nil)
            #expect(try await store.gasSupply(id: supplyID)?.role == .primary)
            #expect(try await store.gasSupply(id: supplyID)?.gasMix == GasMix(oxygenPercent: 0, heliumPercent: 0))
            #expect(try await store.pressureGap(id: gapID)?.reason == .aiOff)
            #expect(try await store.transmitter(id: transmitterID)?.tankSlot == .t1)
            #expect(try await store.equipmentConfiguration(id: configID)?.accessories.isEmpty == true)
            #expect(try await store.weightCheck(id: checkID)?.waterType == .fresh)
            #expect(try await store.weightCheck(id: checkID)?.provenance == .userEntered)
            #expect(try await store.diveSite(id: siteID)?.coordinates == nil)
            #expect(try await store.alias(sourceIdentity: aliasSource)?.kind == .mergedIntoPrimary)
            #expect(try await store.override(id: overrideID)?.source == .userEntered)
            #expect(try await store.override(id: overrideID)?.value == .text(""))
            #expect(try await store.label(id: labelID)?.name == "")
            #expect(try await store.person(id: personID)?.name == "")
            #expect(try await store.tombstone(absorbedDiveID: tombstoneAbsorbed) != nil)
            #expect(try await store.settings()?.displayUnitSystem == .metric)
            #expect(try await store.settings()?.bodyMass == nil)
        }

        private func makeStoreWithContainer() throws -> (SwiftDataGoodDiveStore, ModelContainer) {
            let schema = Schema(versionedSchema: GoodDiveSchemaV2.self)
            let configuration = GoodDivePersistenceConfiguration.inMemory()
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return (SwiftDataGoodDiveStore(container: container), container)
        }
    }

    private let DeviceDepthValue = Depth(millimetres: 30_480)
#endif
