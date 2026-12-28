import Foundation

/// Errors from the Shearwater V1 BLE command protocol and session.
public enum BleV1Error: Error, Equatable, Sendable {
    /// A host request payload was empty or exceeded the V1 254-byte maximum.
    case invalidRequestPayload
    /// The device response packet header was not `01 FF <len> 00`.
    case invalidResponseHeader
    /// The response length byte did not match the frame's payload length.
    case responseLengthMismatch(expected: Int, actual: Int)
    /// The response packet carried no payload.
    case emptyResponsePayload
    /// An RDBI response was malformed (bad length, non-ASCII, bad serial hex,
    /// unparsable firmware string, ...).
    case malformedRDBI(id: UInt16)
    /// A WDBI response was malformed.
    case malformedWDBI(id: UInt16)
    /// The device returned a NAK (`7F <command> <code>`).
    case nak(command: UInt8, code: UInt8)
    /// A response carried an unexpected command byte.
    case commandMismatch(expected: UInt8, actual: UInt8)
    /// A response carried a data-item ID other than the one requested.
    case dataItemMismatch(expected: UInt16, actual: UInt16)
    /// The RDBI model identity is not a supported Peregrine TX model.
    case unsupportedModel(UInt8)
    /// The log-upload descriptor did not advertise a PNF base address
    /// (`0x80000000`).
    case unsupportedLogFormat(UInt32)
    /// An upload-init response (`75 ...`) was malformed.
    case invalidUploadInitResponse
    /// An upload-exit response was not exactly `77 00`.
    case invalidUploadExitResponse
    /// A block response (`76 <seq> <data>`) was malformed or empty.
    case invalidBlockResponse
    /// A block response carried a different sequence number than requested.
    case blockNumberMismatch(expected: UInt8, actual: UInt8)
    /// A response exceeded the device-reported maximum response length.
    case responseTooLarge(limit: Int, actual: Int)
    /// A dive transfer exceeded the configured block-count safety limit.
    case tooManyBlocks(limit: Int)
    /// The 3-byte libdivecomputer upload size field overflowed.
    case sizeOutOfRange(UInt32)
    /// The transport timed out waiting for data.
    case timeout
}

/// V1 packet framing: outgoing `FF 01 <len+1> 00 <payload>`, incoming
/// `01 FF <len+1> 00 <payload>`.
public enum BleV1Packet {
    public static let maxPayloadLength = 254

    /// Encodes a host request payload into a V1 packet.
    public static func encodeRequest(payload: Data) throws -> Data {
        guard !payload.isEmpty, payload.count <= maxPayloadLength else {
            throw BleV1Error.invalidRequestPayload
        }
        return Data([0xFF, 0x01, UInt8(payload.count + 1), 0x00]) + payload
    }

    /// Validates a device response V1 packet and returns its payload.
    public static func decodeResponse(_ frame: Data) throws -> Data {
        let bytes = [UInt8](frame)
        guard bytes.count >= 4, bytes[0] == 0x01, bytes[1] == 0xFF, bytes[3] == 0x00 else {
            throw BleV1Error.invalidResponseHeader
        }
        let payload = Data(bytes.dropFirst(4))
        guard !payload.isEmpty else {
            throw BleV1Error.emptyResponsePayload
        }
        let expected = Int(bytes[2]) - 1
        guard payload.count == expected else {
            throw BleV1Error.responseLengthMismatch(expected: expected, actual: payload.count)
        }
        return payload
    }
}

/// V1 command payload encoders and response parsers.
public enum BleV1Commands {
    public enum DataItem: UInt16, Sendable {
        case serial = 0x8010
        case firmware = 0x8011
        case logUpload = 0x8021
        case hardware = 0x8050
        case model = 0x8060
        /// Peregrine TX local wall-clock seconds (4-byte big-endian);
        /// hardware-confirmed for RDBI and WDBI (#81).
        case clock = 0x9030
        case endSession = 0x9020
    }

    /// Upload-init payload shape: captured app/firmware (`0x24` marker +
    /// 2-byte size) or libdivecomputer master (`0x34` marker + 3-byte size).
    public enum UploadInitVariant: String, Equatable, Sendable {
        case observed
        case libdivecomputer
    }

    public static func rdbiRequest(id: UInt16) -> Data {
        Data([0x22, UInt8((id >> 8) & 0xFF), UInt8(id & 0xFF)])
    }

    public static func wdbiRequest(id: UInt16, data: Data = Data()) -> Data {
        Data([0x2E, UInt8((id >> 8) & 0xFF), UInt8(id & 0xFF)]) + data
    }

    public static func endSessionRequest() -> Data {
        wdbiRequest(id: DataItem.endSession.rawValue, data: Data([0x00]))
    }

    /// WDBI `0x9030` clock write: 4-byte big-endian seconds on the local wall
    /// clock (ADR-0015: no zone, no UTC conversion).
    public static func clockWriteRequest(localSeconds: UInt32) -> Data {
        wdbiRequest(
            id: DataItem.clock.rawValue,
            data: Data(bigEndian(localSeconds, byteCount: 4))
        )
    }

    /// Parses the data field of an RDBI `0x9030` response into local
    /// wall-clock seconds.
    public static func parseClock(data: Data) throws -> UInt32 {
        guard data.count == 4 else {
            throw BleV1Error.malformedRDBI(id: DataItem.clock.rawValue)
        }
        return data.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    public static func uploadInitRequest(
        variant: UploadInitVariant,
        compressed: Bool,
        address: UInt32,
        size: UInt32
    ) throws -> Data {
        var bytes: [UInt8] = [0x35, compressed ? 0x10 : 0x00]
        switch variant {
        case .observed:
            bytes.append(0x24)
            bytes.append(contentsOf: bigEndian(address, byteCount: 4))
            bytes.append(contentsOf: bigEndian(min(size, 0xFFFF), byteCount: 2))
        case .libdivecomputer:
            guard size <= 0x00FF_FFFF else {
                throw BleV1Error.sizeOutOfRange(size)
            }
            bytes.append(0x34)
            bytes.append(contentsOf: bigEndian(address, byteCount: 4))
            bytes.append(contentsOf: bigEndian(size, byteCount: 3))
        }
        return Data(bytes)
    }

    public static func blockFetchRequest(sequence: UInt8) -> Data {
        Data([0x36, sequence])
    }

    public static func uploadExitRequest() -> Data {
        Data([0x37])
    }

    /// Parses an RDBI response (`62 <id hi> <id lo> <data>`) or NAK
    /// (`7F 22 <code>`), returning the variable-length data field.
    public static func parseRDBI(payload: Data, id: UInt16) throws -> Data {
        let bytes = [UInt8](payload)
        if bytes.first == 0x7F {
            guard bytes.count == 3, bytes[1] == 0x22 else {
                throw BleV1Error.malformedRDBI(id: id)
            }
            throw BleV1Error.nak(command: 0x22, code: bytes[2])
        }
        guard bytes.count >= 3 else {
            throw BleV1Error.malformedRDBI(id: id)
        }
        guard bytes[0] == 0x62 else {
            throw BleV1Error.commandMismatch(expected: 0x62, actual: bytes[0])
        }
        let actualID = UInt16(bytes[1]) << 8 | UInt16(bytes[2])
        guard actualID == id else {
            throw BleV1Error.dataItemMismatch(expected: id, actual: actualID)
        }
        return Data(bytes.dropFirst(3))
    }

    /// Parses a WDBI response (`6E <id hi> <id lo>`) or NAK (`7F 2E <code>`).
    public static func parseWDBI(payload: Data, id: UInt16) throws {
        let bytes = [UInt8](payload)
        if bytes.first == 0x7F {
            guard bytes.count == 3, bytes[1] == 0x2E else {
                throw BleV1Error.malformedWDBI(id: id)
            }
            throw BleV1Error.nak(command: 0x2E, code: bytes[2])
        }
        guard bytes.count == 3, bytes[0] == 0x6E else {
            if bytes.first != nil, bytes[0] != 0x6E {
                throw BleV1Error.commandMismatch(expected: 0x6E, actual: bytes[0])
            }
            throw BleV1Error.malformedWDBI(id: id)
        }
        let actualID = UInt16(bytes[1]) << 8 | UInt16(bytes[2])
        guard actualID == id else {
            throw BleV1Error.dataItemMismatch(expected: id, actual: actualID)
        }
    }

    /// Parses an upload-init response `75 <n<<4> <max block length: n BE>`.
    public static func parseUploadInit(payload: Data) throws -> BleUploadInitResponse {
        let bytes = [UInt8](payload)
        guard !bytes.isEmpty else {
            throw BleV1Error.invalidUploadInitResponse
        }
        guard bytes[0] == 0x75 else {
            throw BleV1Error.commandMismatch(expected: 0x75, actual: bytes[0])
        }
        guard bytes.count >= 2 else {
            throw BleV1Error.invalidUploadInitResponse
        }
        let byteCount = Int(bytes[1] >> 4)
        guard (1...4).contains(byteCount), bytes.count == 2 + byteCount else {
            throw BleV1Error.invalidUploadInitResponse
        }
        var maxLength = 0
        for byte in bytes[2...] {
            maxLength = (maxLength << 8) | Int(byte)
        }
        guard maxLength >= 3 else {
            throw BleV1Error.invalidUploadInitResponse
        }
        return BleUploadInitResponse(maxResponseLength: maxLength)
    }

    /// Parses a block response `76 <seq> <data>`, enforcing block numbering
    /// and the device-reported maximum response length.
    public static func parseBlock(
        payload: Data,
        expectedSequence: UInt8,
        maxResponseLength: Int
    ) throws -> Data {
        let bytes = [UInt8](payload)
        guard bytes.count >= 3, bytes[0] == 0x76 else {
            throw BleV1Error.invalidBlockResponse
        }
        guard bytes[1] == expectedSequence else {
            throw BleV1Error.blockNumberMismatch(expected: expectedSequence, actual: bytes[1])
        }
        guard bytes.count <= maxResponseLength else {
            throw BleV1Error.responseTooLarge(limit: maxResponseLength, actual: bytes.count)
        }
        return Data(bytes.dropFirst(2))
    }

    /// Parses an upload-exit response; it must be exactly `77 00`.
    public static func parseUploadExit(payload: Data) throws {
        guard payload == Data([0x77, 0x00]) else {
            throw BleV1Error.invalidUploadExitResponse
        }
    }

    private static func bigEndian(_ value: UInt32, byteCount: Int) -> [UInt8] {
        (0..<byteCount).reversed().map { UInt8((value >> UInt32($0 * 8)) & 0xFF) }
    }
}

/// Device-reported upload response size from an upload-init response.
public struct BleUploadInitResponse: Equatable, Sendable {
    /// Maximum response payload length in bytes, including the two-byte
    /// command/sequence header.
    public let maxResponseLength: Int

    public init(maxResponseLength: Int) {
        self.maxResponseLength = maxResponseLength
    }
}
