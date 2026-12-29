import Foundation
import Testing
@testable import GoodDiveImport

@Suite("SLIP framing")
struct SlipFramingTests {
    @Test func encodesObservedRdbiRequestAndDecodesObservedResponse() throws {
        // Observed host→device RDBI serial request and device→host response
        // (research §4.4): prefix + SLIP packet + trailing C0.
        let requestPacket = Data([0xFF, 0x01, 0x04, 0x00, 0x22, 0x80, 0x10])
        let encoded = SLIP.encode(requestPacket)
        #expect(encoded == Data([0xFF, 0x01, 0x04, 0x00, 0x22, 0x80, 0x10, 0xC0]))

        let responseFrame = Data([
            0x01, 0xFF, 0x0C, 0x00, 0x62, 0x80, 0x10,
            0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30,
        ])
        let decoded = try SLIP.decode(encoded + responseFrame + Data([0xC0]))
        #expect(decoded == [requestPacket, responseFrame])
    }

    @Test func escapesC0AndDbInPayload() throws {
        let payload = Data([0x01, 0xC0, 0xDB, 0x02, 0xC0])
        let encoded = SLIP.encode(payload)
        #expect(
            encoded
                == Data([
                    0x01, 0xDB, 0xDC, 0xDB, 0xDD, 0x02, 0xDB, 0xDC, 0xC0,
                ]))
        #expect(try SLIP.decode(encoded) == [payload])
    }

    @Test func acceptsLeadingDuplicateAndTrailingEndBytes() throws {
        let frame = Data([0xFF, 0x01, 0x02, 0x00, 0x37])
        let stream = Data([0xC0, 0xC0]) + SLIP.encode(frame) + Data([0xC0])
        #expect(try SLIP.decode(stream) == [frame])
    }

    @Test func decoderHandlesEscapeAndFrameSplitAcrossChunks() throws {
        let payload = Data([0x10, 0xC0, 0x11, 0xDB, 0x12])
        let encoded = SLIP.encode(payload)
        var decoder = SlipStreamDecoder()
        var frames: [Data] = []
        for byte in encoded {
            frames.append(contentsOf: try decoder.feed(Data([byte])))
        }
        frames.append(contentsOf: try decoder.finish())
        #expect(frames == [payload])
    }

    @Test func rejectsMalformedEscape() {
        #expect(throws: SlipError.malformedEscape(0x00)) {
            _ = try SLIP.decode(Data([0x01, 0xDB, 0x00, 0xC0]))
        }
    }

    @Test func rejectsTruncatedEscapeAndMissingEnd() {
        #expect(throws: SlipError.truncatedEscape) {
            _ = try SLIP.decode(Data([0x01, 0xDB]))
        }
        #expect(throws: SlipError.missingEnd) {
            _ = try SLIP.decode(Data([0x01, 0x02]))
        }
    }
}

@Suite("BLE V1 packet and segmentation")
struct SlipSegmentationTests {
    @Test func encodesSingleWriteWithTwoBytePrefix() throws {
        let frame = SLIP.encode(try BleV1Packet.encodeRequest(payload: Data([0x22, 0x80, 0x10])))
        let writes = try BleSegmentation.encodeWrites(frame: frame)
        #expect(writes == [Data([0x01, 0x00, 0xFF, 0x01, 0x04, 0x00, 0x22, 0x80, 0x10, 0xC0])])
    }

    @Test func chunksWritesAtTwentyBytesWith36FrameFirmwarePrefix() throws {
        // 36 frames * 18 SLIP bytes = 648 bytes after the 2-byte prefix.
        let frame = Data(repeating: 0x55, count: 647) + Data([0xC0])
        let writes = try BleSegmentation.encodeWrites(frame: frame)
        #expect(writes.count == 36)
        #expect(writes.allSatisfy { $0.count == 20 })
        #expect(writes.first?.prefix(2) == Data([36, 0]))
        #expect(writes.last?.prefix(2) == Data([36, 35]))
        let reassembled = writes.reduce(into: Data()) { $0.append($1.dropFirst(2)) }
        #expect(reassembled == frame)
    }

    @Test func chunksShortFinalSegmentWithoutPadding() throws {
        let frame = Data(repeating: 0xAA, count: 20) + Data([0xC0])
        let segments = try BleSegmentation.encodeSegments(frame: frame, payloadSize: 18)
        #expect(segments.count == 2)
        #expect(segments[0] == Data([2, 0]) + frame.prefix(18))
        #expect(segments[1] == Data([2, 1]) + frame.dropFirst(18))
        #expect(segments.allSatisfy { $0.count <= 20 })
    }

    @Test func rejectsEmptyOrTooManyFrames() {
        #expect(throws: SlipError.invalidFrameCount(0)) {
            _ = try BleSegmentation.encodeSegments(frame: Data(), payloadSize: 18)
        }
        let tooLong = Data(repeating: 0x55, count: 255 * 18 + 1)
        #expect(throws: SlipError.invalidFrameCount(256)) {
            _ = try BleSegmentation.encodeWrites(frame: tooLong)
        }
    }

    @Test func stripsReadPrefixWithoutValidatingValues() {
        #expect(BleSegmentation.stripReadPrefix(Data([0x02, 0x01, 0xAA, 0xBB])) == Data([0xAA, 0xBB]))
        #expect(BleSegmentation.stripReadPrefix(Data([0x00])) == Data())
    }

    @Test func decodesMultiNotificationResponseIncludingEscapedBytes() throws {
        let payload = Data([0x76, 0x01]) + Data((0..<144).map { UInt8(($0 * 7) & 0xFF) })
        let packet = Self.devicePacket(payload: payload)
        let frame = SLIP.encode(packet)
        let notifications = try BleSegmentation.encodeSegments(frame: frame, payloadSize: 75)
        #expect(notifications.count > 1)

        var decoder = SlipStreamDecoder()
        var frames: [Data] = []
        for notification in notifications {
            #expect(notification.first == UInt8(notifications.count))
            frames.append(contentsOf: try decoder.feed(BleSegmentation.stripReadPrefix(notification)))
        }
        #expect(frames == [packet])
    }

    @Test func encodesAndValidatesV1PacketHeaderAndLength() throws {
        let payload = Data(repeating: 0x11, count: 254)
        let packet = try BleV1Packet.encodeRequest(payload: payload)
        #expect(packet.prefix(4) == Data([0xFF, 0x01, 0xFF, 0x00]))
        #expect(packet.count == 258)
        #expect(try BleV1Packet.decodeResponse(Self.devicePacket(payload: Data([0x77, 0x00]))) == Data([0x77, 0x00]))

        #expect(throws: BleV1Error.invalidRequestPayload) {
            _ = try BleV1Packet.encodeRequest(payload: Data())
        }
        #expect(throws: BleV1Error.invalidRequestPayload) {
            _ = try BleV1Packet.encodeRequest(payload: Data(repeating: 0, count: 255))
        }
        #expect(throws: BleV1Error.invalidResponseHeader) {
            _ = try BleV1Packet.decodeResponse(Data([0x01, 0xFE, 0x03, 0x00, 0x77]))
        }
        #expect(throws: BleV1Error.invalidResponseHeader) {
            _ = try BleV1Packet.decodeResponse(Data([0x01, 0xFF, 0x03, 0x01, 0x77]))
        }
        #expect(throws: BleV1Error.invalidResponseHeader) {
            _ = try BleV1Packet.decodeResponse(Data([0x01, 0xFF, 0x03]))
        }
        #expect(throws: BleV1Error.responseLengthMismatch(expected: 2, actual: 1)) {
            _ = try BleV1Packet.decodeResponse(Data([0x01, 0xFF, 0x03, 0x00, 0x77]))
        }
        #expect(throws: BleV1Error.emptyResponsePayload) {
            _ = try BleV1Packet.decodeResponse(Data([0x01, 0xFF, 0x01, 0x00]))
        }
    }

    @Test func encodesCommandsForBothUploadInitVariants() throws {
        #expect(BleV1Commands.rdbiRequest(id: 0x8010) == Data([0x22, 0x80, 0x10]))
        #expect(BleV1Commands.wdbiRequest(id: 0x9020, data: Data([0x00])) == Data([0x2E, 0x90, 0x20, 0x00]))
        #expect(BleV1Commands.endSessionRequest() == Data([0x2E, 0x90, 0x20, 0x00]))
        #expect(BleV1Commands.blockFetchRequest(sequence: 1) == Data([0x36, 0x01]))
        #expect(BleV1Commands.uploadExitRequest() == Data([0x37]))

        let manifestObserved = try BleV1Commands.uploadInitRequest(
            variant: .observed,
            compressed: false,
            address: 0xE000_0000,
            size: 0x0006_00
        )
        #expect(manifestObserved == Data([0x35, 0x00, 0x24, 0xE0, 0x00, 0x00, 0x00, 0x06, 0x00]))
        let diveObserved = try BleV1Commands.uploadInitRequest(
            variant: .observed,
            compressed: true,
            address: 0x8017_7220,
            size: 0x00FF_FFFF
        )
        #expect(diveObserved == Data([0x35, 0x10, 0x24, 0x80, 0x17, 0x72, 0x20, 0xFF, 0xFF]))

        let manifestLibDC = try BleV1Commands.uploadInitRequest(
            variant: .libdivecomputer,
            compressed: false,
            address: 0xE000_0000,
            size: 0x0006_00
        )
        #expect(manifestLibDC == Data([0x35, 0x00, 0x34, 0xE0, 0x00, 0x00, 0x00, 0x00, 0x06, 0x00]))
        let diveLibDC = try BleV1Commands.uploadInitRequest(
            variant: .libdivecomputer,
            compressed: true,
            address: 0x800B_CC00,
            size: 0x00FF_FFFF
        )
        #expect(diveLibDC == Data([0x35, 0x10, 0x34, 0x80, 0x0B, 0xCC, 0x00, 0xFF, 0xFF, 0xFF]))
        #expect(throws: BleV1Error.sizeOutOfRange(0x0100_0000)) {
            _ = try BleV1Commands.uploadInitRequest(
                variant: .libdivecomputer,
                compressed: true,
                address: 0,
                size: 0x0100_0000
            )
        }
    }

    @Test func parsesRDBIAndWDBIResponsesAndNAKs() throws {
        let rdbiPayload = Data([0x62, 0x80, 0x10, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30, 0x30])
        #expect(try BleV1Commands.parseRDBI(payload: rdbiPayload, id: 0x8010) == Data("00000000".utf8))
        #expect(try BleV1Commands.parseWDBI(payload: Data([0x6E, 0x90, 0x20]), id: 0x9020) == ())

        #expect(throws: BleV1Error.nak(command: 0x22, code: 0x01)) {
            _ = try BleV1Commands.parseRDBI(payload: Data([0x7F, 0x22, 0x01]), id: 0x8011)
        }
        #expect(throws: BleV1Error.nak(command: 0x2E, code: 0x02)) {
            _ = try BleV1Commands.parseWDBI(payload: Data([0x7F, 0x2E, 0x02]), id: 0x9020)
        }
        #expect(throws: BleV1Error.malformedRDBI(id: 0x8010)) {
            _ = try BleV1Commands.parseRDBI(payload: Data([0x7F, 0x22]), id: 0x8010)
        }
        #expect(throws: BleV1Error.malformedRDBI(id: 0x8010)) {
            _ = try BleV1Commands.parseRDBI(payload: Data([0x62, 0x80]), id: 0x8010)
        }
        #expect(throws: BleV1Error.commandMismatch(expected: 0x62, actual: 0x63)) {
            _ = try BleV1Commands.parseRDBI(payload: Data([0x63, 0x80, 0x10]), id: 0x8010)
        }
        #expect(throws: BleV1Error.dataItemMismatch(expected: 0x8010, actual: 0x8011)) {
            _ = try BleV1Commands.parseRDBI(payload: Data([0x62, 0x80, 0x11]), id: 0x8010)
        }
        #expect(throws: BleV1Error.malformedWDBI(id: 0x9020)) {
            _ = try BleV1Commands.parseWDBI(payload: Data([0x7F, 0x2E]), id: 0x9020)
        }
        #expect(throws: BleV1Error.commandMismatch(expected: 0x6E, actual: 0x6D)) {
            _ = try BleV1Commands.parseWDBI(payload: Data([0x6D, 0x90, 0x20]), id: 0x9020)
        }
        #expect(throws: BleV1Error.dataItemMismatch(expected: 0x9020, actual: 0x9021)) {
            _ = try BleV1Commands.parseWDBI(payload: Data([0x6E, 0x90, 0x21]), id: 0x9020)
        }
        #expect(throws: BleV1Error.malformedWDBI(id: 0x9020)) {
            _ = try BleV1Commands.parseWDBI(payload: Data([0x6E, 0x90, 0x20, 0x00]), id: 0x9020)
        }
    }

    @Test func parsesUploadInitBlockAndExitResponsesDefensively() throws {
        #expect(
            try BleV1Commands.parseUploadInit(payload: Data([0x75, 0x10, 0x82]))
                == BleUploadInitResponse(maxResponseLength: 130))
        #expect(
            try BleV1Commands.parseUploadInit(payload: Data([0x75, 0x20, 0x01, 0x00]))
                == BleUploadInitResponse(maxResponseLength: 256))
        #expect(throws: BleV1Error.invalidUploadInitResponse) {
            _ = try BleV1Commands.parseUploadInit(payload: Data())
        }
        #expect(throws: BleV1Error.invalidUploadInitResponse) {
            _ = try BleV1Commands.parseUploadInit(payload: Data([0x75]))
        }
        #expect(throws: BleV1Error.commandMismatch(expected: 0x75, actual: 0x74)) {
            _ = try BleV1Commands.parseUploadInit(payload: Data([0x74, 0x10, 0x82]))
        }
        #expect(throws: BleV1Error.invalidUploadInitResponse) {
            _ = try BleV1Commands.parseUploadInit(payload: Data([0x75, 0x00, 0x82]))
        }
        #expect(throws: BleV1Error.invalidUploadInitResponse) {
            _ = try BleV1Commands.parseUploadInit(payload: Data([0x75, 0x50, 0x01, 0x00, 0x00, 0x00]))
        }
        #expect(throws: BleV1Error.invalidUploadInitResponse) {
            _ = try BleV1Commands.parseUploadInit(payload: Data([0x75, 0x10, 0x82, 0x00]))
        }
        #expect(throws: BleV1Error.invalidUploadInitResponse) {
            _ = try BleV1Commands.parseUploadInit(payload: Data([0x75, 0x10, 0x02]))
        }

        #expect(
            try BleV1Commands.parseBlock(
                payload: Data([0x76, 0x01, 0xAA]), expectedSequence: 1, maxResponseLength: 130) == Data([0xAA]))
        #expect(throws: BleV1Error.invalidBlockResponse) {
            _ = try BleV1Commands.parseBlock(
                payload: Data([0x75, 0x01, 0xAA]), expectedSequence: 1, maxResponseLength: 130)
        }
        #expect(throws: BleV1Error.invalidBlockResponse) {
            _ = try BleV1Commands.parseBlock(payload: Data([0x76, 0x01]), expectedSequence: 1, maxResponseLength: 130)
        }
        #expect(throws: BleV1Error.blockNumberMismatch(expected: 1, actual: 2)) {
            _ = try BleV1Commands.parseBlock(
                payload: Data([0x76, 0x02, 0xAA]), expectedSequence: 1, maxResponseLength: 130)
        }
        #expect(throws: BleV1Error.responseTooLarge(limit: 5, actual: 6)) {
            _ = try BleV1Commands.parseBlock(
                payload: Data([0x76, 0x01, 0xAA, 0xBB, 0xCC, 0xDD]), expectedSequence: 1, maxResponseLength: 5)
        }

        #expect(try BleV1Commands.parseUploadExit(payload: Data([0x77, 0x00])) == ())
        #expect(throws: BleV1Error.invalidUploadExitResponse) {
            _ = try BleV1Commands.parseUploadExit(payload: Data([0x77, 0x01]))
        }
        #expect(throws: BleV1Error.invalidUploadExitResponse) {
            _ = try BleV1Commands.parseUploadExit(payload: Data([0x77]))
        }
    }

    static func devicePacket(payload: Data) -> Data {
        Data([0x01, 0xFF, UInt8(payload.count + 1), 0x00]) + payload
    }
}
