import Foundation
import Testing
import GoodDiveDomain

private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
    let data = try JSONEncoder().encode(value)
    return try JSONDecoder().decode(T.self, from: data)
}

private let referenceDate = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("Domain model")
struct DomainModelTests {
    @Test("source records derive their canonical identity and retain raw PNF and device fields")
    func sourceRecordIdentityAndDeviceFields() throws {
        let rawPNF = Data([0x01, 0x02, 0x03, 0x04])
        let record = SourceRecord(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x6553_F100),
            rawPNF: rawPNF,
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            modelCode: 13,
            firmwareVersion: "V105 Classic",
            firmwareNumber: 105,
            logversion: 17,
            sampleIntervalMilliseconds: 10_000,
            sourceUnitSystem: .imperial,
            densityKilogramsPerCubicMetre: 1030,
            deviceDuration: DeviceDuration(seconds: 3_111),
            deviceMaxDepth: Depth(millimetres: 30_480),
            deviceAverageDepth: Depth(millimetres: 16_000),
            diveNumber: 7,
            sampleCount: 372
        )

        #expect(
            record.id
                == SourceRecordIdentity(
                    computerSerial: DiveComputerSerial("00000000"), fingerprint: PNFFingerprint(rawValue: 0x6553_F100)
                ).deterministicUUID)
        #expect(record.rawPNF == rawPNF)
        #expect(record.deviceDuration == DeviceDuration(seconds: 3_111))
        #expect(try roundTrip(record) == record)
    }

    @Test("sample chunks are keyed deterministically by source record and chunk index")
    func sampleChunksUseDeterministicIdentity() throws {
        let sourceID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let chunk = SampleChunk(sourceRecordID: sourceID, chunkIndex: 2, payload: Data([0xDE, 0xAD]))

        #expect(chunk.id == DeterministicUUID.sampleChunk(sourceRecordID: sourceID, chunkIndex: 2))
        #expect(chunk.sourceRecordID == sourceID)
        #expect(chunk.chunkIndex == 2)
        #expect(try roundTrip(chunk) == chunk)
    }

    @Test("samples carry time, depth, temperature and per-slot pressure readings or gaps")
    func diveSampleCarriesPressureReadingsAndGaps() throws {
        let sample = DiveSample(
            timeMilliseconds: 10_000,
            depth: Depth(millimetres: 12_300),
            temperature: Temperature(centidegreesCelsius: 1_850),
            gasSupplyPressures: [
                GasSupplyPressureSample(
                    tankSlot: .t1,
                    reading: .pressure(Pressure(millibars: 200_000), battery: .normal)
                ),
                GasSupplyPressureSample(
                    tankSlot: .t2,
                    reading: .gap(.noSignal30Seconds)
                ),
            ]
        )

        #expect(sample.gasSupplyPressures.count == 2)
        #expect(sample.gasSupplyPressures[0].reading == .pressure(Pressure(millibars: 200_000), battery: .normal))
        #expect(sample.gasSupplyPressures[1].reading == .gap(.noSignal30Seconds))
        #expect(PressureGapReason.aiOff.rawValue == "aiOff")
        #expect(TransmitterBatteryLevel.critical.rawValue == 1)
        #expect(try roundTrip(sample) == sample)
    }

    @Test("dives hold logbook metadata, links and identity kind")
    func diveHoldsLogbookMetadataAndLinks() throws {
        let diveID = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let sourceID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let siteID = UUID(uuidString: "22222222-2222-3333-4444-555555555555")!
        let teammateID = UUID(uuidString: "33333333-2222-3333-4444-555555555555")!
        let labelID = UUID(uuidString: "44444444-2222-3333-4444-555555555555")!
        let configurationID = UUID(uuidString: "55555555-2222-3333-4444-555555555555")!
        let weightCheckID = UUID(uuidString: "66666666-2222-3333-4444-555555555555")!

        let dive = Dive(
            id: diveID,
            identityKind: .computerSource,
            sourceRecordIDs: [sourceID],
            createdAt: referenceDate,
            startDateTime: LocalDateTime(storedWallClock: referenceDate),
            unitSystem: .imperial,
            waterType: .salt,
            name: "Morning wall",
            diveNumber: 12,
            diveSiteID: siteID,
            teammateIDs: [teammateID],
            labelIDs: [labelID],
            notes: "Current pushed us off the wall",
            conditions: DiveConditions(
                weather: "Sunny",
                visibility: UnitConversion.depth(20, in: .metres),
                airTemperature: UnitConversion.temperature(Decimal(78), in: .fahrenheit)
            ),
            entry: .boat,
            equipmentConfigurationID: configurationID,
            weightCheckID: weightCheckID
        )

        #expect(dive.identityKind == .computerSource)
        #expect(dive.sourceRecordIDs == [sourceID])
        #expect(dive.entry == .boat)
        #expect(dive.waterType == .salt)
        #expect(dive.conditions.airTemperature == UnitConversion.temperature(Decimal(78), in: .fahrenheit))
        #expect(dive.diveSiteID == siteID)
        #expect(dive.teammateIDs == [teammateID])
        #expect(dive.labelIDs == [labelID])
        #expect(dive.equipmentConfigurationID == configurationID)
        #expect(dive.weightCheckID == weightCheckID)
        #expect(try roundTrip(dive) == dive)
    }

    @Test("a dive computer displays its trimmed name or falls back to Serial <serial>")
    func diveComputerDisplayName() {
        let unnamed = DiveComputer(serial: DiveComputerSerial("abc123"))
        #expect(unnamed.displayName == "Serial ABC123")

        let named = DiveComputer(serial: DiveComputerSerial("abc123"), name: "  My Peregrine TX \n")
        #expect(named.displayName == "My Peregrine TX")

        let blank = DiveComputer(serial: DiveComputerSerial("abc123"), name: "   ")
        #expect(blank.displayName == "Serial ABC123")
        #expect(
            DiveComputer.displayName(serial: DiveComputerSerial(" zz999 "), name: nil)
                == "Serial ZZ999"
        )
        #expect(
            DiveComputer.displayName(serial: DiveComputerSerial("ZZ999"), name: "Backup")
                == "Backup"
        )
        #expect(DiveComputerSerial(" zz999 ").displayLabel == "Serial ZZ999")

        let computers = [
            DiveComputer(serial: DiveComputerSerial("GHI789")),
            DiveComputer(serial: DiveComputerSerial("ZZ999"), name: "Alpha"),
            DiveComputer(serial: DiveComputerSerial("DEF456"), name: "beta"),
            DiveComputer(serial: DiveComputerSerial("ABC123"), name: "Alpha"),
        ]
        #expect(
            computers.sorted(by: DiveComputer.ordering).map(\.serial)
                == [
                    DiveComputerSerial("ABC123"),
                    DiveComputerSerial("ZZ999"),
                    DiveComputerSerial("DEF456"),
                    DiveComputerSerial("GHI789"),
                ]
        )
    }

    @Test("manual dives use a local UUID and split-derived dives carry their kind")
    func diveIdentityKinds() {
        let manualID = UUID()
        let manual = Dive(id: manualID, identityKind: .manual, createdAt: referenceDate)
        #expect(manual.identityKind == .manual)
        #expect(manual.sourceRecordIDs.isEmpty)

        let splitID = DeterministicUUID.splitDive(originalDiveID: manualID, splitPoint: DiveSplitPoint(sampleIndex: 10))
        let secondHalf = Dive(
            id: splitID,
            identityKind: .splitDerived,
            sourceRecordIDs: [manualID],
            createdAt: referenceDate
        )
        #expect(secondHalf.id == splitID)
        #expect(secondHalf.identityKind == .splitDerived)
    }

    @Test("overrides carry target, field key, typed value, source and time")
    func overridesCarryProvenance() throws {
        let target = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let override = Override(
            id: UUID(uuidString: "99999999-2222-3333-4444-555555555555")!,
            targetID: target,
            fieldKey: "scr",
            value: .number(Decimal(18)),
            source: .userEntered,
            recordedAt: referenceDate
        )
        #expect(override.targetID == target)
        #expect(override.source == .userEntered)
        #expect(override.value == .number(Decimal(18)))
        #expect(try roundTrip(override) == override)

        let pressureOverride = Override(
            targetID: target,
            fieldKey: "startPressure",
            value: .pressure(Pressure(millibars: 200_000)),
            recordedAt: referenceDate
        )
        #expect(try roundTrip(pressureOverride) == pressureOverride)
        #expect(pressureOverride.source == .userEntered)
    }

    @Test("in-water window carries its sample segments and 0.75 m threshold")
    func inWaterWindowCarriesSegments() throws {
        let window = InWaterWindow(segments: [
            InWaterWindow.Segment(startSampleIndex: 1, endSampleIndex: 180),
            InWaterWindow.Segment(startSampleIndex: 200, endSampleIndex: 320),
        ])
        #expect(window.segments.count == 2)
        #expect(window.segments[0].startSampleIndex == 1)
        #expect(window.segments[1].endSampleIndex == 320)
        #expect(InWaterWindow.defaultSurfaceThreshold == Depth(millimetres: 750))
        #expect(try roundTrip(window) == window)
    }

    @Test("water types expose committed densities and leave brackish open")
    func waterTypeDensities() {
        #expect(WaterType.fresh.densityKilogramsPerCubicMetre == 1_000)
        #expect(WaterType.en13319.densityKilogramsPerCubicMetre == 1_020)
        #expect(WaterType.salt.densityKilogramsPerCubicMetre == 1_030)
        // No numeric Brackish density is committed in the spec; cross-water
        // deltas withhold unless a documented value is supplied (ADR-0006).
        #expect(WaterType.brackish.densityKilogramsPerCubicMetre == nil)
        #expect(WaterType.allCases.count == 4)
    }

    @Test("OverrideFieldKey holds keys, legacy aliases and display names once")
    func overrideFieldKeyTable() {
        #expect(OverrideFieldKey.scr.rawValue == "scr")
        #expect(OverrideFieldKey.startPressure.rawValue == "scr.startPressure")
        #expect(OverrideFieldKey(rawOrAlias: "startPressure") == .startPressure)
        #expect(OverrideFieldKey(rawOrAlias: "scr.endPressure") == .endPressure)
        #expect(OverrideFieldKey(rawOrAlias: "unknown") == nil)
        #expect(OverrideFieldKey.scr.displayName == "SCR")
        #expect(OverrideFieldKey.startPressure.displayName == "Start pressure")
        #expect(OverrideFieldKey.weightRecommendation.displayName == "Weight recommendation")
        #expect(OverrideFieldKey.startPressure.aliases.contains("startPressure"))
        let override = Override(
            targetID: UUID(),
            fieldKey: "endPressure",
            value: .pressure(Pressure(millibars: 100_000)),
            recordedAt: Date(timeIntervalSince1970: 0)
        )
        #expect(override.field == .endPressure)
    }

    @Test("MeasurementUnit symbols are domain-owned per unit system")
    func measurementUnitSymbols() {
        #expect(DepthUnit.metres.symbol == "m")
        #expect(DepthUnit.feet.symbol == "ft")
        #expect(PressureUnit.bar.symbol == "bar")
        #expect(PressureUnit.psi.symbol == "psi")
        #expect(TemperatureUnit.celsius.symbol == "°C")
        #expect(TemperatureUnit.fahrenheit.symbol == "°F")
        #expect(VolumeUnit.litres.symbol == "L")
        #expect(VolumeUnit.cubicFeet.symbol == "ft³")
        #expect(MassUnit.kilograms.symbol == "kg")
        #expect(MassUnit.pounds.symbol == "lb")
        #expect(UnitSystem.metric.scrUnitSymbol == "L/min")
        #expect(UnitSystem.imperial.scrUnitSymbol == "ft³/min")
    }
}
