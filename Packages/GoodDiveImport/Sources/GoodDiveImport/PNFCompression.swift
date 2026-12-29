import Foundation

/// Errors from LRE/XOR decompression.
public enum PNFCompressionError: Error, Equatable, Sendable {
    /// A block's bit count was not a multiple of 9 (its byte count must be a
    /// multiple of 9 bytes).
    case bitCountNotMultipleOfNine(blockIndex: Int, byteCount: Int)
    /// The LRE stream produced no bytes.
    case emptyOutput
    /// The decompressed result was not a multiple of the 32-byte PNF record
    /// size.
    case invalidOutputLength(Int)
}

/// Result of decoding one LRE block, including whether the end-of-stream
/// token was seen (so a caller fetching blocks can stop fetching).
public struct PNFLREDecodeResult: Equatable, Sendable {
    public let data: Data
    public let ended: Bool

    public init(data: Data, ended: Bool) {
        self.data = data
        self.ended = ended
    }
}

/// Pure-Swift implementation of the Shearwater PNF LRE and XOR-delta
/// compression layers.
///
/// Each transfer block is an independent stream of 9-bit values, MSB-first:
/// bit 8 set emits the low 8 bits as a literal byte; value `1...255` emits
/// that many zero bytes; value `0` ends the compressed stream. After all
/// blocks are expanded, the XOR delta (`data[i] ^= data[i - 32]` for
/// `i >= 32`) is applied to the concatenated buffer.
public enum PNFCompression {
    /// Decodes a single LRE block (no XOR delta). Stops at the first
    /// end-of-stream token.
    public static func decodeBlock(_ block: Data) throws -> Data {
        try decodeBlockResult(block).data
    }

    /// Decodes a single LRE block and reports whether the end-of-stream
    /// token was present. Callers fetching blocks incrementally stop when
    /// `ended` is true.
    public static func decodeBlockResult(_ block: Data) throws -> PNFLREDecodeResult {
        let decoded = try decode(block: block, blockIndex: 0)
        return PNFLREDecodeResult(data: Data(decoded.bytes), ended: decoded.ended)
    }

    /// Decodes one or more LRE blocks into a single concatenated buffer, with
    /// no XOR delta applied. Decoding stops at the first end-of-stream token,
    /// matching the device's stop-fetching behaviour.
    public static func decodeLRE(_ blocks: [Data]) throws -> Data {
        var output: [UInt8] = []
        for (index, block) in blocks.enumerated() {
            let decoded = try decode(block: block, blockIndex: index)
            output.append(contentsOf: decoded.bytes)
            if decoded.ended {
                break
            }
        }
        return Data(output)
    }

    /// Expands the LRE blocks, applies the XOR delta, and verifies the
    /// result is a non-empty multiple of the 32-byte PNF record size.
    public static func decompress(_ blocks: [Data]) throws -> Data {
        let decoded = applyXORDelta(try decodeLRE(blocks))
        guard !decoded.isEmpty else {
            throw PNFCompressionError.emptyOutput
        }
        guard decoded.count % 32 == 0 else {
            throw PNFCompressionError.invalidOutputLength(decoded.count)
        }
        return decoded
    }

    /// Applies the forward XOR delta used after LRE expansion:
    /// `data[i] ^= data[i - 32]` for `i >= 32`.
    public static func applyXORDelta(_ data: Data) -> Data {
        var bytes = Array(data)
        guard bytes.count > 32 else {
            return Data(bytes)
        }
        for index in 32..<bytes.count {
            bytes[index] ^= bytes[index - 32]
        }
        return Data(bytes)
    }

    /// Inverse of ``applyXORDelta(_:)``: produces the encoded buffer whose
    /// forward XOR delta equals `data`.
    public static func removeXORDelta(_ data: Data) -> Data {
        var bytes = Array(data)
        guard bytes.count > 32 else {
            return Data(bytes)
        }
        for index in stride(from: bytes.count - 1, through: 32, by: -1) {
            bytes[index] ^= bytes[index - 32]
        }
        return Data(bytes)
    }

    /// Compresses a PNF stream into LRE blocks (XOR delta + 9-bit tokens),
    /// with each block holding at most `maxTokensPerBlock` tokens (rounded
    /// down to a multiple of 8 tokens so every block occupies whole bytes).
    public static func compress(_ data: Data, maxTokensPerBlock: Int = 128) -> [Data] {
        let encoded = removeXORDelta(data)
        var tokens: [Int] = []
        var zeroRun = 0
        for byte in encoded {
            if byte == 0 {
                zeroRun += 1
                if zeroRun == 255 {
                    tokens.append(255)
                    zeroRun = 0
                }
            } else {
                if zeroRun > 0 {
                    tokens.append(zeroRun)
                    zeroRun = 0
                }
                tokens.append(0x100 | Int(byte))
            }
        }
        if zeroRun > 0 {
            tokens.append(zeroRun)
        }
        tokens.append(0)  // end-of-stream

        let blockTokenLimit = max(8, (maxTokensPerBlock / 8) * 8)
        var blocks: [Data] = []
        var cursor = 0
        while cursor < tokens.count {
            let remaining = tokens.count - cursor
            if remaining <= blockTokenLimit {
                var chunk = Array(tokens[cursor...])
                let padding = (8 - chunk.count % 8) % 8
                if padding > 0 {
                    chunk.append(contentsOf: repeatElement(0, count: padding))
                }
                blocks.append(pack(chunk))
                cursor = tokens.count
            } else {
                let chunk = Array(tokens[cursor..<(cursor + blockTokenLimit)])
                blocks.append(pack(chunk))
                cursor += blockTokenLimit
            }
        }
        return blocks
    }

    private static func decode(block: Data, blockIndex: Int) throws -> (bytes: [UInt8], ended: Bool) {
        let byteCount = block.count
        guard byteCount * 8 % 9 == 0 else {
            throw PNFCompressionError.bitCountNotMultipleOfNine(
                blockIndex: blockIndex,
                byteCount: byteCount
            )
        }

        var output: [UInt8] = []
        var accumulator: UInt32 = 0
        var bufferedBits = 0
        for byte in block {
            accumulator = (accumulator << 8) | UInt32(byte)
            bufferedBits += 8
            while bufferedBits >= 9 {
                bufferedBits -= 9
                let value = Int((accumulator >> UInt32(bufferedBits)) & 0x1FF)
                if bufferedBits == 0 {
                    accumulator = 0
                } else {
                    accumulator &= (UInt32(1) << UInt32(bufferedBits)) - 1
                }
                if value & 0x100 != 0 {
                    output.append(UInt8(value & 0xFF))
                } else if value == 0 {
                    return (output, true)
                } else {
                    output.append(contentsOf: repeatElement(0, count: value))
                }
            }
        }
        return (output, false)
    }

    private static func pack(_ tokens: [Int]) -> Data {
        var bytes: [UInt8] = []
        var accumulator: UInt32 = 0
        var bufferedBits = 0
        for token in tokens {
            accumulator = (accumulator << 9) | UInt32(token & 0x1FF)
            bufferedBits += 9
            while bufferedBits >= 8 {
                bufferedBits -= 8
                bytes.append(UInt8((accumulator >> UInt32(bufferedBits)) & 0xFF))
                if bufferedBits == 0 {
                    accumulator = 0
                } else {
                    accumulator &= (UInt32(1) << UInt32(bufferedBits)) - 1
                }
            }
        }
        return Data(bytes)
    }
}
