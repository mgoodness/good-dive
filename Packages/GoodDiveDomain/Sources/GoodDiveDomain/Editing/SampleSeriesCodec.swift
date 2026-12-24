import Foundation

/// Errors from encoding or decoding a source record's sample chunks.
public enum SampleSeriesCodecError: Error, Equatable, Sendable {
    case nonContiguousChunks(expected: Int, actual: Int)
    case invalidPayload
}

/// Serialises a dive's immutable sample series into deterministic
/// `SampleChunk` payloads. Matches the import pipeline's chunk format so the
/// editing module can decode imported source records without depending on the
/// import package.
public enum SampleSeriesCodec {
    public static let defaultChunkSize = 4_096

    public static func encode(
        _ samples: [DiveSample],
        sourceRecordID: UUID,
        chunkSize: Int = defaultChunkSize
    ) throws -> [SampleChunk] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(samples)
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
        do {
            return try JSONDecoder().decode([DiveSample].self, from: payload)
        } catch {
            throw SampleSeriesCodecError.invalidPayload
        }
    }
}
