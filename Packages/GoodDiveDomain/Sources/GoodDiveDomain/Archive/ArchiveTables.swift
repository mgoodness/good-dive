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
        startTime = record.startDateTime?.storedWallClock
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
            startDateTime: startTime.map(LocalDateTime.init(storedWallClock:)),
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

/// Wrapper for the single app-settings row so `null` and a missing value are
/// representable in a JSON table.
struct ArchiveSettingsTable: Codable, Equatable, Sendable {
    let settings: AppSettings?

    init(settings: AppSettings?) {
        self.settings = settings
    }
}
