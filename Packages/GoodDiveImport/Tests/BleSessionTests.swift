import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

private func expectError<E: Error & Equatable>(
    _ expected: E,
    _ operation: () async throws -> Void
) async {
    do {
        try await operation()
        Issue.record("expected \(expected) but operation succeeded")
    } catch let error as E {
        #expect(error == expected)
    } catch {
        Issue.record("expected \(expected), got \(error)")
    }
}

private func notificationEvents(_ responsePayloads: [[UInt8]]) throws -> [FakeBleTransport.Event] {
    try responsePayloads.flatMap { payload -> [FakeBleTransport.Event] in
        let packet = TranscriptGenerator.devicePacket(payload: Data(payload))
        let notifications = try BleSegmentation.encodeSegments(
            frame: SLIP.encode(packet),
            payloadSize: 75
        )
        return notifications.map { .notification($0) }
    }
}

private let defaultSerialResponse: [UInt8] = [0x62, 0x80, 0x10] + Array("00000000".utf8)
private let defaultFirmwareResponse: [UInt8] = [0x62, 0x80, 0x11] + Array("V105 Classic".utf8)
private let defaultModelResponse: [UInt8] = [0x62, 0x80, 0x60, 0x0D]
private let defaultLogUploadResponse: [UInt8] = [
    0x62, 0x80, 0x21, 0x01, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80,
]

private func deviceInfoEvents(
    serial: [UInt8] = defaultSerialResponse,
    firmware: [UInt8] = defaultFirmwareResponse,
    model: [UInt8] = defaultModelResponse,
    logUpload: [UInt8] = defaultLogUploadResponse
) throws -> [FakeBleTransport.Event] {
    try notificationEvents([serial, firmware, model, logUpload])
}

private func manifestEvents(page: Data, maxResponseLength: UInt8 = 0x82) throws -> [FakeBleTransport.Event] {
    var payloads: [[UInt8]] = [[0x75, 0x10, maxResponseLength]]
    let blockCount = page.count / TranscriptGenerator.manifestBlockDataSize
    for index in 0..<blockCount {
        let sequence = UInt8(index + 1)
        let start = index * TranscriptGenerator.manifestBlockDataSize
        let chunk = [UInt8](page[start..<(start + TranscriptGenerator.manifestBlockDataSize)])
        payloads.append([0x76, sequence] + chunk)
    }
    payloads.append([0x77, 0x00])
    return try notificationEvents(payloads)
}

private func diveEvents(
    blocks: [Data],
    maxResponseLength: UInt8 = 0x92,
    includeExit: Bool = true
) throws -> [FakeBleTransport.Event] {
    var payloads: [[UInt8]] = [[0x75, 0x10, maxResponseLength]]
    for (index, block) in blocks.enumerated() {
        let sequence = UInt8(truncatingIfNeeded: index + 1)
        payloads.append([0x76, sequence] + [UInt8](block))
    }
    if includeExit {
        payloads.append([0x77, 0x00])
    }
    return try notificationEvents(payloads)
}

private func transcriptEvents(for exchanges: [TranscriptFixture.Exchange]) -> [FakeBleTransport.Event] {
    exchanges.flatMap { exchange in
        exchange.reads.map { FakeBleTransport.Event.notification(Data(hex: $0)) }
    }
}

private func validTestPNF() -> Data {
    PNFTest.stream(
        PNFTest.baseOpening(logVersion: 17, units: 0, diveMode: 6, aiMode: 0)
            + [PNFTest.sample()]
            + PNFTest.baseClosing()
    )
}

@Suite("BLE session")
struct BleSessionTests {
    @Test func replaysTranscriptCompletingManifestAndTwoDives() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let events = transcriptEvents(for: fixture.exchanges)
        let transport = FakeBleTransport(events: events)
        let session = BleSession(transport: transport)

        let result = try await session.download()

        let writes = await transport.writes
        let expectedWrites = fixture.exchanges.flatMap { $0.writes }.map { Data(hex: $0) }
        #expect(writes == expectedWrites)
        let remaining = await transport.remainingEventCount
        #expect(remaining == 0)
        let closed = await transport.isClosed
        #expect(closed)

        #expect(result.device.serialString == "00000000")
        #expect(result.device.serial == 0)
        #expect(result.device.firmwareString == "V105 Classic")
        #expect(result.device.firmwareVersion == 105)
        #expect(result.device.model == 13)
        #expect(result.device.logBaseAddress == 0x8000_0000)

        #expect(result.manifest.maxResponseLength == 130)
        #expect(result.manifest.dives.count == 2)
        #expect(result.manifest.deletedCount == 0)
        #expect(result.failures.isEmpty)
        #expect(result.dives.count == 2)

        for (index, downloaded) in result.dives.enumerated() {
            #expect(downloaded.maxResponseLength == 146)
            #expect(downloaded.entry == result.manifest.dives[index])
            #expect(downloaded.address == 0x8000_0000 + TranscriptGenerator.relativeAddresses[index])
            let sourcePath = TranscriptGenerator.sourceDivePaths[index]
            let expectedData = try Data(contentsOf: FixtureLoader.importRoot.appendingPathComponent(sourcePath))
            #expect(downloaded.pnfData == expectedData)
            #expect(downloaded.parsedDive.timestampUnix == result.manifest.dives[index].fingerprint)
            #expect(downloaded.parsedDive.serial == 0)
            #expect(downloaded.parsedDive.model == 13)
            #expect(downloaded.compressedBlocks.isEmpty == false)
        }
    }

    @Test func transcriptFixtureMatchesGenerator() throws {
        let generated = try TranscriptGenerator.generate()
        if ProcessInfo.processInfo.environment["GOODDIVE_UPDATE_TRANSCRIPT"] == "1" {
            try FileManager.default.createDirectory(
                at: FixtureLoader.sourceTranscriptsRoot,
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let url = FixtureLoader.sourceTranscriptsRoot.appendingPathComponent("manifest-two-dives.json")
            var data = try encoder.encode(generated)
            data.append(0x0A)
            try data.write(to: url)
            let sidecarURL = FixtureLoader.sourceTranscriptsRoot.appendingPathComponent("manifest-two-dives.sha256")
            try (SHA256.hexDigest(data) + "  manifest-two-dives.json\n")
                .write(to: sidecarURL, atomically: true, encoding: .utf8)
        }
        let committed = try FixtureLoader.loadTranscript()
        #expect(committed == generated)
        #expect(committed.provenance.deviceSerial == "00000000")
        #expect(committed.provenance.timestampOffsetSeconds == -31_622_400)
        #expect(committed.provenance.uploadInitVariant == "observed")
    }

    @Test func fetchDeviceInfoAcceptsPaddedVariableLengthRDBI() async throws {
        let paddedSerial: [UInt8] = [0x62, 0x80, 0x10] + Array("00000000".utf8) + [0x00, 0x00]
        let paddedFirmware: [UInt8] = [0x62, 0x80, 0x11] + Array("V105 Classic".utf8) + [0x00, 0x20]
        let transport = FakeBleTransport(events: try deviceInfoEvents(serial: paddedSerial, firmware: paddedFirmware))
        let session = BleSession(transport: transport)
        let info = try await session.fetchDeviceInfo()
        #expect(info.serialString == "00000000")
        #expect(info.firmwareString == "V105 Classic")
        #expect(info.firmwareVersion == 105)
    }

    @Test func rejectsMalformedRDBIResponsesAndUnsupportedIdentity() async throws {
        let cases: [(name: String, events: [FakeBleTransport.Event], expected: BleV1Error)] = [
            (
                "serial-wrong-id",
                try deviceInfoEvents(serial: [0x62, 0x80, 0x11] + Array("00000000".utf8)),
                .dataItemMismatch(expected: 0x8010, actual: 0x8011)
            ),
            (
                "serial-bad-hex",
                try deviceInfoEvents(serial: [0x62, 0x80, 0x10] + Array("0000000Z".utf8)),
                .malformedRDBI(id: 0x8010)
            ),
            (
                "serial-short",
                try deviceInfoEvents(serial: [0x62, 0x80, 0x10] + Array("0000".utf8)),
                .malformedRDBI(id: 0x8010)
            ),
            (
                "serial-nak",
                try deviceInfoEvents(serial: [0x7F, 0x22, 0x03]),
                .nak(command: 0x22, code: 0x03)
            ),
            (
                "firmware-empty",
                try deviceInfoEvents(firmware: [0x62, 0x80, 0x11]),
                .malformedRDBI(id: 0x8011)
            ),
            (
                "firmware-non-ascii",
                try deviceInfoEvents(firmware: [0x62, 0x80, 0x11, 0xFF]),
                .malformedRDBI(id: 0x8011)
            ),
            (
                "firmware-no-version",
                try deviceInfoEvents(firmware: [0x62, 0x80, 0x11] + Array("Classic".utf8)),
                .malformedRDBI(id: 0x8011)
            ),
            (
                "model-wrong-length",
                try deviceInfoEvents(model: [0x62, 0x80, 0x60, 0x0D, 0x00]),
                .malformedRDBI(id: 0x8060)
            ),
            (
                "model-unsupported",
                try deviceInfoEvents(model: [0x62, 0x80, 0x60, 0x0E]),
                .unsupportedModel(14)
            ),
            (
                "log-upload-wrong-length",
                try deviceInfoEvents(logUpload: [0x62, 0x80, 0x21] + Array(repeating: 0x00, count: 8)),
                .malformedRDBI(id: 0x8021)
            ),
            (
                "log-upload-non-pnf",
                try deviceInfoEvents(logUpload: [
                    0x62, 0x80, 0x21, 0x01, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80,
                ]),
                .unsupportedLogFormat(0xC000_0000)
            ),
        ]
        for testCase in cases {
            let transport = FakeBleTransport(events: testCase.events)
            let session = BleSession(transport: transport)
            await expectError(testCase.expected) {
                _ = try await session.fetchDeviceInfo()
            }
        }
    }

    @Test func retriesTimedOutCommandAndGivesUpAfterBudget() async throws {
        let retryTransport = FakeBleTransport(
            events: [.timeout] + (try deviceInfoEvents())
        )
        let retrySession = BleSession(transport: retryTransport)
        let info = try await retrySession.fetchDeviceInfo()
        #expect(info.serial == 0)
        let writes = await retryTransport.writes
        #expect(writes.count == 5)
        #expect(writes[0] == writes[1])

        let exhaustedTransport = FakeBleTransport(events: [.timeout, .timeout, .timeout])
        let exhaustedSession = BleSession(
            transport: exhaustedTransport,
            configuration: BleSessionConfiguration(maxRetries: 1)
        )
        await expectError(BleV1Error.timeout) {
            _ = try await exhaustedSession.fetchDeviceInfo()
        }
        let exhaustedWrites = await exhaustedTransport.writes
        #expect(exhaustedWrites.count == 2)
    }

    @Test func fetchManifestHonoursMaxBlockSizeAndStopsAtKnownFingerprint() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let manifestExchanges = fixture.exchanges.filter {
            $0.name == "manifest-init" || $0.name.hasPrefix("manifest-block-") || $0.name == "manifest-exit"
        }

        let fullTransport = FakeBleTransport(events: transcriptEvents(for: manifestExchanges))
        let fullSession = BleSession(transport: fullTransport)
        let full = try await fullSession.fetchManifest()
        #expect(full.maxResponseLength == 130)
        #expect(full.rawData.count == 1536)
        #expect(full.dives.count == 2)
        #expect(full.deletedCount == 0)

        let stopTransport = FakeBleTransport(events: transcriptEvents(for: manifestExchanges))
        let stopSession = BleSession(transport: stopTransport)
        let stopped = try await stopSession.fetchManifest(stopFingerprint: full.dives[1].fingerprint)
        #expect(stopped.dives == [full.dives[0]])

        let noneTransport = FakeBleTransport(events: transcriptEvents(for: manifestExchanges))
        let noneSession = BleSession(transport: noneTransport)
        let none = try await noneSession.fetchManifest(stopFingerprint: full.dives[0].fingerprint)
        #expect(none.dives.isEmpty)
    }

    @Test func usesLibdivecomputerUploadInitVariantWhenConfigured() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let manifestExchanges = fixture.exchanges.filter {
            $0.name == "manifest-init" || $0.name.hasPrefix("manifest-block-") || $0.name == "manifest-exit"
        }
        let transport = FakeBleTransport(events: transcriptEvents(for: manifestExchanges))
        let session = BleSession(
            transport: transport,
            configuration: BleSessionConfiguration(uploadInitVariant: .libdivecomputer)
        )
        let manifest = try await session.fetchManifest()
        #expect(manifest.dives.count == 2)
        let writes = await transport.writes
        #expect(writes.count == 14)
        let initPayload = try BleV1Commands.uploadInitRequest(
            variant: .libdivecomputer,
            compressed: false,
            address: 0xE000_0000,
            size: 0x0006_00
        )
        let expectedInitWrite = try BleSegmentation.encodeWrites(
            frame: SLIP.encode(try BleV1Packet.encodeRequest(payload: initPayload))
        )
        #expect([writes[0]] == expectedInitWrite)
    }

    @Test func rejectsBlockNumberMismatchAsProtocolError() async throws {
        var blockPayload: [UInt8] = [0x76, 0x02]
        blockPayload.append(contentsOf: [UInt8](repeating: 0, count: 128))
        let events = try notificationEvents([[0x75, 0x10, 0x82], blockPayload])
        let transport = FakeBleTransport(events: events)
        let session = BleSession(transport: transport)
        await expectError(BleV1Error.blockNumberMismatch(expected: 1, actual: 2)) {
            _ = try await session.fetchManifest()
        }
    }

    @Test func rejectsOversizedBlockResponseBeyondDeviceReportedSize() async throws {
        var oversized: [UInt8] = [0x76, 0x01]
        oversized.append(contentsOf: [UInt8](repeating: 0, count: 145))
        let events = try notificationEvents([[0x75, 0x10, 0x92], oversized])
        let transport = FakeBleTransport(events: events)
        let session = BleSession(transport: transport)
        let entry = PNFManifestDive(fingerprint: 1, address: 0x1000)
        await expectError(BleV1Error.responseTooLarge(limit: 146, actual: 147)) {
            _ = try await session.downloadDive(entry, baseAddress: 0x8000_0000)
        }
    }

    @Test func downloadsDiveHonouringReportedBlockSizeUntilLREEnds() async throws {
        let stream = validTestPNF()
        let blocks = PNFCompression.compress(stream, maxTokensPerBlock: 16)
        #expect(blocks.count > 1)
        let transport = FakeBleTransport(events: try diveEvents(blocks: blocks))
        let session = BleSession(transport: transport)
        let entry = PNFManifestDive(fingerprint: 0x1234_5678, address: 0x0017_7220)
        let downloaded = try await session.downloadDive(entry, baseAddress: 0x8000_0000)
        #expect(downloaded.entry == entry)
        #expect(downloaded.address == 0x8017_7220)
        #expect(downloaded.maxResponseLength == 146)
        #expect(downloaded.compressedBlocks == blocks)
        #expect(downloaded.pnfData == stream)
        let expectedDive = try PNFDecoder.decode(stream)
        #expect(downloaded.parsedDive == expectedDive)
        #expect(expectedDive.samples.count == 1)
    }

    @Test func rejectsDiveExceedingBlockSafetyLimit() async throws {
        let multiBlockData = Data((0..<64).map { UInt8($0 + 1) })
        let blocks = PNFCompression.compress(multiBlockData, maxTokensPerBlock: 8)
        #expect(blocks.count > 1)
        let transport = FakeBleTransport(events: try diveEvents(blocks: Array(blocks.prefix(1)), includeExit: false))
        let session = BleSession(
            transport: transport,
            configuration: BleSessionConfiguration(maxBlocksPerDive: 1)
        )
        let entry = PNFManifestDive(fingerprint: 1, address: 0x1000)
        await expectError(BleV1Error.tooManyBlocks(limit: 1)) {
            _ = try await session.downloadDive(entry, baseAddress: 0x8000_0000)
        }
    }

    @Test func continuesAfterCorruptLREBlockAndRecordsFailure() async throws {
        let entries = [
            PNFManifestDive(fingerprint: 0x1111_1111, address: 0x0000_1000),
            PNFManifestDive(fingerprint: 0x2222_2222, address: 0x0000_2000),
        ]
        let page = TranscriptGenerator.manifestPage(entries: entries)
        let goodStream = validTestPNF()
        let goodBlocks = PNFCompression.compress(goodStream, maxTokensPerBlock: 16)

        var events = try deviceInfoEvents()
        events += try manifestEvents(page: page)
        events += try notificationEvents([
            [0x75, 0x10, 0x92],
            [0x76, 0x01, 0x00],
            [0x77, 0x00],
        ])
        events += try diveEvents(blocks: goodBlocks)

        let transport = FakeBleTransport(events: events)
        let session = BleSession(transport: transport)
        let result = try await session.download()
        #expect(result.dives.count == 1)
        #expect(result.dives[0].entry == entries[1])
        #expect(
            result.failures == [
                BleDiveFailure(
                    entry: entries[0],
                    reason: .compression(.bitCountNotMultipleOfNine(blockIndex: 0, byteCount: 1))
                )
            ])
        let closed = await transport.isClosed
        #expect(closed)
        let writes = await transport.writes
        let endSessionWrite = try BleSegmentation.encodeWrites(
            frame: SLIP.encode(try BleV1Packet.encodeRequest(payload: BleV1Commands.endSessionRequest()))
        )[0]
        #expect(writes.last == endSessionWrite)
    }

    @Test func continuesAfterInvalidPNFAndRecordsFailure() async throws {
        let entry = PNFManifestDive(fingerprint: 0x3333_3333, address: 0x0000_1000)
        let page = TranscriptGenerator.manifestPage(entries: [entry])
        let invalidPNF = Data([0x01]) + Data(count: 31)
        let blocks = PNFCompression.compress(invalidPNF, maxTokensPerBlock: 128)
        let events =
            try deviceInfoEvents()
            + manifestEvents(page: page)
            + diveEvents(blocks: blocks)
        let transport = FakeBleTransport(events: events)
        let session = BleSession(transport: transport)
        let result = try await session.download()
        #expect(result.dives.isEmpty)
        #expect(
            result.failures == [
                BleDiveFailure(entry: entry, reason: .invalidPNF(.missingRequiredRecord(0x10)))
            ])
    }

    @Test func endSessionWritesWdbiWithoutReadingResponse() async throws {
        let transport = FakeBleTransport(events: [])
        let session = BleSession(transport: transport)
        try await session.endSession()
        let writes = await transport.writes
        let expectedWrite = try BleSegmentation.encodeWrites(
            frame: SLIP.encode(try BleV1Packet.encodeRequest(payload: Data([0x2E, 0x90, 0x20, 0x00])))
        )[0]
        #expect(writes == [expectedWrite])
        let remaining = await transport.remainingEventCount
        #expect(remaining == 0)
    }

    @Test func malformedSLIPNotificationPropagatesError() async throws {
        let transport = FakeBleTransport(notifications: [Data([0x01, 0x00, 0xDB, 0x00])])
        let session = BleSession(transport: transport)
        await expectError(SlipError.malformedEscape(0x00)) {
            _ = try await session.fetchDeviceInfo()
        }
    }

    @Test func transportStopsBeforeReadingOnFatalProtocolError() async throws {
        // Manifest block 1 response has wrong command; the protocol error
        // propagates without reading further.
        let events = try notificationEvents([
            [0x75, 0x10, 0x82],
            [0x75, 0x01, 0xAA],
        ])
        let transport = FakeBleTransport(events: events)
        let session = BleSession(transport: transport)
        await expectError(BleV1Error.invalidBlockResponse) {
            _ = try await session.fetchManifest()
        }
        let writes = await transport.writes
        #expect(writes.count == 2)
    }

    @Test func rejectsManifestBlockOvershootingManifestSize() async throws {
        // Device reports max 146, so 140-data-byte blocks pass parseBlock but
        // the 11th pushes the accumulated manifest past 1536 bytes.
        var payloads: [[UInt8]] = [[0x75, 0x10, 0x92]]
        for index in 0..<11 {
            payloads.append([0x76, UInt8(index + 1)] + [UInt8](repeating: 0x11, count: 140))
        }
        let transport = FakeBleTransport(events: try notificationEvents(payloads))
        let session = BleSession(transport: transport)
        await expectError(BleV1Error.responseTooLarge(limit: 1536, actual: 1540)) {
            _ = try await session.fetchManifest()
        }
    }

    @Test func downloadClosesTransportOnFatalError() async throws {
        let transport = FakeBleTransport(
            events: try deviceInfoEvents(
                serial: [0x62, 0x80, 0x10] + Array("BAD".utf8)
            ))
        let session = BleSession(transport: transport)
        await expectError(BleV1Error.malformedRDBI(id: 0x8010)) {
            _ = try await session.download()
        }
        let closed = await transport.isClosed
        #expect(closed)
    }
}
