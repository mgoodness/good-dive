import Foundation

/// Errors from SLIP framing and BLE frame segmentation.
public enum SlipError: Error, Equatable, Sendable {
    /// An escape byte (`0xDB`) was followed by a byte other than `0xDC` or
    /// `0xDD`.
    case malformedEscape(UInt8)
    /// The stream ended while an escape byte was pending.
    case truncatedEscape
    /// The stream ended with payload bytes that were never terminated by a
    /// SLIP END byte.
    case missingEnd
    /// A frame could not be split into 1...255 BLE segments.
    case invalidFrameCount(Int)
}

/// Serial Line Internet Protocol framing used by the Shearwater BLE serial
/// transport (END `C0`, ESC `DB`, ESC_END `DC`, ESC_ESC `DD`).
public enum SLIP {
    public static let end: UInt8 = 0xC0
    public static let esc: UInt8 = 0xDB
    public static let escEnd: UInt8 = 0xDC
    public static let escEsc: UInt8 = 0xDD

    /// Escapes a frame payload and appends the trailing SLIP END byte.
    public static func encode(_ frame: Data) -> Data {
        var output: [UInt8] = []
        output.reserveCapacity(frame.count + 1)
        for byte in frame {
            switch byte {
            case end:
                output.append(esc)
                output.append(escEnd)
            case esc:
                output.append(esc)
                output.append(escEsc)
            default:
                output.append(byte)
            }
        }
        output.append(end)
        return Data(output)
    }

    /// Decodes one complete SLIP stream into its frames.
    public static func decode(_ stream: Data) throws -> [Data] {
        var decoder = SlipStreamDecoder()
        var frames = try decoder.feed(stream)
        frames.append(contentsOf: try decoder.finish())
        return frames
    }
}

/// Incremental SLIP stream decoder that can be fed one GATT notification at a
/// time. Complete frames are emitted when a SLIP END byte arrives.
public struct SlipStreamDecoder: Sendable {
    private var current: [UInt8] = []
    private var escaping = false

    public init() {}

    /// Feeds bytes from the SLIP stream and returns any frames completed by
    /// them.
    public mutating func feed(_ bytes: Data) throws -> [Data] {
        var frames: [Data] = []
        for byte in bytes {
            if escaping {
                escaping = false
                switch byte {
                case SLIP.escEnd:
                    current.append(SLIP.end)
                case SLIP.escEsc:
                    current.append(SLIP.esc)
                default:
                    throw SlipError.malformedEscape(byte)
                }
            } else if byte == SLIP.esc {
                escaping = true
            } else if byte == SLIP.end {
                if !current.isEmpty {
                    frames.append(Data(current))
                    current.removeAll(keepingCapacity: true)
                }
            } else {
                current.append(byte)
            }
        }
        return frames
    }

    /// Validates that the stream did not end mid-escape or mid-frame.
    public mutating func finish() throws -> [Data] {
        if escaping {
            throw SlipError.truncatedEscape
        }
        if !current.isEmpty {
            throw SlipError.missingEnd
        }
        return []
    }
}

/// Two-byte V1 BLE segmentation prefix `(total frames, frame index)` and the
/// 20-byte GATT write chunking used for every host→device write.
public enum BleSegmentation {
    /// Minimum ATT payload: 2-byte segmentation prefix + 18 SLIP bytes.
    public static let writePayloadSize = 18
    public static let writeChunkSize = 20

    /// Splits a SLIP-encoded frame into prefixed BLE segments, each at most
    /// `payloadSize + 2` bytes.
    public static func encodeSegments(frame: Data, payloadSize: Int) throws -> [Data] {
        let total = (frame.count + payloadSize - 1) / payloadSize
        guard total > 0, total <= 255 else {
            throw SlipError.invalidFrameCount(total)
        }

        let bytes = [UInt8](frame)
        var segments: [Data] = []
        segments.reserveCapacity(total)
        for index in 0..<total {
            let start = index * payloadSize
            let end = min(start + payloadSize, bytes.count)
            var segment: [UInt8] = [UInt8(total), UInt8(index)]
            segment.append(contentsOf: bytes[start..<end])
            segments.append(Data(segment))
        }
        return segments
    }

    /// Splits a SLIP-encoded frame into 20-byte GATT writes (2 prefix + 18
    /// SLIP bytes).
    public static func encodeWrites(frame: Data) throws -> [Data] {
        try encodeSegments(frame: frame, payloadSize: writePayloadSize)
    }

    /// Removes the two-byte segmentation prefix from a device notification.
    /// Read prefixes are not validated; the SLIP END byte delimits frames.
    public static func stripReadPrefix(_ notification: Data) -> Data {
        Data(notification.dropFirst(2))
    }
}
