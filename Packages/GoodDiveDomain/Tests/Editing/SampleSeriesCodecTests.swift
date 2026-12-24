import Foundation
import Testing
import GoodDiveDomain

@Suite("Sample series codec")
struct SampleSeriesCodecTests {
    @Test("chunks round-trip across multiple payload boundaries and preserve order")
    func multiChunkRoundTrip() throws {
        let samples = (0..<12).map { index in
            DiveSample(
                timeMilliseconds: Int64(index) * 10_000,
                depth: Depth(millimetres: Int64(index) * 100)
            )
        }
        let recordID = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!
        let chunks = try SampleSeriesCodec.encode(samples, sourceRecordID: recordID, chunkSize: 37)
        #expect(chunks.count > 1)
        #expect(chunks.map(\.chunkIndex) == Array(0..<chunks.count))
        #expect(try SampleSeriesCodec.decode(chunks.reversed()) == samples)
    }

    @Test("empty series decode and codec errors")
    func emptyAndErrors() throws {
        #expect(try SampleSeriesCodec.decode([]) == [])
        let recordID = UUID(uuidString: "00000000-0000-0000-0000-000000000099")!
        let encodedEmpty = try SampleSeriesCodec.encode([], sourceRecordID: recordID)
        #expect(try SampleSeriesCodec.decode(encodedEmpty) == [])

        let gap = [
            SampleChunk(sourceRecordID: recordID, chunkIndex: 1, payload: Data())
        ]
        #expect(throws: SampleSeriesCodecError.nonContiguousChunks(expected: 0, actual: 1)) {
            _ = try SampleSeriesCodec.decode(gap)
        }
        let invalid = [
            SampleChunk(sourceRecordID: recordID, chunkIndex: 0, payload: Data("bad".utf8))
        ]
        #expect(throws: SampleSeriesCodecError.invalidPayload) {
            _ = try SampleSeriesCodec.decode(invalid)
        }
    }

    @Test("sample chunk payloads are compressed data and report a format magic")
    func compressedPayloads() throws {
        let samples = (0..<40).map { index in
            DiveSample(
                timeMilliseconds: Int64(index) * 10_000,
                depth: Depth(millimetres: Int64(index % 8) * 1_250),
                gasSupplyPressures: [
                    GasSupplyPressureSample(
                        tankSlot: .t1,
                        reading: .pressure(Pressure(millibars: 200_000 - Int64(index) * 500), battery: .normal)
                    )
                ]
            )
        }
        let recordID = UUID()
        let chunks = try SampleSeriesCodec.encode(samples, sourceRecordID: recordID)
        let payload = chunks.reduce(into: Data()) { $0.append($1.payload) }
        #expect(Array(payload.prefix(4)) == [0x47, 0x44, 0x43, 0x01])
        #expect(payload.count < (try JSONEncoder().encode(samples)).count)
        #expect(try SampleSeriesCodec.decode(chunks) == samples)

        let compressed = SamplePayloadCodec.compress(Data("abcdabcdabcdabcd".utf8))
        #expect(try SamplePayloadCodec.decompress(compressed) == Data("abcdabcdabcdabcd".utf8))
        #expect(throws: SampleSeriesCodecError.invalidPayload) {
            _ = try SamplePayloadCodec.decompress(Data("not-compressed".utf8))
        }
    }
}
