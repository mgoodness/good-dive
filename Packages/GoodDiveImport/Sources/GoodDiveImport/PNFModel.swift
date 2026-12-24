import Foundation

/// Errors from PNF stream decoding.
public enum PNFError: Error, Equatable, Sendable {
    /// The stream contained no records.
    case emptyStream
    /// The stream length is not a multiple of the 32-byte PNF record size.
    case invalidLength(Int)
    /// A required opening (`0x10`–`0x14`) or closing (`0x20`–`0x24`) record
    /// was absent.
    case missingRequiredRecord(UInt8)
    /// The units byte in opening record 0 was neither metric (0) nor
    /// imperial (1).
    case unsupportedUnits(UInt8)
}

/// Unit system recorded in opening record `0x10` at byte +8.
public enum PNFUnits: UInt8, Equatable, Sendable {
    case metric = 0
    case imperial = 1
}

/// Water density class derived from the raw density field.
public enum PNFWaterType: Equatable, Sendable {
    case fresh
    case salt
}

/// Dive mode from opening record `0x14` at byte +1 (or derived from sample
/// status bits for older log versions).
public enum PNFDiveMode: Equatable, Sendable {
    case cc
    case ocTec
    case gauge
    case ppo2
    case sc
    case cc2
    case ocRec
    case freedive
    case avelo
    case unknown(UInt8)

    public init(rawValue: UInt8) {
        switch rawValue {
        case 0: self = .cc
        case 1: self = .ocTec
        case 2: self = .gauge
        case 3: self = .ppo2
        case 4: self = .sc
        case 5: self = .cc2
        case 6: self = .ocRec
        case 7: self = .freedive
        case 12: self = .avelo
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: UInt8 {
        switch self {
        case .cc: 0
        case .ocTec: 1
        case .gauge: 2
        case .ppo2: 3
        case .sc: 4
        case .cc2: 5
        case .ocRec: 6
        case .freedive: 7
        case .avelo: 12
        case .unknown(let raw): raw
        }
    }

    /// Closed-circuit modes (`CC`, `CC2`, `SC`).
    public var isCCR: Bool {
        switch self {
        case .cc, .cc2, .sc: true
        default: false
        }
    }
}

/// Air-integration mode from opening record `0x14` at byte +28
/// (logversion >= 7).
public enum PNFAIMode: Equatable, Sendable {
    case off
    case hpccr
    case on
    case onGPS
    case unknown(UInt8)

    public init(rawValue: UInt8) {
        switch rawValue {
        case 0: self = .off
        case 4: self = .hpccr
        case 5: self = .on
        case 6: self = .onGPS
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: UInt8 {
        switch self {
        case .off: 0
        case .hpccr: 4
        case .on: 5
        case .onGPS: 6
        case .unknown(let raw): raw
        }
    }
}

/// Decompression model from opening record `0x12` at byte +18.
public enum PNFDecompressionModel: Equatable, Sendable {
    case buhlmann
    case vpmB
    case vpmBGf
    case dciem
    case unknown(UInt8)

    public init(rawValue: UInt8) {
        switch rawValue {
        case 0: self = .buhlmann
        case 1: self = .vpmB
        case 2: self = .vpmBGf
        case 3: self = .dciem
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: UInt8 {
        switch self {
        case .buhlmann: 0
        case .vpmB: 1
        case .vpmBGf: 2
        case .dciem: 3
        case .unknown(let raw): raw
        }
    }
}

/// Transmitter battery level from the top four bits of a regular pressure
/// word.
public enum PNFBatteryLevel: Equatable, Sendable {
    case normal
    case critical
    case warning
    case unknown(UInt8)

    public init(rawValue: UInt8) {
        switch rawValue {
        case 0: self = .normal
        case 1: self = .critical
        case 2: self = .warning
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: UInt8 {
        switch self {
        case .normal: 0
        case .critical: 1
        case .warning: 2
        case .unknown(let raw): raw
        }
    }
}

/// Reason a gas-supply pressure reading is a Pressure gap rather than a value.
public enum PNFPressureGapReason: Equatable, Sendable {
    case aiOff
    case noSignal90Seconds
    case noSignal30Seconds
    case transmitterNotPaired
    case unknown(UInt16)

    /// Human-readable reason preserved alongside the gap.
    public var label: String {
        switch self {
        case .aiOff: "AI off"
        case .noSignal90Seconds: "No signal 90 s+"
        case .noSignal30Seconds: "No signal 30 s"
        case .transmitterNotPaired: "Transmitter not paired"
        case .unknown(let raw): String(format: "Unknown AI status 0x%04X", raw)
        }
    }
}

/// A decoded gas-supply pressure reading: either a pressure value or a reasoned
/// Pressure gap.
public enum PNFPressureValue: Equatable, Sendable {
    /// Pressure in psi, with the transmitter battery bits stripped.
    case pressure(psi: Int)
    case gap(PNFPressureGapReason)
}

/// One tank-slot pressure word from a sample or extended sample record.
public struct PNFTankPressure: Equatable, Sendable {
    public let tankIndex: Int
    public let rawWord: UInt16
    public let value: PNFPressureValue
    public let batteryLevel: PNFBatteryLevel?

    public init(
        tankIndex: Int,
        rawWord: UInt16,
        value: PNFPressureValue,
        batteryLevel: PNFBatteryLevel?
    ) {
        self.tankIndex = tankIndex
        self.rawWord = rawWord
        self.value = value
        self.batteryLevel = batteryLevel
    }
}

/// A gas mix definition from the opening records.
public struct PNFGasMix: Equatable, Sendable {
    public let index: Int
    public let oxygenPercent: UInt8
    public let heliumPercent: UInt8
    public let isDiluent: Bool
    public let isEnabled: Bool
    public let isUsedInSamples: Bool
}

/// Tank metadata from the opening records.
public struct PNFTank: Equatable, Sendable {
    public let index: Int
    public let isEnabled: Bool?
    public let name: String?
    public let serial: UInt32?
    public let maxPressure: UInt16?
    public let reservePressure: UInt16?
    public let isSidemount: Bool
}

/// One 32-byte dive sample record (`0x01`) with any extended sample (`0xE1`)
/// pressures attached.
public struct PNFSample: Equatable, Sendable {
    public let timeMilliseconds: UInt32
    public let depthRaw: UInt16
    public let decoStopDepthRaw: UInt16
    public let timeToSurfaceMinutes: UInt16
    public let circuitPPO2Hundredths: UInt8
    public let gasO2Percent: UInt8
    public let gasHePercent: UInt8
    public let decoStopTimeMinutes: UInt8
    public let statusFlags: UInt8
    public let temperatureRaw: Int
    public let setpointHundredths: UInt8
    public let cnsHundredths: UInt8
    public let rbtMinutes: UInt8?
    public var pressures: [PNFTankPressure]

    /// `true` when the OC status bit is clear.
    public var isCCR: Bool {
        statusFlags & 0x10 == 0
    }
}

/// Info event record `0x30`.
public struct PNFInfoEvent: Equatable, Sendable {
    public let eventType: UInt8
    public let timestamp: UInt32
    public let compassBearing: UInt32?
    public let bookmarkTag: UInt32?
}

/// GNSS position from opening/closing record 9 (logversion >= 17).
public struct PNFGNSSPosition: Equatable, Sendable {
    public let status: UInt8
    public let latitudeRaw: Int32
    public let longitudeRaw: Int32

    /// 2D (2) or 3D (3) fix.
    public var hasFix: Bool {
        status == 2 || status == 3
    }

    public var latitudeDegrees: Double {
        Double(latitudeRaw) / 100_000.0
    }

    public var longitudeDegrees: Double {
        Double(longitudeRaw) / 100_000.0
    }
}

/// Domain-neutral parsed PNF dive.
public struct PNFParsedDive: Equatable, Sendable {
    /// Opening-record-0 timestamp (Unix seconds).
    public let timestampUnix: UInt32
    /// Dive number reported in opening record 0 bytes +2..+3.
    public let diveNumber: Int?
    /// Four-byte PNF fingerprint (big-endian timestamp bytes).
    public let fingerprint: [UInt8]
    public let units: PNFUnits
    public let gfLow: UInt8
    public let gfHigh: UInt8
    public let waterDensityKgM3: UInt16
    public let decompressionModel: PNFDecompressionModel
    public let vpmConservatism: UInt8
    public let atmosphericPressureMbar: UInt16
    public let logVersion: UInt8
    public let diveMode: PNFDiveMode
    public let aiMode: PNFAIMode
    public let gtrMode: UInt8
    public let sampleIntervalMilliseconds: UInt32
    public let gasMixes: [PNFGasMix]
    public let tanks: [PNFTank]
    public let maxDepthRaw: UInt16
    public let deviceDurationSeconds: UInt32
    public let samples: [PNFSample]
    public let events: [PNFInfoEvent]
    public let openingGNSS: PNFGNSSPosition?
    public let closingGNSS: PNFGNSSPosition?
    public let serial: UInt32?
    public let firmwareBCD: UInt8?
    public let model: UInt8?

    /// Water density class: `1000` kg/m³ is fresh; anything else is salt.
    public var waterType: PNFWaterType {
        waterDensityKgM3 == 1000 ? .fresh : .salt
    }

    /// Firmware BCD byte decoded to a decimal version (e.g. `0xA5` → 105).
    public var firmwareVersion: Int? {
        firmwareBCD.map { Int($0 >> 4) * 10 + Int($0 & 0x0F) }
    }

    /// `true` when the GTR mode byte selects two or more tanks.
    public var isSidemount: Bool {
        gtrMode.nonzeroBitCount >= 2
    }
}
