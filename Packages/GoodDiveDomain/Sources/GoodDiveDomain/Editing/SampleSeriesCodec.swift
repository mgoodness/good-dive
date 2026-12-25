import Foundation

/// Errors from encoding or decoding a source record's sample chunks.
public enum SampleSeriesCodecError: Error, Equatable, Sendable {
    case nonContiguousChunks(expected: Int, actual: Int)
    case invalidPayload
}

/// Compresses sample payloads before they are written to immutable child
/// `SampleChunk` records (SPEC §3). The deterministic LZSS-style codec is pure
/// Swift so packages build identically on Linux and Apple platforms.
public enum SamplePayloadCodec {
    private static let magic: [UInt8] = [0x47, 0x44, 0x43, 0x01] // "GDC" v1
    private static let maxDistance = 255
    private static let maxMatchLength = 18
    private static let minMatchLength = 3

    public static func compress(_ data: Data) -> Data {
        let input = [UInt8](data)
        var output: [UInt8] = []
        output.reserveCapacity(input.count / 2 + 8)
        output.append(contentsOf: magic)
        let count = UInt32(input.count)
        output.append(UInt8((count >> 24) & 0xFF))
        output.append(UInt8((count >> 16) & 0xFF))
        output.append(UInt8((count >> 8) & 0xFF))
        output.append(UInt8(count & 0xFF))
        if input.isEmpty { return Data(output) }

        // Hash chains over 3-byte sequences keep compression linear in practice.
        var head = [Int](repeating: -1, count: 1 << 16)
        var previous = [Int](repeating: -1, count: input.count)

        func hash(_ index: Int) -> Int {
            let a = Int(input[index])
            let b = Int(input[index + 1])
            let c = Int(input[index + 2])
            return ((a &* 31) ^ (b &* 131) ^ c) & 0xFFFF
        }

        var controlIndex = -1
        var controlBit = 8
        var controlByte: UInt8 = 0

        func writeControlBit(_ isMatch: Bool) {
            if controlBit == 8 {
                if controlIndex >= 0 {
                    output[controlIndex] = controlByte
                }
                controlIndex = output.count
                output.append(0)
                controlByte = 0
                controlBit = 0
            }
            if isMatch {
                controlByte |= UInt8(1 << controlBit)
            }
            controlBit += 1
        }

        var position = 0
        while position < input.count {
            var bestLength = 0
            var bestDistance = 0
            if position + minMatchLength <= input.count {
                let key = hash(position)
                var candidate = head[key]
                var chainSteps = 0
                while candidate >= 0,
                      position - candidate <= maxDistance,
                      chainSteps < 64
                {
                    let distance = position - candidate
                    var length = 0
                    let maxLength = min(maxMatchLength, input.count - position)
                    while length < maxLength,
                          input[candidate + length] == input[position + length]
                    {
                        length += 1
                    }
                    if length >= minMatchLength, length > bestLength {
                        bestLength = length
                        bestDistance = distance
                        if length == maxLength { break }
                    }
                    candidate = previous[candidate]
                    chainSteps += 1
                }
                let insertedKey = key
                previous[position] = head[insertedKey]
                head[insertedKey] = position
            }

            if bestLength >= minMatchLength {
                writeControlBit(true)
                let encoded = UInt16((bestLength - minMatchLength) << 12 | bestDistance)
                output.append(UInt8((encoded >> 8) & 0xFF))
                output.append(UInt8(encoded & 0xFF))
                // Add skipped positions to the hash chain.
                for offset in 1..<bestLength where position + offset + minMatchLength <= input.count {
                    let index = position + offset
                    let key = hash(index)
                    previous[index] = head[key]
                    head[key] = index
                }
                position += bestLength
            } else {
                writeControlBit(false)
                output.append(input[position])
                position += 1
            }
        }
        if controlIndex >= 0 {
            output[controlIndex] = controlByte
        }
        return Data(output)
    }

    public static func decompress(_ data: Data) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count >= 8,
              Array(bytes[0..<4]) == magic
        else {
            throw SampleSeriesCodecError.invalidPayload
        }
        let expectedLength =
            Int(bytes[4]) << 24
            | Int(bytes[5]) << 16
            | Int(bytes[6]) << 8
            | Int(bytes[7])
        if expectedLength == 0 { return Data() }
        var output: [UInt8] = []
        output.reserveCapacity(expectedLength)
        var index = 8
        while output.count < expectedLength {
            guard index < bytes.count else {
                throw SampleSeriesCodecError.invalidPayload
            }
            let control = bytes[index]
            index += 1
            for bit in 0..<8 where output.count < expectedLength {
                if control & UInt8(1 << bit) == 0 {
                    guard index < bytes.count else {
                        throw SampleSeriesCodecError.invalidPayload
                    }
                    output.append(bytes[index])
                    index += 1
                } else {
                    guard index + 1 < bytes.count else {
                        throw SampleSeriesCodecError.invalidPayload
                    }
                    let encoded = UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1])
                    index += 2
                    let distance = Int(encoded & 0x0FFF)
                    let length = Int(encoded >> 12) + minMatchLength
                    guard distance > 0, distance <= output.count,
                          output.count + length <= expectedLength
                    else {
                        throw SampleSeriesCodecError.invalidPayload
                    }
                    let start = output.count - distance
                    for offset in 0..<length {
                        output.append(output[start + offset])
                    }
                }
            }
        }
        return Data(output)
    }
}

/// Serialises a dive's immutable sample series into deterministic compressed
/// `SampleChunk` payloads. Shared by import and editing so every source record
/// uses the same chunk format.
public enum SampleSeriesCodec {
    public static let defaultChunkSize = 4_096

    public static func encode(
        _ samples: [DiveSample],
        sourceRecordID: UUID,
        chunkSize: Int = defaultChunkSize
    ) throws -> [SampleChunk] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(samples)
        let data = SamplePayloadCodec.compress(json)
        var chunks: [SampleChunk] = []
        var offset = 0
        var index = 0
        let size = max(1, chunkSize)
        while offset < data.count {
            let end = min(offset + size, data.count)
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
                throw SampleSeriesCodecError.nonContiguousChunks(
                    expected: expected,
                    actual: chunk.chunkIndex
                )
            }
            payload.append(chunk.payload)
        }
        if payload.isEmpty { return [] }
        let json = try SamplePayloadCodec.decompress(payload)
        do {
            return try JSONDecoder().decode([DiveSample].self, from: json)
        } catch {
            throw SampleSeriesCodecError.invalidPayload
        }
    }
}
