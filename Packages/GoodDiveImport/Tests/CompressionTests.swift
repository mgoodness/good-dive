import Foundation
import Testing
@testable import GoodDiveImport

@Suite("Compression")
struct CompressionTests {
    // Eight hand-packed 9-bit tokens (MSB-first): literal "A", zero-run 3,
    // literal "B", end-of-stream, then zero padding tokens.
    private let literalAndRunBlock = Data([
        0xA0, 0x80, 0xE8, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00,
    ])

    @Test func decodesLiteralsAndZeroRunsFromNineBitTokens() throws {
        let output = try PNFCompression.decodeBlock(literalAndRunBlock)
        #expect(output == Data([0x41, 0x00, 0x00, 0x00, 0x42]))
    }

    @Test func decodesMaximumZeroRunAndZeroLiteral() throws {
        // Tokens: literal 0xFF, zero-run 255, literal 0x00, end.
        let block = Data([
            0xFF, 0xBF, 0xE0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        ])
        let output = try PNFCompression.decodeBlock(block)
        #expect(output.count == 257)
        #expect(output.first == 0xFF)
        #expect(output.dropFirst().allSatisfy { $0 == 0 })
    }

    @Test func endOfStreamStopsDecodingAndIgnoredTrailingTokens() throws {
        // First token is end-of-stream; remaining tokens would add data.
        let bits = [0x000, 0x141, 0x141, 0x141, 0x000, 0x000, 0x000, 0x000]
        let block = Self.pack(bits)
        #expect(try PNFCompression.decodeBlock(block).isEmpty)
    }

    @Test func decodeBlockReportsWhetherEndOfStreamWasSeen() throws {
        let terminal = try PNFCompression.decodeBlockResult(literalAndRunBlock)
        #expect(terminal.data == Data([0x41, 0x00, 0x00, 0x00, 0x42]))
        #expect(terminal.ended)

        let continuation = Self.pack([0x141, 0x142, 0x143, 0x144, 0x145, 0x146, 0x147, 0x148])
        let partial = try PNFCompression.decodeBlockResult(continuation)
        #expect(partial.data == Data("ABCDEFGH".utf8))
        #expect(!partial.ended)
    }

    @Test func concatenatesNonTerminatedBlocksUntilEndOfStream() throws {
        // Block 1: literal "A" then literal "B" (no terminator), padded with
        // additional literals so it is a whole number of 9-bit tokens.
        let block1 = Self.pack([0x141, 0x142, 0x143, 0x144, 0x145, 0x146, 0x147, 0x148])
        // Block 2: zero-run 2 then terminator.
        let block2 = Self.pack([0x002, 0x000, 0x000, 0x000, 0x000, 0x000, 0x000, 0x000])
        let output = try PNFCompression.decodeLRE([block1, block2])
        #expect(output == Data("ABCDEFGH".utf8) + Data([0, 0]))
    }

    @Test func rejectsBlockWhoseBitCountIsNotMultipleOfNine() {
        #expect(throws: PNFCompressionError.bitCountNotMultipleOfNine(blockIndex: 0, byteCount: 1)) {
            try PNFCompression.decodeBlock(Data([0x00]))
        }
    }

    @Test func rejectsLaterBlockWithBadBitCount() {
        let good = Self.pack([0x141, 0x142, 0x143, 0x144, 0x145, 0x146, 0x147, 0x148])
        #expect(throws: PNFCompressionError.bitCountNotMultipleOfNine(blockIndex: 1, byteCount: 2)) {
            try PNFCompression.decodeLRE([good, Data([0x00, 0x00])])
        }
    }

    @Test func xorDeltaAppliesToBytesAfterFirst32() {
        var plain = [UInt8](repeating: 0, count: 64)
        for index in 0..<64 {
            plain[index] = UInt8((index * 7 + 3) & 0xFF)
        }
        let encoded = PNFCompression.removeXORDelta(Data(plain))
        for index in 32..<64 {
            #expect(encoded[index] == (plain[index] ^ plain[index - 32]))
        }
        #expect(Array(encoded[0..<32]) == Array(plain[0..<32]))

        let decoded = PNFCompression.applyXORDelta(encoded)
        #expect(Array(decoded) == plain)
    }

    @Test func compressAndDecompressRoundTripAcrossBlocks() throws {
        // 256 bytes: pattern with zero runs long enough to split across
        // blocks, non-zero literals, and a trailing zero run.
        var data = Data()
        for index in 0..<256 {
            switch index {
            case 0..<16: data.append(UInt8(index))
            case 16..<96: data.append(0)
            case 96..<160: data.append(UInt8((index * 13) & 0xFF))
            case 160..<256: data.append(0)
            default: break
            }
        }
        // Ensure PNF stream length is a multiple of 32 bytes.
        let blocks = PNFCompression.compress(data, maxTokensPerBlock: 16)
        #expect(blocks.count > 1)
        #expect(blocks.allSatisfy { $0.count % 9 == 0 })
        let decoded = try PNFCompression.decompress(blocks)
        #expect(decoded == data)
    }

    @Test func compressRoundTripForArbitraryBytes() throws {
        let data = Data((0..<128).map { UInt8(($0 * 37 + 11) & 0xFF) })
        let blocks = PNFCompression.compress(data)
        #expect(try PNFCompression.decompress(blocks) == data)
    }

    @Test func decompressRejectsLengthNotMultipleOf32() {
        let blocks = PNFCompression.compress(Data([1, 2, 3, 4]))
        #expect(throws: PNFCompressionError.invalidOutputLength(4)) {
            try PNFCompression.decompress(blocks)
        }
    }

    @Test func decompressRejectsEmptyOutput() {
        let emptyBlock = Self.pack([0x000, 0, 0, 0, 0, 0, 0, 0])
        #expect(throws: PNFCompressionError.emptyOutput) {
            try PNFCompression.decompress([emptyBlock])
        }
    }

    @Test func compressSplitsZeroRunsLongerThan255() throws {
        var bytes: [UInt8] = [0xFF]
        bytes.append(contentsOf: repeatElement(0, count: 600))
        bytes.append(0xAA)
        bytes.append(contentsOf: repeatElement(0, count: 70))
        #expect(bytes.count % 32 == 0)
        let blocks = PNFCompression.compress(Data(bytes))
        #expect(blocks.allSatisfy { $0.count % 9 == 0 })
        #expect(Array(try PNFCompression.decompress(blocks)) == bytes)
    }

    @Test func decompressRoundTripsObservedShapedStreamWithLongZeroRuns() throws {
        var plain = [UInt8](repeating: 0, count: 320)
        plain[0] = 0x10
        plain[31] = 0xFF
        plain[32] = 0x11
        plain[100] = 0x7E
        plain[319] = 0xAA
        let blocks = PNFCompression.compress(Data(plain))
        let decoded = try PNFCompression.decompress(blocks)
        #expect(Array(decoded) == plain)
    }

    /// Packs 9-bit values MSB-first into bytes. Test helper, independent of
    /// the production decoder.
    private static func pack(_ tokens: [Int]) -> Data {
        precondition(tokens.count % 8 == 0)
        var bytes: [UInt8] = []
        var accumulator = 0
        var bitCount = 0
        for token in tokens {
            accumulator = (accumulator << 9) | (token & 0x1FF)
            bitCount += 9
            while bitCount >= 8 {
                bitCount -= 8
                bytes.append(UInt8((accumulator >> bitCount) & 0xFF))
                accumulator &= (1 << bitCount) - 1
            }
        }
        precondition(bitCount == 0)
        return Data(bytes)
    }
}
