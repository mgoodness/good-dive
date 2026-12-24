import Foundation
import GoodDiveDomain

/// Errors thrown by the sample-series chunk codec.
public enum ImportSampleCodecError: Error, Equatable, Sendable {
    /// Chunk indices were not contiguous starting at zero.
    case nonContiguousChunks(expected: Int, actual: Int)
    /// The concatenated chunk payload was not a valid encoded sample series.
    case invalidPayload
}

/// Encodes and decodes a source record's immutable sample series into
/// deterministic `SampleChunk` payloads.
public enum ImportSampleCodec {
    /// Size of each chunk's payload in bytes.
    public static let chunkSize = 4096

    public static func encodeChunks(
        _ samples: [DiveSample],
        sourceRecordID: UUID
    ) throws -> [SampleChunk] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(samples)
        var chunks: [SampleChunk] = []
        var offset = 0
        var index = 0
        while offset < data.count {
            let end = min(offset + chunkSize, data.count)
            chunks.append(
                SampleChunk(
                    sourceRecordID: sourceRecordID,
                    chunkIndex: index,
                    payload: data.subdata(in: offset..<end)
                )
            )
            offset = end
            index += 1
        }
        return chunks
    }

    public static func decode(_ chunks: [SampleChunk]) throws -> [DiveSample] {
        let sorted = chunks.sorted { lhs, rhs in
            if lhs.chunkIndex != rhs.chunkIndex {
                return lhs.chunkIndex < rhs.chunkIndex
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        var payload = Data()
        for (expected, chunk) in sorted.enumerated() {
            guard chunk.chunkIndex == expected else {
                throw ImportSampleCodecError.nonContiguousChunks(
                    expected: expected,
                    actual: chunk.chunkIndex
                )
            }
            payload.append(chunk.payload)
        }
        do {
            return try JSONDecoder().decode([DiveSample].self, from: payload)
        } catch {
            throw ImportSampleCodecError.invalidPayload
        }
    }
}

/// Newer-firmware warning emitted when a known computer reports a newer
/// logversion than this build understands (ADR-0012).
public struct ImportWarning: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case newerFirmware
    }

    public let kind: Kind
    public let identity: SourceRecordIdentity?
    public let logversion: Int?
    public let firmwareVersion: Int?
    public let message: String

    public init(
        kind: Kind,
        identity: SourceRecordIdentity?,
        logversion: Int?,
        firmwareVersion: Int?,
        message: String
    ) {
        self.kind = kind
        self.identity = identity
        self.logversion = logversion
        self.firmwareVersion = firmwareVersion
        self.message = message
    }
}

/// Converts a parsed PNF dive into the immutable store bundle.
enum ImportBundleMapper {
    /// Highest logversion with known field gates (SPEC §4.4).
    static let highestKnownLogVersion: UInt8 = 17
    /// Supported Peregrine TX model byte (13).
    static let supportedModel: UInt8 = 13

    /// Strict identity check: the PNF final record must identify a known
    /// Peregrine TX; anything else is a protocol/device refusal (ADR-0012).
    static func validateIdentity(_ parsed: PNFParsedDive) throws {
        guard let model = parsed.model, model == supportedModel else {
            throw ImportFailure.refused(.unsupportedModel(parsed.model))
        }
    }

    static func makeBundle(
        parsed: PNFParsedDive,
        rawPNF: Data,
        serialString: String,
        firmwareString: String?,
        createdAt: Date
    ) throws -> (bundle: SourceRecordBundle, warnings: [ImportWarning]) {
        try validateIdentity(parsed)
        let serial = DiveComputerSerial(serialString)
        let fingerprint = PNFFingerprint(bytes: parsed.fingerprint)
        let identity = SourceRecordIdentity(computerSerial: serial, fingerprint: fingerprint)
        let recordID = identity.deterministicUUID
        let firmwareNumber = parsed.firmwareVersion
        let resolvedFirmwareString =
            firmwareString.flatMap { $0.isEmpty ? nil : $0 }
            ?? firmwareNumber.map { "V\($0)" }
        let startTime = Date(timeIntervalSince1970: TimeInterval(parsed.timestampUnix))
        let unitSystem: UnitSystem = parsed.units == .metric ? .metric : .imperial

        let record = SourceRecord(
            computerSerial: serial,
            fingerprint: fingerprint,
            rawPNF: rawPNF,
            createdAt: createdAt,
            startTime: startTime,
            modelCode: parsed.model.map(Int.init),
            firmwareVersion: resolvedFirmwareString,
            firmwareNumber: firmwareNumber,
            logversion: Int(parsed.logVersion),
            sampleIntervalMilliseconds: Int(parsed.sampleIntervalMilliseconds),
            sourceUnitSystem: unitSystem,
            densityKilogramsPerCubicMetre: Int(parsed.waterDensityKgM3),
            deviceDuration: DeviceDuration(seconds: Int(parsed.deviceDurationSeconds)),
            deviceMaxDepth: depth(raw: parsed.maxDepthRaw, units: parsed.units),
            deviceAverageDepth: nil,
            diveNumber: nil,
            sampleCount: parsed.samples.count
        )

        let dive = Dive(
            id: recordID,
            identityKind: .computerSource,
            sourceRecordIDs: [recordID],
            createdAt: createdAt,
            startTime: startTime,
            unitSystem: unitSystem,
            waterType: waterType(densityKilogramsPerCubicMetre: Int(parsed.waterDensityKgM3))
        )

        let samples = parsed.samples.map { sample -> DiveSample in
            DiveSample(
                timeMilliseconds: Int64(sample.timeMilliseconds),
                depth: depth(raw: sample.depthRaw, units: parsed.units),
                temperature: temperature(raw: sample.temperatureRaw, units: parsed.units),
                tankPressures: sample.pressures.compactMap(mapPressure)
            )
        }

        let chunks = try ImportSampleCodec.encodeChunks(samples, sourceRecordID: recordID)
        let (gasSupplies, pressureGaps, transmitters) = makeGasData(
            parsed: parsed,
            record: record,
            diveID: dive.id,
            createdAt: createdAt
        )

        let bundle = SourceRecordBundle(
            sourceRecord: record,
            dive: dive,
            sampleChunks: chunks,
            gasSupplies: gasSupplies,
            transmitters: transmitters,
            pressureGaps: pressureGaps
        )

        var warnings: [ImportWarning] = []
        if parsed.logVersion > highestKnownLogVersion {
            warnings.append(
                ImportWarning(
                    kind: .newerFirmware,
                    identity: identity,
                    logversion: Int(parsed.logVersion),
                    firmwareVersion: firmwareNumber,
                    message: "Newer firmware, some fields may be missing (logversion \(parsed.logVersion))"
                )
            )
        }
        return (bundle, warnings)
    }

    private static func waterType(densityKilogramsPerCubicMetre: Int) -> WaterType? {
        switch densityKilogramsPerCubicMetre {
        case 1_000: return .fresh
        case 1_020: return .en13319
        case 1_030: return .salt
        default: return nil
        }
    }

    private static func depth(raw: UInt16, units: PNFUnits) -> Depth {
        let unit: DepthUnit = units == .metric ? .metres : .feet
        return UnitConversion.depth(Decimal(raw) / 10, in: unit)
    }

    private static func temperature(raw: Int, units: PNFUnits) -> Temperature {
        let unit: TemperatureUnit = units == .metric ? .celsius : .fahrenheit
        return UnitConversion.temperature(Decimal(raw), in: unit)
    }

    private static func mapPressure(_ pressure: PNFTankPressure) -> TankPressureSample? {
        guard let slot = TankSlot(rawValue: pressure.tankIndex + 1) else {
            return nil
        }
        let reading: PressureReading
        switch pressure.value {
        case .pressure(let psi):
            reading = .pressure(
                UnitConversion.pressure(Decimal(psi), in: .psi),
                battery: batteryLevel(pressure.batteryLevel)
            )
        case .gap(let reason):
            reading = .gap(gapReason(reason))
        }
        return TankPressureSample(tankSlot: slot, reading: reading)
    }

    private static func batteryLevel(_ level: PNFBatteryLevel?) -> TransmitterBatteryLevel {
        switch level {
        case .critical: return .critical
        case .warning: return .warning
        case .normal, .unknown, nil: return .normal
        }
    }

    private static func gapReason(_ reason: PNFPressureGapReason) -> PressureGapReason {
        switch reason {
        case .aiOff: return .aiOff
        case .noSignal90Seconds: return .noSignal90SecondsPlus
        case .noSignal30Seconds: return .noSignal30Seconds
        case .transmitterNotPaired: return .transmitterNotPaired
        case .unknown: return .unknownSentinel
        }
    }

    private static func makeGasData(
        parsed: PNFParsedDive,
        record: SourceRecord,
        diveID: UUID,
        createdAt: Date
    ) -> ([GasSupply], [PressureGap], [Transmitter]) {
        let recordID = record.id
        let defaultMix = parsed.gasMixes.first
        let gasMix = GasMix(
            oxygenPercent: Decimal(Int(defaultMix?.oxygenPercent ?? 21)),
            heliumPercent: Decimal(Int(defaultMix?.heliumPercent ?? 0))
        )

        var regularTankIndices = Set<Int>()
        var presentTankIndices = Set<Int>()
        for sample in parsed.samples {
            for pressure in sample.pressures where (0...3).contains(pressure.tankIndex) {
                presentTankIndices.insert(pressure.tankIndex)
                if case .pressure = pressure.value {
                    regularTankIndices.insert(pressure.tankIndex)
                }
            }
        }

        var activeTankIndices: [Int] = []
        for index in 0...3 {
            guard presentTankIndices.contains(index) else { continue }
            let tank = parsed.tanks.first { $0.index == index }
            let include: Bool
            if regularTankIndices.contains(index) {
                include = true
            } else if let enabled = tank?.isEnabled {
                include = enabled
            } else {
                include = true
            }
            if include {
                activeTankIndices.append(index)
            }
        }

        var supplies: [GasSupply] = []
        var gaps: [PressureGap] = []
        var transmitters: [Transmitter] = []
        for index in activeTankIndices {
            let supplyID = DeterministicUUID.gasSupply(sourceRecordID: recordID, tankIndex: index)
            let tank = parsed.tanks.first { $0.index == index }
            let name = tank?.name ?? "T\(index + 1)"
            var transmitterID: UUID?
            if let serial = tank?.serial, serial > 0,
               let slot = TankSlot(rawValue: index + 1)
            {
                let serialString = String(format: "%06u", serial)
                let transmitter = Transmitter(
                    id: DeterministicUUID.transmitter(serialNumber: serialString),
                    serialNumber: serialString,
                    tankSlot: slot,
                    createdAt: createdAt
                )
                transmitters.append(transmitter)
                transmitterID = transmitter.id
            }
            let ratedPressure: Pressure
            if let maxPressure = tank?.maxPressure, maxPressure > 0 {
                ratedPressure = UnitConversion.pressure(Decimal(Int(maxPressure)), in: .psi)
            } else {
                ratedPressure = Pressure(millibars: 0)
            }
            let cylinder = Cylinder(
                id: supplyID,
                name: name,
                waterCapacity: Volume(millilitres: 0),
                ratedPressure: ratedPressure,
                preset: .custom
            )
            let cylinderSet = CylinderSet(
                id: supplyID,
                label: name,
                cylinder: cylinder,
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .din)
            )
            let supply = GasSupply(
                id: supplyID,
                diveID: diveID,
                sourceRecordID: recordID,
                role: index == 0 ? .primary : .stage,
                gasMix: gasMix,
                cylinderSet: cylinderSet,
                transmitterID: transmitterID,
                createdAt: createdAt
            )
            supplies.append(supply)
            gaps.append(contentsOf: pressureGaps(
                parsed: parsed,
                tankIndex: index,
                supplyID: supplyID,
                recordID: recordID
            ))
        }
        return (supplies, gaps, transmitters)
    }

    private static func pressureGaps(
        parsed: PNFParsedDive,
        tankIndex: Int,
        supplyID: UUID,
        recordID: UUID
    ) -> [PressureGap] {
        var gaps: [PressureGap] = []
        var runStart: Int?
        var runEnd: Int?
        var runReason: PressureGapReason?

        func closeRun() {
            guard let start = runStart, let end = runEnd, let reason = runReason else { return }
            gaps.append(
                PressureGap(
                    id: DeterministicUUID.pressureGap(
                        gasSupplyID: supplyID,
                        startSampleIndex: start,
                        endSampleIndex: end,
                        reason: reason
                    ),
                    gasSupplyID: supplyID,
                    sourceRecordID: recordID,
                    startSampleIndex: start,
                    endSampleIndex: end,
                    reason: reason
                )
            )
            runStart = nil
            runEnd = nil
            runReason = nil
        }

        for (sampleIndex, sample) in parsed.samples.enumerated() {
            guard let pressure = sample.pressures.first(where: { $0.tankIndex == tankIndex }),
                  case .gap(let rawReason) = pressure.value
            else {
                closeRun()
                continue
            }
            let reason = gapReason(rawReason)
            if runReason == reason {
                runEnd = sampleIndex
            } else {
                closeRun()
                runStart = sampleIndex
                runEnd = sampleIndex
                runReason = reason
            }
        }
        closeRun()
        return gaps
    }
}
