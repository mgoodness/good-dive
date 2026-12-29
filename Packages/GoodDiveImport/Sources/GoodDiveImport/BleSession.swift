import Foundation

/// How a session ends after the end-of-session WDBI `0x9020` write.
///
/// Experiment for #88: the Peregrine TX stays in "Wait Cmnd" (Clock sync) or
/// "Sent Dive" (import) after a session, so it may never see or act on the
/// `0x9020` write. `.immediate` is the shipped behaviour; the others are
/// switched on from debug settings to tell a dropped write from an ignored one.
public enum EndSessionStrategy: Equatable, Sendable {
    /// Write `0x9020` and return at once; the caller then closes the link.
    case immediate
    /// Write `0x9020`, then wait so the write can be transmitted before the
    /// link closes.
    case settle(milliseconds: Int)
    /// Write `0x9020`, then read and record the computer's reply (a read
    /// timeout is recorded, not thrown).
    case readReply

    /// Parses a debug setting: `immediate`, `settle:<ms>` (ms > 0) or
    /// `readReply`. Anything else is nil.
    public init?(debugValue: String) {
        switch debugValue {
        case "immediate":
            self = .immediate
        case "readReply":
            self = .readReply
        default:
            guard debugValue.hasPrefix("settle:"),
                let milliseconds = Int(debugValue.dropFirst("settle:".count)),
                milliseconds > 0
            else { return nil }
            self = .settle(milliseconds: milliseconds)
        }
    }

    /// The strategy chosen by the `GOODDIVE_END_SESSION` environment variable
    /// or the `debug.endSessionStrategy` default, if either holds a valid
    /// value; otherwise nil (use the default).
    public static func debugOverride(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) -> EndSessionStrategy? {
        let value =
            environment["GOODDIVE_END_SESSION"]
            ?? defaults.string(forKey: "debug.endSessionStrategy")
        return value.flatMap(EndSessionStrategy.init(debugValue:))
    }
}

/// Configuration for a BLE V1 session.
public struct BleSessionConfiguration: Equatable, Sendable {
    /// Upload-init payload shape; the captured app/firmware variant is the
    /// default.
    public var uploadInitVariant: BleV1Commands.UploadInitVariant
    /// Additional attempts after a timeout before giving up.
    public var maxRetries: Int
    /// Safety cap on blocks fetched for one dive.
    public var maxBlocksPerDive: Int
    /// RDBI `0x8060` model identities accepted (13 = Peregrine TX).
    public var supportedModels: Set<UInt8>
    /// Stop manifest processing at this known fingerprint (incremental
    /// download).
    public var stopFingerprint: UInt32?
    /// How the session ends after the `0x9020` write (#88 experiment).
    public var endSessionStrategy: EndSessionStrategy

    public init(
        uploadInitVariant: BleV1Commands.UploadInitVariant = .observed,
        maxRetries: Int = 2,
        maxBlocksPerDive: Int = 4096,
        supportedModels: Set<UInt8> = [13],
        stopFingerprint: UInt32? = nil,
        endSessionStrategy: EndSessionStrategy = .immediate
    ) {
        self.uploadInitVariant = uploadInitVariant
        self.maxRetries = maxRetries
        self.maxBlocksPerDive = maxBlocksPerDive
        self.supportedModels = supportedModels
        self.stopFingerprint = stopFingerprint
        self.endSessionStrategy = endSessionStrategy
    }
}

/// Device identity and log-upload descriptor read during the handshake.
public struct BleDeviceInfo: Equatable, Sendable {
    public let serialString: String
    public let serial: UInt32
    public let firmwareString: String
    public let firmwareVersion: Int
    public let model: UInt8
    public let logBaseAddress: UInt32

    public init(
        serialString: String,
        serial: UInt32,
        firmwareString: String,
        firmwareVersion: Int,
        model: UInt8,
        logBaseAddress: UInt32
    ) {
        self.serialString = serialString
        self.serial = serial
        self.firmwareString = firmwareString
        self.firmwareVersion = firmwareVersion
        self.model = model
        self.logBaseAddress = logBaseAddress
    }
}

/// Downloaded manifest page and its live entries.
public struct BleManifestDownload: Equatable, Sendable {
    public let rawData: Data
    public let dives: [PNFManifestDive]
    public let deletedCount: Int
    public let maxResponseLength: Int

    public init(
        rawData: Data,
        dives: [PNFManifestDive],
        deletedCount: Int,
        maxResponseLength: Int
    ) {
        self.rawData = rawData
        self.dives = dives
        self.deletedCount = deletedCount
        self.maxResponseLength = maxResponseLength
    }
}

/// One fully downloaded, decompressed and parsed dive.
public struct BleDownloadedDive: Equatable, Sendable {
    public let entry: PNFManifestDive
    public let address: UInt32
    public let compressedBlocks: [Data]
    public let pnfData: Data
    public let parsedDive: PNFParsedDive
    public let maxResponseLength: Int

    public init(
        entry: PNFManifestDive,
        address: UInt32,
        compressedBlocks: [Data],
        pnfData: Data,
        parsedDive: PNFParsedDive,
        maxResponseLength: Int
    ) {
        self.entry = entry
        self.address = address
        self.compressedBlocks = compressedBlocks
        self.pnfData = pnfData
        self.parsedDive = parsedDive
        self.maxResponseLength = maxResponseLength
    }
}

/// Why one dive failed while the rest of the session continued.
public enum BleDiveFailureReason: Equatable, Sendable {
    case compression(PNFCompressionError)
    case invalidPNF(PNFError)
}

public struct BleDiveFailure: Equatable, Sendable {
    public let entry: PNFManifestDive
    public let reason: BleDiveFailureReason

    public init(entry: PNFManifestDive, reason: BleDiveFailureReason) {
        self.entry = entry
        self.reason = reason
    }
}

/// Result of a complete manifest-driven download pass.
public struct BleSessionResult: Equatable, Sendable {
    public let device: BleDeviceInfo
    public let manifest: BleManifestDownload
    public let dives: [BleDownloadedDive]
    public let failures: [BleDiveFailure]

    public init(
        device: BleDeviceInfo,
        manifest: BleManifestDownload,
        dives: [BleDownloadedDive],
        failures: [BleDiveFailure]
    ) {
        self.device = device
        self.manifest = manifest
        self.dives = dives
        self.failures = failures
    }
}

/// Manifest-driven incremental dive download over a BLE V1 transport.
public struct BleSession: Sendable {
    private static let manifestAddress: UInt32 = 0xE000_0000
    private static let manifestSize = 0x0600
    private static let diveSize: UInt32 = 0x00FF_FFFF

    public let transport: any BleTransport
    public let configuration: BleSessionConfiguration
    public let observer: (any BleSessionObserver)?

    public init(
        transport: any BleTransport,
        configuration: BleSessionConfiguration = BleSessionConfiguration(),
        observer: (any BleSessionObserver)? = nil
    ) {
        self.transport = transport
        self.configuration = configuration
        self.observer = observer
    }

    /// Reads and validates serial, firmware, model and log-upload descriptor.
    public func fetchDeviceInfo() async throws -> BleDeviceInfo {
        let serialData = try await readDataItem(.serial)
        let (serialString, serial) = try Self.parseSerial(serialData)
        let firmwareData = try await readDataItem(.firmware)
        let (firmwareString, firmwareVersion) = try Self.parseFirmware(firmwareData)
        let modelData = try await readDataItem(.model)
        guard modelData.count == 1 else {
            throw BleV1Error.malformedRDBI(id: BleV1Commands.DataItem.model.rawValue)
        }
        let model = modelData[0]
        guard configuration.supportedModels.contains(model) else {
            throw BleV1Error.unsupportedModel(model)
        }
        let logData = try await readDataItem(.logUpload)
        let logBytes = [UInt8](logData)
        guard logBytes.count == 9 else {
            throw BleV1Error.malformedRDBI(id: BleV1Commands.DataItem.logUpload.rawValue)
        }
        let baseAddress = logBytes[1..<5].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard baseAddress == PNFManifestDive.pnfBaseAddress else {
            throw BleV1Error.unsupportedLogFormat(baseAddress)
        }
        return BleDeviceInfo(
            serialString: serialString,
            serial: serial,
            firmwareString: firmwareString,
            firmwareVersion: firmwareVersion,
            model: model,
            logBaseAddress: baseAddress
        )
    }

    /// Downloads the fixed 1536-byte manifest page, exits the upload, and
    /// parses its live entries, stopping before a known fingerprint.
    public func fetchManifest(stopFingerprint: UInt32? = nil) async throws -> BleManifestDownload {
        let initPayload = try BleV1Commands.uploadInitRequest(
            variant: configuration.uploadInitVariant,
            compressed: false,
            address: Self.manifestAddress,
            size: UInt32(Self.manifestSize)
        )
        let upload = try await request(initPayload) { payload in
            try BleV1Commands.parseUploadInit(payload: payload)
        }

        var rawData = Data()
        var sequence: UInt8 = 1
        while rawData.count < Self.manifestSize {
            let block = try await request(BleV1Commands.blockFetchRequest(sequence: sequence)) { payload in
                try BleV1Commands.parseBlock(
                    payload: payload,
                    expectedSequence: sequence,
                    maxResponseLength: upload.maxResponseLength
                )
            }
            rawData.append(block)
            guard rawData.count <= Self.manifestSize else {
                throw BleV1Error.responseTooLarge(limit: Self.manifestSize, actual: rawData.count)
            }
            sequence = sequence &+ 1
        }

        try await exitUpload()
        let parsed = try PNFManifest.parse(rawData)
        var dives = parsed.dives
        if let stopFingerprint, let index = dives.firstIndex(where: { $0.fingerprint == stopFingerprint }) {
            dives = Array(dives[..<index])
        }
        return BleManifestDownload(
            rawData: rawData,
            dives: dives,
            deletedCount: parsed.deletedCount,
            maxResponseLength: upload.maxResponseLength
        )
    }

    /// Downloads one dive until its LRE stream terminates, then exits the
    /// upload, decompresses and parses the PNF stream.
    public func downloadDive(_ entry: PNFManifestDive, baseAddress: UInt32) async throws -> BleDownloadedDive {
        let address = baseAddress &+ entry.address
        let initPayload = try BleV1Commands.uploadInitRequest(
            variant: configuration.uploadInitVariant,
            compressed: true,
            address: address,
            size: Self.diveSize
        )
        let upload = try await request(initPayload) { payload in
            try BleV1Commands.parseUploadInit(payload: payload)
        }

        var blocks: [Data] = []
        var sequence: UInt8 = 1
        var ended = false
        do {
            while !ended {
                try Task.checkCancellation()
                let block = try await request(BleV1Commands.blockFetchRequest(sequence: sequence)) { payload in
                    try BleV1Commands.parseBlock(
                        payload: payload,
                        expectedSequence: sequence,
                        maxResponseLength: upload.maxResponseLength
                    )
                }
                blocks.append(block)
                ended = try PNFCompression.decodeBlockResult(block).ended
                guard ended || blocks.count < configuration.maxBlocksPerDive else {
                    throw BleV1Error.tooManyBlocks(limit: configuration.maxBlocksPerDive)
                }
                sequence = sequence &+ 1
            }
        } catch let error as PNFCompressionError {
            try await exitUpload()
            throw error
        }

        try await exitUpload()
        let pnfData = try PNFCompression.decompress(blocks)
        let parsedDive = try PNFDecoder.decode(pnfData)
        return BleDownloadedDive(
            entry: entry,
            address: address,
            compressedBlocks: blocks,
            pnfData: pnfData,
            parsedDive: parsedDive,
            maxResponseLength: upload.maxResponseLength
        )
    }

    /// Sends the end-of-session WDBI `0x9020` write. By default no response
    /// is awaited; `configuration.endSessionStrategy` can wait before the
    /// caller closes the link or record the computer's reply (#88).
    ///
    /// This is cleanup, so it bypasses the task's cancellation state: a
    /// cancelled import still has to release the computer, which otherwise
    /// stays in its command state ("Wait Cmnd") until it times out.
    public func endSession() async throws {
        try await send(BleV1Commands.endSessionRequest(), honoringCancellation: false)
        switch configuration.endSessionStrategy {
        case .immediate:
            break
        case let .settle(milliseconds):
            try await Task.sleep(for: .milliseconds(milliseconds))
        case .readReply:
            await recordEndSessionReply()
        }
    }

    /// Reads one reply to the `0x9020` write and records it as a step. A
    /// timeout or NAK is the experiment's answer, so neither is thrown.
    private func recordEndSessionReply() async {
        let command = "end-session reply"
        do {
            var decoder = SlipStreamDecoder()
            while true {
                try Task.checkCancellation()
                let notification = try await transport.read()
                let frames = try decoder.feed(BleSegmentation.stripReadPrefix(notification))
                guard let frame = frames.first else { continue }
                let payload = try BleV1Packet.decodeResponse(frame)
                let id = BleV1Commands.DataItem.endSession.rawValue
                do {
                    try BleV1Commands.parseWDBI(payload: payload, id: id)
                    await observer?.recordStep(
                        BleSessionStep(
                            command: command, outcome: .ok,
                            requestBytes: 0, responseBytes: payload.count, errorCode: nil
                        )
                    )
                } catch {
                    await observer?.recordStep(
                        BleSessionStep(
                            command: command, outcome: .error,
                            requestBytes: 0, responseBytes: payload.count,
                            errorCode: Self.errorCode(for: error)
                        )
                    )
                }
                return
            }
        } catch {
            await observer?.recordStep(
                BleSessionStep(
                    command: command, outcome: .error,
                    requestBytes: 0, responseBytes: 0,
                    errorCode: Self.errorCode(for: error)
                )
            )
        }
    }

    /// Writes the computer's clock (WDBI `0x9030`) and awaits the device
    /// response. A NAK is the device's answer and is not retried.
    public func writeClock(localSeconds: UInt32) async throws {
        let id = BleV1Commands.DataItem.clock.rawValue
        try await request(BleV1Commands.clockWriteRequest(localSeconds: localSeconds)) { payload in
            try BleV1Commands.parseWDBI(payload: payload, id: id)
        }
    }

    /// Runs the whole handshake, manifest download, dive loop and close.
    /// Compression/PNF failures fail only that dive; protocol errors abort.
    public func download() async throws -> BleSessionResult {
        do {
            let device = try await fetchDeviceInfo()
            let manifest = try await fetchManifest(stopFingerprint: configuration.stopFingerprint)
            var dives: [BleDownloadedDive] = []
            var failures: [BleDiveFailure] = []
            for entry in manifest.dives {
                do {
                    let dive = try await downloadDive(entry, baseAddress: device.logBaseAddress)
                    dives.append(dive)
                } catch let error as PNFCompressionError {
                    failures.append(BleDiveFailure(entry: entry, reason: .compression(error)))
                } catch let error as PNFError {
                    failures.append(BleDiveFailure(entry: entry, reason: .invalidPNF(error)))
                }
            }
            try await endSession()
            await transport.close()
            return BleSessionResult(device: device, manifest: manifest, dives: dives, failures: failures)
        } catch {
            await transport.close()
            throw error
        }
    }

    private func readDataItem(_ item: BleV1Commands.DataItem) async throws -> Data {
        let id = item.rawValue
        let payload = BleV1Commands.rdbiRequest(id: id)
        return try await request(payload) { response in
            try BleV1Commands.parseRDBI(payload: response, id: id)
        }
    }

    private func exitUpload() async throws {
        try await request(BleV1Commands.uploadExitRequest()) { payload in
            try BleV1Commands.parseUploadExit(payload: payload)
        }
    }

    private func request<T>(
        _ payload: Data,
        parse: (Data) throws -> T
    ) async throws -> T {
        let command = Self.commandDescription(payload)
        do {
            let (value, responseBytes) = try await withRetries { () -> (T, Int) in
                try Task.checkCancellation()
                let packet = try BleV1Packet.encodeRequest(payload: payload)
                let writes = try BleSegmentation.encodeWrites(frame: SLIP.encode(packet))
                for chunk in writes {
                    try await transport.write(chunk)
                }

                var decoder = SlipStreamDecoder()
                while true {
                    try Task.checkCancellation()
                    let notification = try await transport.read()
                    let frames = try decoder.feed(BleSegmentation.stripReadPrefix(notification))
                    if let frame = frames.first {
                        let responsePayload = try BleV1Packet.decodeResponse(frame)
                        let parsed = try parse(responsePayload)
                        return (parsed, responsePayload.count)
                    }
                }
            }
            await observer?.recordStep(
                BleSessionStep(
                    command: command,
                    outcome: .ok,
                    requestBytes: payload.count,
                    responseBytes: responseBytes,
                    errorCode: nil
                )
            )
            return value
        } catch {
            await observer?.recordStep(
                BleSessionStep(
                    command: command,
                    outcome: .error,
                    requestBytes: payload.count,
                    responseBytes: 0,
                    errorCode: Self.errorCode(for: error)
                )
            )
            throw error
        }
    }

    private func send(_ payload: Data, honoringCancellation: Bool = true) async throws {
        let command = Self.commandDescription(payload)
        do {
            try await withRetries(honoringCancellation: honoringCancellation) {
                if honoringCancellation {
                    try Task.checkCancellation()
                }
                let packet = try BleV1Packet.encodeRequest(payload: payload)
                let writes = try BleSegmentation.encodeWrites(frame: SLIP.encode(packet))
                for chunk in writes {
                    try await transport.write(chunk)
                }
            }
            await observer?.recordStep(
                BleSessionStep(
                    command: command,
                    outcome: .ok,
                    requestBytes: payload.count,
                    responseBytes: 0,
                    errorCode: nil
                )
            )
        } catch {
            await observer?.recordStep(
                BleSessionStep(
                    command: command,
                    outcome: .error,
                    requestBytes: payload.count,
                    responseBytes: 0,
                    errorCode: Self.errorCode(for: error)
                )
            )
            throw error
        }
    }

    private static func commandDescription(_ payload: Data) -> String {
        let bytes = [UInt8](payload)
        guard let first = bytes.first else {
            return "unknown"
        }
        switch first {
        case 0x22 where bytes.count >= 3:
            let id = UInt16(bytes[1]) << 8 | UInt16(bytes[2])
            return String(format: "RDBI 0x%04X", id)
        case 0x2E where bytes.count >= 3:
            let id = UInt16(bytes[1]) << 8 | UInt16(bytes[2])
            return String(format: "WDBI 0x%04X", id)
        case 0x35:
            return bytes.count > 1 && bytes[1] == 0x10
                ? "upload-init compressed"
                : "upload-init raw"
        case 0x36:
            return bytes.count > 1 ? "block-fetch \(bytes[1])" : "block-fetch"
        case 0x37:
            return "upload-exit"
        default:
            return String(format: "command 0x%02X", first)
        }
    }

    private static func errorCode(for error: Error) -> String {
        if let bleError = error as? BleV1Error {
            return bleError.diagnosticsCode
        }
        if error is CancellationError {
            return "cancelled"
        }
        if error is SlipError {
            return "slip_error"
        }
        return "error"
    }

    private func withRetries<T>(
        honoringCancellation: Bool = true,
        _ body: () async throws -> T
    ) async throws -> T {
        var retriesUsed = 0
        while true {
            if honoringCancellation {
                try Task.checkCancellation()
            }
            do {
                return try await body()
            } catch BleV1Error.timeout {
                guard retriesUsed < configuration.maxRetries else {
                    throw BleV1Error.timeout
                }
                retriesUsed += 1
            }
        }
    }

    private static func parseSerial(_ data: Data) throws -> (String, UInt32) {
        let trimmed = trimTrailingPadding([UInt8](data))
        guard let string = String(bytes: trimmed, encoding: .ascii),
            string.count == 8,
            string.allSatisfy(\.isHexDigit),
            let value = UInt32(string, radix: 16)
        else {
            throw BleV1Error.malformedRDBI(id: BleV1Commands.DataItem.serial.rawValue)
        }
        return (string, value)
    }

    private static func parseFirmware(_ data: Data) throws -> (String, Int) {
        let trimmed = trimTrailingPadding([UInt8](data))
        guard !trimmed.isEmpty, let string = String(bytes: trimmed, encoding: .ascii) else {
            throw BleV1Error.malformedRDBI(id: BleV1Commands.DataItem.firmware.rawValue)
        }
        let versionBody = string.first == "V" ? String(string.dropFirst()) : string
        var digits = ""
        for character in versionBody {
            guard character.isNumber else {
                break
            }
            digits.append(character)
        }
        guard let version = Int(digits) else {
            throw BleV1Error.malformedRDBI(id: BleV1Commands.DataItem.firmware.rawValue)
        }
        return (string, version)
    }

    private static func trimTrailingPadding(_ bytes: [UInt8]) -> [UInt8] {
        var end = bytes.count
        while end > 0, bytes[end - 1] == 0x00 || bytes[end - 1] == 0x20 {
            end -= 1
        }
        return Array(bytes[..<end])
    }
}
