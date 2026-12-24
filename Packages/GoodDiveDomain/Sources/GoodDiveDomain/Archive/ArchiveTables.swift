import Foundation

/// Archive table row for an immutable source record. The raw PNF bytes live
/// in `pnf/<source-record-id>.pnf` (byte-exact), not base64 inside JSON.
struct ArchiveSourceRecord: Codable, Equatable, Sendable {
    let computerSerial: DiveComputerSerial
    let fingerprint: PNFFingerprint
    let createdAt: Date
    let startTime: Date?
    let modelCode: Int?
    let firmwareVersion: String?
    let firmwareNumber: Int?
    let logversion: Int?
    let sampleIntervalMilliseconds: Int?
    let sourceUnitSystem: UnitSystem?
    let densityKilogramsPerCubicMetre: Int?
    let deviceDuration: DeviceDuration?
    let deviceMaxDepth: Depth?
    let deviceAverageDepth: Depth?
    let diveNumber: Int?
    let sampleCount: Int

    var id: UUID {
        SourceRecordIdentity(computerSerial: computerSerial, fingerprint: fingerprint)
            .deterministicUUID
    }

    init(_ record: SourceRecord) {
        computerSerial = record.computerSerial
        fingerprint = record.fingerprint
        createdAt = record.createdAt
        startTime = record.startTime
        modelCode = record.modelCode
        firmwareVersion = record.firmwareVersion
        firmwareNumber = record.firmwareNumber
        logversion = record.logversion
        sampleIntervalMilliseconds = record.sampleIntervalMilliseconds
        sourceUnitSystem = record.sourceUnitSystem
        densityKilogramsPerCubicMetre = record.densityKilogramsPerCubicMetre
        deviceDuration = record.deviceDuration
        deviceMaxDepth = record.deviceMaxDepth
        deviceAverageDepth = record.deviceAverageDepth
        diveNumber = record.diveNumber
        sampleCount = record.sampleCount
    }

    func toSourceRecord(rawPNF: Data) -> SourceRecord {
        SourceRecord(
            computerSerial: computerSerial,
            fingerprint: fingerprint,
            rawPNF: rawPNF,
            createdAt: createdAt,
            startTime: startTime,
            modelCode: modelCode,
            firmwareVersion: firmwareVersion,
            firmwareNumber: firmwareNumber,
            logversion: logversion,
            sampleIntervalMilliseconds: sampleIntervalMilliseconds,
            sourceUnitSystem: sourceUnitSystem,
            densityKilogramsPerCubicMetre: densityKilogramsPerCubicMetre,
            deviceDuration: deviceDuration,
            deviceMaxDepth: deviceMaxDepth,
            deviceAverageDepth: deviceAverageDepth,
            diveNumber: diveNumber,
            sampleCount: sampleCount
        )
    }
}

/// Archive table row for a Gas plan's inputs and settings. Computed outputs
/// (`minimumGas`, `usableGas`, `turnPressures`) are derived values and are
/// intentionally not exported; they are recomputed on restore.
struct ArchiveGasPlan: Codable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let unitSystem: UnitSystem
    let cylinderSet: CylinderSet
    let planningSCR: PlanningSCR
    let gasRule: GasRule
    let teamSize: Int
    let segments: [GasPlanSegment]

    init(_ plan: GasPlan) {
        id = plan.id
        createdAt = plan.createdAt
        unitSystem = plan.unitSystem
        cylinderSet = plan.cylinderSet
        planningSCR = plan.planningSCR
        gasRule = plan.gasRule
        teamSize = plan.teamSize
        segments = plan.segments
    }

    func toGasPlan() -> GasPlan {
        let inputs = GasPlan(
            id: id,
            createdAt: createdAt,
            unitSystem: unitSystem,
            cylinderSet: cylinderSet,
            planningSCR: planningSCR,
            gasRule: gasRule,
            teamSize: teamSize,
            segments: segments
        )
        // Derived plan values are never exported; recompute them from inputs.
        return GasPlanCalculator.apply(to: inputs).plan
    }
}

/// Wrapper for the single app-settings row so `null` and a missing value are
/// representable in a JSON table.
struct ArchiveSettingsTable: Codable, Equatable, Sendable {
    let settings: AppSettings?

    init(settings: AppSettings?) {
        self.settings = settings
    }
}
