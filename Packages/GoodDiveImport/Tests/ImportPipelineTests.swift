import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

private func expectImportFailure(
    _ expected: ImportFailure,
    _ operation: () async throws -> Void
) async {
    do {
        try await operation()
        Issue.record("expected \(expected) but operation succeeded")
    } catch let error as ImportFailure {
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

private func oneDiveEvents(serial: String) throws -> [FakeBleTransport.Event] {
    let pnf = validTestPNF()
    let parsed = try PNFDecoder.decode(pnf)
    let entry = PNFManifestDive(fingerprint: parsed.timestampUnix, address: 0x0000_1000)
    let page = TranscriptGenerator.manifestPage(entries: [entry])
    let blocks = PNFCompression.compress(pnf, maxTokensPerBlock: 128)
    let serialPayload: [UInt8] = [0x62, 0x80, 0x10] + Array(serial.utf8)
    var events = try deviceInfoEvents(serial: serialPayload)
    events += try manifestEvents(page: page)
    events += try diveEvents(blocks: blocks)
    return events
}

private let testComputerName: @Sendable (DiveComputerSerial) async -> String? = { _ in
    "Test Computer"
}

private actor PromptRecorder {
    private(set) var serials: [DiveComputerSerial] = []
    private let answer: String?

    init(answer: String? = nil) {
        self.answer = answer
    }

    func record(_ serial: DiveComputerSerial) -> String? {
        serials.append(serial)
        return answer
    }
}

private func validTestPNF() -> Data {
    PNFTest.stream(
        PNFTest.baseOpening(logVersion: 17, units: 0, diveMode: 6, aiMode: 0)
            + [PNFTest.sample()]
            + PNFTest.baseClosing()
    )
}

private enum TestTransportError: Error, Sendable {
    case disconnected
    case cancelled
}

private actor DisconnectingBleTransport: BleTransport {
    private var events: [FakeBleTransport.Event]
    private let disconnectAfterReads: Int
    private let failure: TestTransportError
    private var reads = 0
    private(set) var writes: [Data] = []
    private(set) var isClosed = false

    init(
        events: [FakeBleTransport.Event],
        disconnectAfterReads: Int,
        failure: TestTransportError = .disconnected
    ) {
        self.events = events
        self.disconnectAfterReads = disconnectAfterReads
        self.failure = failure
    }

    func write(_ chunk: Data) async throws {
        writes.append(chunk)
    }

    func read() async throws -> Data {
        if reads >= disconnectAfterReads || events.isEmpty {
            switch failure {
            case .disconnected:
                throw TestTransportError.disconnected
            case .cancelled:
                throw CancellationError()
            }
        }
        reads += 1
        let event = events.removeFirst()
        switch event {
        case .notification(let data):
            return data
        case .timeout:
            throw BleV1Error.timeout
        }
    }

    func close() async {
        isClosed = true
    }
}

private actor CancellationControl {
    private var task: Task<ImportResult, Error>?
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func set(_ task: Task<ImportResult, Error>) {
        self.task = task
        for waiter in waiters {
            waiter.resume()
        }
        waiters.removeAll()
    }

    func cancel() {
        guard let task else { return }
        task.cancel()
    }
}

private actor LaunchGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        for waiter in waiters {
            waiter.resume()
        }
        waiters.removeAll()
    }
}

private actor CancellingBleTransport: BleTransport {
    private var events: [FakeBleTransport.Event]
    private let cancelOnReadNumber: Int
    private let control: CancellationControl
    private var reads = 0
    private(set) var writes: [Data] = []
    private(set) var isClosed = false

    init(
        events: [FakeBleTransport.Event],
        cancelOnReadNumber: Int,
        control: CancellationControl
    ) {
        self.events = events
        self.cancelOnReadNumber = cancelOnReadNumber
        self.control = control
    }

    func write(_ chunk: Data) async throws {
        writes.append(chunk)
    }

    func read() async throws -> Data {
        guard !events.isEmpty else {
            throw BleV1Error.timeout
        }
        reads += 1
        let event = events.removeFirst()
        if reads == cancelOnReadNumber {
            await control.cancel()
        }
        switch event {
        case .notification(let data):
            return data
        case .timeout:
            throw BleV1Error.timeout
        }
    }

    func close() async {
        isClosed = true
    }
}

@Suite("Import pipeline")
struct ImportPipelineTests {
    private static let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func importsObservedDiveIntoSourceRecordBundleWithCanonicalIdentity() async throws {
        let fixture = try #require(
            try FixtureLoader.loadObserved().first { $0.summary.file == "dives/dive-01.pnf" }
        )
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let outcome = try await pipeline.importDive(
            pnfData: fixture.data,
            serial: "00000000",
            firmwareString: "V105 Classic"
        )

        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: fixture.summary.timestampUTC)
        )
        #expect(outcome.identity == identity)
        #expect(outcome.recordID == identity.deterministicUUID)
        #expect(outcome.disposition == .imported)
        #expect(outcome.warnings.isEmpty)

        let record = try #require(try await store.sourceRecord(id: identity.deterministicUUID))
        #expect(record.rawPNF == fixture.data)
        #expect(record.modelCode == 13)
        #expect(record.firmwareVersion == "V105 Classic")
        #expect(record.firmwareNumber == 105)
        #expect(record.logversion == 17)
        #expect(record.sampleIntervalMilliseconds == 10_000)
        #expect(record.sourceUnitSystem == .imperial)
        #expect(record.densityKilogramsPerCubicMetre == 1020)
        #expect(record.deviceDuration == DeviceDuration(seconds: 3528))
        #expect(record.deviceMaxDepth == Depth(millimetres: 15_545))
        #expect(record.sampleCount == 384)
        #expect(
            record.startDateTime
                == LocalDateTime(wallClockSeconds: TimeInterval(fixture.summary.timestampUTC))
        )

        let dive = try #require(try await store.dive(id: identity.deterministicUUID))
        #expect(dive.identityKind == .computerSource)
        #expect(dive.sourceRecordIDs == [identity.deterministicUUID])
        #expect(dive.startDateTime == record.startDateTime)
        #expect(dive.unitSystem == .imperial)
        #expect(dive.waterType == .en13319)
        #expect(dive.createdAt == Self.fixedDate)

        let chunks = try await store.sampleChunks(sourceRecordID: identity.deterministicUUID)
        #expect(!chunks.isEmpty)
        let samples = try SampleSeriesCodec.decode(chunks)
        #expect(samples.count == 384)
        #expect(samples[0].timeMilliseconds == 10_000)
        #expect(samples[0].depth.millimetres > 0)
    }

    @Test func importsMultiTransmitterTankSerialsIntoLinkedTransmitters() async throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "gate13-tanks-e1")
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let outcome = try await pipeline.importDive(
            pnfData: fixture.data,
            serial: "00000000",
            firmwareString: "V105 Classic"
        )

        let supplies = try await store.gasSupplies(diveID: outcome.recordID)
        #expect(supplies.count == 4)
        let expected: [(name: String, slot: TankSlot, serial: String)] = [
            ("T1", .t1, "210634"),
            ("T2", .t2, "112233"),
            ("S1", .t3, "987654"),
            ("B1", .t4, "012345"),
        ]
        for entry in expected {
            let supply = try #require(supplies.first { $0.cylinderSet.cylinder.name == entry.name })
            let transmitterID = try #require(supply.transmitterID)
            let transmitter = try #require(try await store.transmitter(id: transmitterID))
            #expect(transmitter.serialNumber == entry.serial)
            #expect(transmitter.tankSlot == entry.slot)
        }
        #expect(try await store.allTransmitters().count == 4)
    }

    @Test func importsSixtyOneObservedFixturesWithExpectedIdentitiesAndRerunIsIdempotent() async throws {
        let fixtures = try FixtureLoader.loadObserved()
        #expect(fixtures.count == 61)
        let items = fixtures.map {
            PNFImportItem(
                pnfData: $0.data,
                serial: "00000000",
                firmwareString: "V105 Classic"
            )
        }
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let first = try await pipeline.importDives(items)
        #expect(first.summary.imported == 61)
        #expect(first.summary.refreshed == 0)
        #expect(first.summary.skipped.isEmpty)
        #expect(first.warnings.isEmpty)
        #expect(!first.wasCancelled)

        let records = try await store.allSourceRecords()
        #expect(records.count == 61)
        let expectedIDs = Set(
            fixtures.map { fixture in
                SourceRecordIdentity(
                    computerSerial: DiveComputerSerial("00000000"),
                    fingerprint: PNFFingerprint(rawValue: fixture.summary.timestampUTC)
                ).deterministicUUID
            }
        )
        #expect(Set(records.map(\.id)) == expectedIDs)
        #expect(try await store.dives().count == 61)

        // All observed fixtures are AI-off: no imported pressure series or gaps.
        #expect(try await store.allPressureGaps().isEmpty)

        let second = try await pipeline.importDives(items)
        #expect(second.summary.imported == 0)
        #expect(second.summary.refreshed == 0)
        #expect(second.summary.skippedCount == 61)
        #expect(second.summary.skipped.allSatisfy { $0.reason == "Already imported" })
        #expect(
            Set(second.summary.skipped.compactMap(\.identity))
                == Set(
                    fixtures.map { fixture in
                        SourceRecordIdentity(
                            computerSerial: DiveComputerSerial("00000000"),
                            fingerprint: PNFFingerprint(rawValue: fixture.summary.timestampUTC)
                        )
                    }
                ))
        #expect(try await store.allSourceRecords().count == 61)
        #expect(try await store.dives().count == 61)
    }

    @Test func corruptDiveFailsAloneWithItsIdentityAndReason() async throws {
        let observed = try FixtureLoader.loadObserved()
        let first = try #require(observed.first { $0.summary.file == "dives/dive-01.pnf" })
        let second = try #require(observed.first { $0.summary.file == "dives/dive-02.pnf" })
        let corrupt = try FixtureLoader.syntheticFixture(id: "truncated-33-bytes")
        let corruptIdentity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0xDEAD_BEEF)
        )
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let result = try await pipeline.importDives([
            PNFImportItem(pnfData: first.data, serial: "00000000", firmwareString: "V105 Classic"),
            PNFImportItem(
                pnfData: corrupt.data,
                serial: "00000000",
                firmwareString: "V105 Classic",
                identityHint: corruptIdentity
            ),
            PNFImportItem(pnfData: second.data, serial: "00000000", firmwareString: "V105 Classic"),
        ])

        #expect(result.summary.imported == 2)
        #expect(
            result.summary.skipped == [
                ImportSkippedDive(
                    identity: corruptIdentity,
                    fingerprint: 0xDEAD_BEEF,
                    reason: "Corrupt log",
                    name: ImportDiveName(
                        number: nil,
                        startedAt: LocalDateTime(wallClockSeconds: TimeInterval(0xDEAD_BEEF))
                    )
                )
            ])
        #expect(result.summary.skipped[0].id == corruptIdentity.deterministicUUID)
        #expect(try await store.dives().count == 2)
        #expect(try await store.sourceRecord(id: corruptIdentity.deterministicUUID) == nil)
    }

    @Test func aiSentinelsBecomeReasonedPressureGapsNeverInterpolated() async throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "ai-sentinels")
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let outcome = try await pipeline.importDive(
            pnfData: fixture.data,
            serial: "00000000",
            firmwareString: "V105 Classic"
        )
        #expect(outcome.disposition == .imported)

        let chunks = try await store.sampleChunks(sourceRecordID: outcome.recordID)
        let samples = try SampleSeriesCodec.decode(chunks)
        #expect(samples.count == 4)

        #expect(
            samples[0].gasSupplyPressures == [
                GasSupplyPressureSample(
                    tankSlot: .t1,
                    reading: .pressure(Pressure(millibars: 192_226), battery: .warning)
                ),
                GasSupplyPressureSample(tankSlot: .t2, reading: .gap(.aiOff)),
            ])
        #expect(
            samples[1].gasSupplyPressures == [
                GasSupplyPressureSample(tankSlot: .t1, reading: .gap(.noSignal90SecondsPlus)),
                GasSupplyPressureSample(tankSlot: .t2, reading: .gap(.noSignal30Seconds)),
            ])
        #expect(
            samples[2].gasSupplyPressures == [
                GasSupplyPressureSample(tankSlot: .t1, reading: .gap(.transmitterNotPaired)),
                GasSupplyPressureSample(tankSlot: .t2, reading: .gap(.unknownSentinel)),
            ])
        #expect(
            samples[3].gasSupplyPressures == [
                GasSupplyPressureSample(
                    tankSlot: .t1,
                    reading: .pressure(Pressure(millibars: 192_226), battery: .normal)
                ),
                GasSupplyPressureSample(
                    tankSlot: .t2,
                    reading: .pressure(Pressure(millibars: 138), battery: .critical)
                ),
            ])

        let supplies = try await store.gasSupplies(diveID: outcome.recordID)
        #expect(supplies.count == 2)
        let supplyT1 = try #require(
            supplies.first { $0.id == DeterministicUUID.gasSupply(sourceRecordID: outcome.recordID, tankIndex: 0) })
        let supplyT2 = try #require(
            supplies.first { $0.id == DeterministicUUID.gasSupply(sourceRecordID: outcome.recordID, tankIndex: 1) })
        #expect(supplyT1.cylinderSet.cylinder.name == "T1")
        #expect(supplyT2.cylinderSet.cylinder.name == "T2")
        #expect(supplyT1.sourceRecordID == outcome.recordID)
        #expect(supplyT1.diveID == outcome.recordID)
        #expect(supplyT1.role == .primary)
        #expect(supplyT2.role == .stage)

        let gapsT1 = try await store.pressureGaps(gasSupplyID: supplyT1.id)
        #expect(gapsT1.map(\.startSampleIndex) == [1, 2])
        #expect(gapsT1.map(\.endSampleIndex) == [1, 2])
        #expect(gapsT1.map(\.reason) == [.noSignal90SecondsPlus, .transmitterNotPaired])
        #expect(
            gapsT1.map(\.id) == [
                DeterministicUUID.pressureGap(
                    gasSupplyID: supplyT1.id,
                    startSampleIndex: 1,
                    endSampleIndex: 1,
                    reason: .noSignal90SecondsPlus
                ),
                DeterministicUUID.pressureGap(
                    gasSupplyID: supplyT1.id,
                    startSampleIndex: 2,
                    endSampleIndex: 2,
                    reason: .transmitterNotPaired
                ),
            ])

        let gapsT2 = try await store.pressureGaps(gasSupplyID: supplyT2.id)
        #expect(gapsT2.map(\.startSampleIndex) == [0, 1, 2])
        #expect(gapsT2.map(\.endSampleIndex) == [0, 1, 2])
        #expect(gapsT2.map(\.reason) == [.aiOff, .noSignal30Seconds, .unknownSentinel])
    }

    @Test func aiOffDiveImportsNoPressureSeriesOrGapsAndKeepsGasSupply() async throws {
        let stream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, units: 0, diveMode: 6, aiMode: 0)
                + [
                    PNFTest.sample(tank0Word: 0xFFFF, tank1Word: 0xFFFF),
                    PNFTest.sample(tank0Word: 0xFFFF, tank1Word: 0xFFFF),
                ]
                + PNFTest.baseClosing()
        )
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let outcome = try await pipeline.importDive(pnfData: stream, serial: "00000000")
        #expect(outcome.disposition == .imported)

        let chunks = try await store.sampleChunks(sourceRecordID: outcome.recordID)
        let samples = try SampleSeriesCodec.decode(chunks)
        #expect(samples.count == 2)
        #expect(samples.allSatisfy { $0.gasSupplyPressures.isEmpty })
        #expect(try await store.allPressureGaps().isEmpty)
        let supplies = try await store.gasSupplies(diveID: outcome.recordID)
        #expect(supplies.count == 1)
        #expect(supplies.first?.role == .primary)
    }

    @Test func metricFixtureKeepsMetricUnitsAndConvertsCanonicalValues() async throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "metric-units")
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let outcome = try await pipeline.importDive(
            pnfData: fixture.data,
            serial: "00000000",
            firmwareString: "V105 Classic"
        )
        let record = try #require(try await store.sourceRecord(id: outcome.recordID))
        #expect(record.sourceUnitSystem == .metric)
        #expect(record.deviceMaxDepth == Depth(millimetres: 20_600))
        let dive = try #require(try await store.dive(id: outcome.recordID))
        #expect(dive.unitSystem == .metric)
        #expect(dive.waterType == .fresh)
        let samples = try SampleSeriesCodec.decode(
            try await store.sampleChunks(sourceRecordID: outcome.recordID)
        )
        #expect(samples.count == 1)
        #expect(samples[0].depth == Depth(millimetres: 12_300))
        #expect(samples[0].temperature == Temperature(centidegreesCelsius: 2_200))
    }

    @Test func reimportRefreshesBundleWithoutDuplicatingGasData() async throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "ai-sentinels")
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let first = try await pipeline.importDive(pnfData: fixture.data, serial: "00000000")
        #expect(first.disposition == .imported)
        let suppliesBefore = try await store.gasSupplies(diveID: first.recordID)
        let gapsBefore = try await store.allPressureGaps()

        let second = try await pipeline.importDive(pnfData: fixture.data, serial: "00000000")
        #expect(second.disposition == .refreshed)
        #expect(try await store.gasSupplies(diveID: first.recordID).map(\.id) == suppliesBefore.map(\.id))
        #expect(try await store.allPressureGaps().map(\.id) == gapsBefore.map(\.id))
        #expect(try await store.allSourceRecords().count == 1)
        #expect(try await store.dives().count == 1)
    }

    @Test func reimportDoesNotResurrectDeletedGasSupply() async throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "ai-sentinels")
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let first = try await pipeline.importDive(pnfData: fixture.data, serial: "00000000")
        #expect(first.disposition == .imported)
        let suppliesBefore = try await store.gasSupplies(diveID: first.recordID)
        let deleted = try #require(suppliesBefore.first)
        try await store.deleteGasSupply(id: deleted.id)
        #expect(try await store.gasSupply(id: deleted.id) == nil)
        #expect(try await store.pressureGaps(gasSupplyID: deleted.id).isEmpty)

        let second = try await pipeline.importDive(pnfData: fixture.data, serial: "00000000")
        #expect(second.disposition == .refreshed)
        #expect(try await store.gasSupply(id: deleted.id) == nil)
        #expect(
            try await store.gasSupplies(diveID: first.recordID).map(\.id)
                == suppliesBefore.dropFirst().map(\.id)
        )
        #expect(try await store.pressureGaps(gasSupplyID: deleted.id).isEmpty)
        // The immutable source record and its samples still refresh untouched.
        #expect(try await store.sourceRecord(id: first.recordID) != nil)
        #expect(try await store.sampleChunks(sourceRecordID: first.recordID).isEmpty == false)
    }

    @Test func newerLogversionParsesTolerantlyWithNonBlockingFirmwareWarning() async throws {
        var unknownRecord = PNFTest.record(0xA0)
        unknownRecord[1] = 0x55
        let stream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 18)
                + [unknownRecord, PNFTest.sample()] + PNFTest.baseClosing()
        )
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let outcome = try await pipeline.importDive(pnfData: stream, serial: "00000000")
        #expect(outcome.disposition == .imported)
        let warning = try #require(outcome.warnings.first)
        #expect(outcome.warnings.count == 1)
        #expect(warning.kind == .newerFirmware)
        #expect(warning.logversion == 18)
        #expect(warning.firmwareVersion == 105)
        #expect(warning.identity == outcome.identity)
        #expect(warning.message.contains("Newer firmware, some fields may be missing"))

        let record = try #require(try await store.sourceRecord(id: outcome.recordID))
        #expect(record.logversion == 18)
        let samples = try SampleSeriesCodec.decode(
            try await store.sampleChunks(sourceRecordID: outcome.recordID)
        )
        #expect(samples.count == 1)

        let batchStore = InMemoryGoodDiveStore()
        let batchPipeline = ImportPipeline(store: batchStore, now: { Self.fixedDate })
        let result = try await batchPipeline.importDives([
            PNFImportItem(pnfData: stream, serial: "00000000")
        ])
        #expect(result.summary.imported == 1)
        #expect(result.warnings.count == 1)
        #expect(result.warnings[0].kind == .newerFirmware)
    }

    @Test func strictIdentityRefusesUnsupportedFinalModelWithoutImporting() async throws {
        let stream = PNFTest.stream(
            PNFTest.baseOpening()
                + [PNFTest.sample()] + PNFTest.baseClosing(includeFinal: false)
                + [PNFTest.final(model: 14)]
        )
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        await expectImportFailure(.refused(.unsupportedModel(14))) {
            _ = try await pipeline.importDive(pnfData: stream, serial: "00000000")
        }
        #expect(try await store.allDives().isEmpty)
        #expect(try await store.allSourceRecords().isEmpty)
    }

    @Test func strictIdentityRefusalInBatchCommitsNoPartialImport() async throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "metric-units")
        let unsupported = PNFTest.stream(
            PNFTest.baseOpening()
                + [PNFTest.sample()] + PNFTest.baseClosing(includeFinal: false)
                + [PNFTest.final(model: 14)]
        )
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        await expectImportFailure(.refused(.unsupportedModel(14))) {
            _ = try await pipeline.importDives([
                PNFImportItem(pnfData: fixture.data, serial: "00000000"),
                PNFImportItem(pnfData: unsupported, serial: "00000000"),
            ])
        }
        #expect(try await store.allDives().isEmpty)
        #expect(try await store.allSourceRecords().isEmpty)
    }

    @Test func strictProtocolRefusesUnsupportedModelMalformedRDBIAndUnknownFormat() async throws {
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let modelTransport = FakeBleTransport(
            events: try deviceInfoEvents(model: [0x62, 0x80, 0x60, 0x0E])
        )
        await expectImportFailure(.refused(.unsupportedModel(14))) {
            _ = try await pipeline.run(
                transport: modelTransport,
                requestComputerName: testComputerName
            )
        }

        let malformedTransport = FakeBleTransport(
            events: try deviceInfoEvents(serial: [0x62, 0x80, 0x10] + Array("BAD".utf8))
        )
        await expectImportFailure(.refused(.malformedResponse("malformed RDBI 0x8010"))) {
            _ = try await pipeline.run(
                transport: malformedTransport,
                requestComputerName: testComputerName
            )
        }

        let formatTransport = FakeBleTransport(
            events: try deviceInfoEvents(
                logUpload: [0x62, 0x80, 0x21, 0x01, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80]
            )
        )
        await expectImportFailure(
            .refused(.unsupportedProtocol("unknown log format 0xC0000000"))
        ) {
            _ = try await pipeline.run(
                transport: formatTransport,
                requestComputerName: testComputerName
            )
        }

        let closedModel = await modelTransport.isClosed
        let closedMalformed = await malformedTransport.isClosed
        let closedFormat = await formatTransport.isClosed
        #expect(closedModel && closedMalformed && closedFormat)
        #expect(try await store.allDives().isEmpty)
        #expect(try await store.allSourceRecords().isEmpty)
    }

    @Test func replaysTranscriptThroughPipelineAndRerunSkipsAllImportedDives() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let firstTransport = FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        let first = try await pipeline.run(
            transport: firstTransport,
            requestComputerName: testComputerName
        )
        #expect(first.summary.imported == 2)
        #expect(first.summary.refreshed == 0)
        #expect(first.summary.skipped.isEmpty)
        #expect(first.warnings.isEmpty)
        #expect(!first.wasCancelled)
        #expect(try await store.allSourceRecords().count == 2)
        #expect(try await store.dives().count == 2)

        let expectedFingerprints = try TranscriptGenerator.sourceDivePaths.map { path -> UInt32 in
            let data = try Data(contentsOf: FixtureLoader.importRoot.appendingPathComponent(path))
            return try PNFDecoder.decode(data).timestampUnix
        }
        let expectedIDs = Set(
            expectedFingerprints.map { fingerprint in
                SourceRecordIdentity(
                    computerSerial: DiveComputerSerial("00000000"),
                    fingerprint: PNFFingerprint(rawValue: fingerprint)
                ).deterministicUUID
            }
        )
        #expect(Set(try await store.allSourceRecords().map(\.id)) == expectedIDs)

        let closed = await firstTransport.isClosed
        #expect(closed)
        let firstWrites = await firstTransport.writes
        let endSessionWrite = try BleSegmentation.encodeWrites(
            frame: SLIP.encode(try BleV1Packet.encodeRequest(payload: BleV1Commands.endSessionRequest()))
        )[0]
        #expect(firstWrites.last == endSessionWrite)

        let secondTransport = FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        let second = try await pipeline.run(
            transport: secondTransport,
            requestComputerName: testComputerName
        )
        #expect(second.summary.imported == 0)
        #expect(second.summary.refreshed == 0)
        #expect(second.summary.skippedCount == 2)
        #expect(second.summary.skipped.allSatisfy { $0.reason == "Already imported" })
        #expect(Set(second.summary.skipped.compactMap(\.fingerprint)) == Set(expectedFingerprints))
        #expect(try await store.allSourceRecords().count == 2)
        #expect(try await store.dives().count == 2)
        let secondWrites = await secondTransport.writes
        #expect(secondWrites.count < firstWrites.count)
    }

    @Test func incrementalSessionDownloadsOnlyNewDives() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let dive21Data = try Data(
            contentsOf: FixtureLoader.importRoot.appendingPathComponent(TranscriptGenerator.sourceDivePaths[0])
        )
        let dive22Data = try Data(
            contentsOf: FixtureLoader.importRoot.appendingPathComponent(TranscriptGenerator.sourceDivePaths[1])
        )
        let dive21Fingerprint = try PNFDecoder.decode(dive21Data).timestampUnix
        let dive22Fingerprint = try PNFDecoder.decode(dive22Data).timestampUnix
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        _ = try await pipeline.importDive(
            pnfData: dive21Data,
            serial: "00000000",
            firmwareString: "V105 Classic"
        )

        let events = transcriptEvents(for: fixture.exchanges.filter { !$0.name.hasPrefix("dive-1-") })
        let transport = FakeBleTransport(events: events)
        let result = try await pipeline.run(
            transport: transport,
            requestComputerName: testComputerName
        )
        #expect(result.summary.imported == 1)
        #expect(result.summary.refreshed == 0)
        #expect(result.summary.skippedCount == 1)
        #expect(result.summary.skipped[0].fingerprint == dive21Fingerprint)
        #expect(result.summary.skipped[0].reason == "Already imported")
        let storedFingerprints = Set(try await store.allSourceRecords().map(\.fingerprint.rawValue))
        #expect(storedFingerprints == Set([dive21Fingerprint, dive22Fingerprint]))
    }

    @Test func corruptDivesInBleSessionFailAloneWithReasons() async throws {
        let entries = [
            PNFManifestDive(fingerprint: 0x1111_1111, address: 0x0000_1000),
            PNFManifestDive(fingerprint: 0x2222_2222, address: 0x0000_2000),
            PNFManifestDive(fingerprint: 0x3333_3333, address: 0x0000_3000),
        ]
        let page = TranscriptGenerator.manifestPage(entries: entries)
        let goodBlocks = PNFCompression.compress(validTestPNF(), maxTokensPerBlock: 128)
        let invalidPNF = Data([0x01]) + Data(count: 31)
        let invalidBlocks = PNFCompression.compress(invalidPNF, maxTokensPerBlock: 128)

        var events = try deviceInfoEvents()
        events += try manifestEvents(page: page)
        events += try notificationEvents([
            [0x75, 0x10, 0x92],
            [0x76, 0x01, 0x00],
            [0x77, 0x00],
        ])
        events += try diveEvents(blocks: invalidBlocks)
        events += try diveEvents(blocks: goodBlocks)

        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let transport = FakeBleTransport(events: events)
        let result = try await pipeline.run(
            transport: transport,
            requestComputerName: testComputerName
        )

        #expect(result.summary.imported == 1)
        #expect(result.summary.refreshed == 0)
        #expect(result.summary.skipped.map(\.fingerprint) == [0x1111_1111, 0x2222_2222])
        #expect(result.summary.skipped.map(\.reason) == ["Corrupt log", "Corrupt log"])
        #expect(
            result.summary.skipped.map(\.name) == [
                ImportDiveName(number: nil, startedAt: LocalDateTime(wallClockSeconds: TimeInterval(0x1111_1111))),
                ImportDiveName(number: nil, startedAt: LocalDateTime(wallClockSeconds: TimeInterval(0x2222_2222))),
            ])
        #expect(result.summary.skipped.allSatisfy { $0.identity?.computerSerial == DiveComputerSerial("00000000") })
        let storedRecords = try await store.allSourceRecords()
        #expect(storedRecords.count == 1)
        #expect(storedRecords[0].rawPNF == validTestPNF())
        #expect(try await store.dives().count == 1)
    }

    @Test func absorbedOrSplitIdentityResolvesToDerivedDiveInsteadOfRecreatingOriginal() async throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "ai-sentinels")
        let parsed = try PNFDecoder.decode(fixture.data)
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(bytes: parsed.fingerprint)
        )
        let primaryID = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        let primary = Dive(
            id: primaryID,
            createdAt: Self.fixedDate,
            startDateTime: LocalDateTime(storedWallClock: Self.fixedDate),
            name: "Merged primary"
        )

        let store = InMemoryGoodDiveStore()
        try await store.saveDive(primary)
        try await store.saveAlias(
            IdentityAlias(
                sourceIdentity: identity.deterministicUUID,
                resolvedDiveIDs: [primaryID],
                kind: .mergedIntoPrimary,
                createdAt: Self.fixedDate
            )
        )
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let outcome = try await pipeline.importDive(pnfData: fixture.data, serial: "00000000")
        #expect(outcome.disposition == .resolvedToAlias([primaryID]))
        #expect(try await store.dive(id: identity.deterministicUUID) == nil)
        #expect(try await store.sourceRecord(id: identity.deterministicUUID) != nil)
        #expect(try await store.dive(id: primaryID) == primary)

        let batchStore = InMemoryGoodDiveStore()
        try await batchStore.saveDive(primary)
        try await batchStore.saveAlias(
            IdentityAlias(
                sourceIdentity: identity.deterministicUUID,
                resolvedDiveIDs: [primaryID],
                kind: .mergedIntoPrimary,
                createdAt: Self.fixedDate
            )
        )
        let batchPipeline = ImportPipeline(store: batchStore, now: { Self.fixedDate })
        let result = try await batchPipeline.importDives([
            PNFImportItem(pnfData: fixture.data, serial: "00000000")
        ])
        #expect(result.summary.imported == 0)
        #expect(result.summary.refreshed == 0)
        #expect(result.summary.skipped.map(\.reason) == ["Resolved to derived dive"])
        #expect(try await batchStore.dive(id: identity.deterministicUUID) == nil)
        #expect(try await batchStore.sourceRecord(id: identity.deterministicUUID) != nil)
    }

    @Test func bleSessionResolvesAliasedIdentityWithoutRecreatingOriginal() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let dive21Data = try Data(
            contentsOf: FixtureLoader.importRoot.appendingPathComponent(TranscriptGenerator.sourceDivePaths[0])
        )
        let dive21Identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: try PNFDecoder.decode(dive21Data).timestampUnix)
        )
        let primaryID = UUID(uuidString: "BBBBBBBB-CCCC-DDDD-EEEE-FFFFFFFFFFFF")!
        let primary = Dive(id: primaryID, createdAt: Self.fixedDate, name: "Merged primary")
        let store = InMemoryGoodDiveStore()
        try await store.saveDive(primary)
        try await store.saveAlias(
            IdentityAlias(
                sourceIdentity: dive21Identity.deterministicUUID,
                resolvedDiveIDs: [primaryID],
                kind: .mergedIntoPrimary,
                createdAt: Self.fixedDate
            )
        )
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let transport = FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        let result = try await pipeline.run(
            transport: transport,
            requestComputerName: testComputerName
        )

        #expect(result.summary.imported == 1)
        #expect(result.summary.skipped.map(\.identity) == [dive21Identity])
        #expect(result.summary.skipped.map(\.reason) == ["Resolved to derived dive"])
        let parsed21 = try PNFDecoder.decode(dive21Data)
        #expect(
            result.summary.skipped.map(\.name) == [
                ImportDiveName(
                    number: parsed21.diveNumber,
                    startedAt: LocalDateTime(wallClockSeconds: TimeInterval(parsed21.timestampUnix))
                )
            ])
        #expect(try await store.dive(id: dive21Identity.deterministicUUID) == nil)
        #expect(try await store.dive(id: primaryID) == primary)
        #expect(try await store.allSourceRecords().count == 2)
    }

    @Test func diagnosticsRecordSessionStepsBytesAndRedactPersonalContent() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let store = InMemoryGoodDiveStore()
        let site = DiveSite(id: UUID(), createdAt: Self.fixedDate, name: "Secret Site")
        let person = Person(id: UUID(), createdAt: Self.fixedDate, name: "Alice Secret")
        let noteDive = Dive(
            id: UUID(),
            createdAt: Self.fixedDate,
            startDateTime: LocalDateTime(storedWallClock: Self.fixedDate),
            name: "Secret dive name",
            diveSiteID: site.id,
            teammateIDs: [person.id],
            notes: "secret notes about the wreck"
        )
        try await store.saveDiveSite(site)
        try await store.savePerson(person)
        try await store.saveDive(noteDive)

        let log = ImportDiagnosticsLog()
        let pipeline = ImportPipeline(store: store, diagnosticsLog: log, now: { Self.fixedDate })
        let transport = FakeBleTransport(events: transcriptEvents(for: fixture.exchanges))
        let result = try await pipeline.run(
            transport: transport,
            context: ImportRunContext(
                appVersion: "1.2.3",
                osVersion: "macOS 15.0",
                deviceName: "Peregrine TX"
            ),
            requestComputerName: testComputerName
        )
        #expect(result.summary.imported == 2)

        let sessions = await log.sessions()
        #expect(sessions.count == 1)
        let session = try #require(await log.latestSession())
        #expect(session.startedAt == Self.fixedDate)
        #expect(session.endedAt == Self.fixedDate)
        #expect(session.appVersion == "1.2.3")
        #expect(session.osVersion == "macOS 15.0")
        #expect(session.deviceName == "Peregrine TX")
        #expect(session.deviceSerial == "00000000")
        #expect(session.deviceModel == 13)
        #expect(session.firmware == "V105 Classic")
        #expect(session.logversion == 17)
        #expect(session.outcome == .completed)
        #expect(session.errorCodes.isEmpty)
        let commands = session.steps.map(\.command)
        #expect(commands.contains("RDBI 0x8010"))
        #expect(commands.contains("RDBI 0x8011"))
        #expect(commands.contains("RDBI 0x8060"))
        #expect(commands.contains("RDBI 0x8021"))
        #expect(commands.contains("upload-init raw"))
        #expect(commands.contains("block-fetch 1"))
        #expect(commands.contains("upload-exit"))
        #expect(commands.contains("store-commit"))
        #expect(session.steps.allSatisfy { $0.outcome == "ok" && $0.errorCode == nil })
        #expect(session.steps.first { $0.command == "RDBI 0x8010" }?.responseBytes == 11)
        #expect(session.totalBytesReceived == session.steps.reduce(0) { $0 + $1.responseBytes })
        #expect(session.totalBytesReceived > 0)

        let text = await log.exportText()
        #expect(text.contains("Good Dive Import Diagnostics"))
        #expect(text.contains("Session 1"))
        #expect(text.contains("App: 1.2.3; OS: macOS 15.0"))
        #expect(text.contains("name=Peregrine TX"))
        #expect(text.contains("serial=00000000"))
        #expect(text.contains("model=13"))
        #expect(text.contains("firmware=V105 Classic"))
        #expect(text.contains("logversion=17"))
        #expect(text.contains("Outcome: completed"))
        #expect(text.contains("RDBI 0x8010: ok"))
        #expect(text.contains("Total bytes received: \(session.totalBytesReceived)"))
        #expect(text.contains("Error codes: none"))
        #expect(!text.contains("Secret Site"))
        #expect(!text.contains("Alice Secret"))
        #expect(!text.contains("secret notes"))
        #expect(!text.contains("Secret dive name"))
        #expect(!text.lowercased().contains("pressure"))
        #expect(!text.lowercased().contains("depth"))
        #expect(!text.lowercased().contains("sample"))
    }

    @Test func diagnosticsLogKeepsLastTenSessionsExportsTextAndClears() async throws {
        let log = ImportDiagnosticsLog()
        for index in 0..<12 {
            await log.append(
                ImportDiagnosticsSession(
                    startedAt: Date(timeIntervalSince1970: TimeInterval(index)),
                    appVersion: "1.0",
                    osVersion: "test"
                )
            )
        }
        let sessions = await log.sessions()
        #expect(sessions.count == 10)
        #expect(sessions.first?.startedAt == Date(timeIntervalSince1970: 2))
        #expect(sessions.last?.startedAt == Date(timeIntervalSince1970: 11))

        let minimalText = await log.exportText()
        #expect(minimalText.contains("Device: unknown"))
        #expect(minimalText.contains("Outcome: incomplete"))
        #expect(minimalText.contains("Steps: none"))

        let canceled = ImportDiagnosticsSession(
            startedAt: Date(timeIntervalSince1970: 100),
            endedAt: Date(timeIntervalSince1970: 101),
            appVersion: "1.0",
            osVersion: "test",
            deviceSerial: "00000000",
            steps: [
                ImportDiagnosticsStep(
                    command: "RDBI 0x8010",
                    outcome: "error",
                    requestBytes: 3,
                    responseBytes: 0,
                    errorCode: "timeout"
                )
            ],
            totalBytesReceived: 0,
            errorCodes: ["timeout"],
            outcome: .failed
        )
        let small = ImportDiagnosticsLog(maxSessions: 1)
        await small.append(canceled)
        let smallText = await small.exportText()
        #expect(smallText.contains("Ended:"))
        #expect(smallText.contains("serial=00000000"))
        #expect(smallText.contains("RDBI 0x8010: error (request 3 B, response 0 B) error=timeout"))
        #expect(smallText.contains("Error codes: timeout"))
        #expect(await small.latestSession() == canceled)
        await small.clear()
        #expect(await small.sessions().isEmpty)
        #expect(await ImportDiagnosticsLog(maxSessions: 0).maxSessions == 1)
    }

    @Test func environmentStatesProvidePlainRecoveryMessages() {
        let states = ImportEnvironmentState.allCases
        #expect(states == [.ready, .bluetoothOff, .bluetoothAccessDenied])
        #expect(ImportEnvironmentState.ready.recoveryAction == .none)
        #expect(ImportEnvironmentState.ready.message.contains("ready"))
        #expect(ImportEnvironmentState.bluetoothOff.recoveryAction == .turnOnBluetooth)
        #expect(ImportEnvironmentState.bluetoothOff.message.contains("Turn on Bluetooth"))
        #expect(ImportEnvironmentState.bluetoothAccessDenied.recoveryAction == .openSettings)
        #expect(ImportEnvironmentState.bluetoothAccessDenied.message.contains("Settings"))
        #expect(ImportEnvironmentState.bluetoothAccessDenied.message.contains("allow Bluetooth"))
    }

    @Test func midSessionTimeoutIsDistinctFromConnectTimeoutAndPreservesImportedCount() async throws {
        let store = InMemoryGoodDiveStore()
        let log = ImportDiagnosticsLog()
        let pipeline = ImportPipeline(store: store, diagnosticsLog: log, now: { Self.fixedDate })
        let transport = FakeBleTransport(events: [.timeout, .timeout, .timeout])

        await expectImportFailure(.sessionTimeout(importedCount: 0)) {
            _ = try await pipeline.run(
                transport: transport,
                requestComputerName: testComputerName
            )
        }
        #expect(ImportFailure.connectTimeoutSeconds == 20)
        #expect(ImportFailure.connectionTimeout.message == ImportFailure.connectTimeoutGuidance)
        #expect(ImportFailure.connectionTimeout.message.contains("Computer not found or out of range"))
        #expect(ImportFailure.connectionTimeout.message.contains("wake it and start Bluetooth"))
        #expect(ImportFailure.connectionTimeout.errorCode == "timeout")
        #expect(ImportFailure.sessionTimeout(importedCount: 1).message == "Import timed out after 1 dive — Retry")
        #expect(ImportFailure.sessionTimeout(importedCount: 2).message == "Import timed out after 2 dives — Retry")
        #expect(ImportFailure.sessionTimeout(importedCount: 2).errorCode == "session_timeout")
        let closed = await transport.isClosed
        #expect(closed)

        let session = try #require(await log.latestSession())
        #expect(session.outcome == .failed)
        #expect(session.errorCodes.contains("timeout"))
        #expect(session.steps.count == 1)
        #expect(session.steps[0].command == "RDBI 0x8010")
        #expect(session.steps[0].outcome == "error")
        #expect(session.steps[0].errorCode == "timeout")
    }

    @Test func midSessionReadTimeoutAfterImportedDiveReportsImportedCount() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let firstDiveExchanges = fixture.exchanges.filter {
            $0.name != "end-session" && !$0.name.hasPrefix("dive-2-")
        }
        var events = transcriptEvents(for: firstDiveExchanges)
        events.append(.timeout)
        events.append(.timeout)
        events.append(.timeout)
        let transport = FakeBleTransport(events: events)
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        await expectImportFailure(.sessionTimeout(importedCount: 1)) {
            _ = try await pipeline.run(
                transport: transport,
                requestComputerName: testComputerName
            )
        }
        #expect(try await store.dives().count == 1)
    }

    @Test func disconnectMidSessionReportsImportedCountAndRetryMessage() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let keptExchanges = fixture.exchanges.filter {
            $0.name != "end-session" && !$0.name.hasPrefix("dive-2-")
        }
        let events = transcriptEvents(for: keptExchanges)
        let transport = DisconnectingBleTransport(
            events: events,
            disconnectAfterReads: events.count
        )
        let store = InMemoryGoodDiveStore()
        let log = ImportDiagnosticsLog()
        let pipeline = ImportPipeline(store: store, diagnosticsLog: log, now: { Self.fixedDate })

        await expectImportFailure(.disconnected(importedCount: 1)) {
            _ = try await pipeline.run(
                transport: transport,
                requestComputerName: testComputerName
            )
        }
        #expect(ImportFailure.disconnected(importedCount: 1).message == "Connection lost after 1 dive — Retry")
        #expect(ImportFailure.disconnected(importedCount: 2).message == "Connection lost after 2 dives — Retry")
        #expect(ImportFailure.disconnected(importedCount: 1).errorCode == "disconnected")
        #expect(try await store.dives().count == 1)
        #expect(try await store.allSourceRecords().count == 1)
        let closed = await transport.isClosed
        #expect(closed)
        let session = try #require(await log.latestSession())
        #expect(session.outcome == .failed)
        #expect(session.errorCodes.contains("disconnected"))
    }

    @Test func cancellationStopsCleanlyKeepsCompletedDivesAndDiscardsPartial() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let events = transcriptEvents(for: fixture.exchanges)
        let readsBeforeDive2 = fixture.exchanges
            .filter { $0.name != "end-session" && !$0.name.hasPrefix("dive-2-") }
            .flatMap(\.reads)
            .count
        let dive2BlockReads = fixture.exchanges
            .filter { $0.name.hasPrefix("dive-2-block-") }
            .flatMap(\.reads)
        #expect(dive2BlockReads.count > 2)
        let cancelOnRead = readsBeforeDive2 + 2
        let control = CancellationControl()
        let gate = LaunchGate()
        let transport = CancellingBleTransport(
            events: events,
            cancelOnReadNumber: cancelOnRead,
            control: control
        )
        let store = InMemoryGoodDiveStore()
        let log = ImportDiagnosticsLog()
        let pipeline = ImportPipeline(store: store, diagnosticsLog: log, now: { Self.fixedDate })
        let task = Task {
            await gate.wait()
            return try await pipeline.run(
                transport: transport,
                requestComputerName: testComputerName
            )
        }
        await control.set(task)
        await gate.open()

        let result = try await task.value
        #expect(result.wasCancelled)
        #expect(result.summary.imported == 1)
        #expect(result.summary.skipped.isEmpty)
        #expect(try await store.allSourceRecords().count == 1)
        #expect(try await store.dives().count == 1)
        let closed = await transport.isClosed
        #expect(closed)
        let endSessionWrite = try BleSegmentation.encodeWrites(
            frame: SLIP.encode(try BleV1Packet.encodeRequest(payload: BleV1Commands.endSessionRequest()))
        )[0]
        #expect(await transport.writes.last == endSessionWrite)
        let session = try #require(await log.latestSession())
        #expect(session.outcome == .cancelled)
    }

    @Test func failureAndRefusalMessagesExposeCodesAndPlainText() {
        let refusals: [(ImportRefusal, String)] = [
            (.unsupportedModel(14), "unrecognised model 14"),
            (.unsupportedModel(nil), "missing model identity"),
            (.unsupportedProtocol("bad protocol"), "bad protocol"),
            (.malformedResponse("bad RDBI"), "bad RDBI"),
            (.protocolViolation("block mismatch"), "block mismatch"),
        ]
        for (refusal, detail) in refusals {
            #expect(refusal.message.contains("Unsupported device or protocol"))
            #expect(refusal.message.contains(detail))
            #expect(!refusal.errorCode.isEmpty)
            #expect(ImportFailure.refused(refusal).message == refusal.message)
            #expect(ImportFailure.refused(refusal).errorCode == refusal.errorCode)
        }
    }

    @Test func sampleCodecRejectsNonContiguousAndInvalidPayloads() throws {
        let sourceID = UUID()
        let duplicateZero = [
            SampleChunk(sourceRecordID: sourceID, chunkIndex: 0, payload: Data([0x5B])),
            SampleChunk(sourceRecordID: sourceID, chunkIndex: 0, payload: Data([0x5D])),
        ]
        #expect(throws: SampleSeriesCodecError.nonContiguousChunks(expected: 1, actual: 0)) {
            _ = try SampleSeriesCodec.decode(duplicateZero)
        }
        let invalid = [
            SampleChunk(sourceRecordID: sourceID, chunkIndex: 0, payload: Data([0xFF]))
        ]
        #expect(throws: SampleSeriesCodecError.invalidPayload) {
            _ = try SampleSeriesCodec.decode(invalid)
        }
        let emptyChunks = try SampleSeriesCodec.encode([], sourceRecordID: sourceID)
        #expect(emptyChunks.count == 1)
        #expect(try SampleSeriesCodec.decode(emptyChunks).isEmpty)
    }

    @Test func mappingHandlesUnknownDensityAndGapOnlyTanksWithNoMetadata() async throws {
        let stream = PNFTest.stream(
            [
                PNFTest.opening0(units: 0),
                PNFTest.opening1(),
                PNFTest.opening2(),
                PNFTest.opening3(densityKgM3: 1015),
                PNFTest.opening4(logVersion: 7, diveMode: 6, aiMode: 5, gasMask: 1),
                PNFTest.opening5(),
                PNFTest.opening6(),
                PNFTest.opening7(),
                PNFTest.sample(tank0Word: 0xFFFF, tank1Word: 0xFFFE),
                PNFTest.sample(tank0Word: 0xFFFF, tank1Word: 0xFFFE),
            ] + PNFTest.baseClosing()
        )
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let outcome = try await pipeline.importDive(pnfData: stream, serial: "00000000")

        let dive = try #require(try await store.dive(id: outcome.recordID))
        #expect(dive.waterType == nil)
        let supplies = try await store.gasSupplies(diveID: outcome.recordID)
        #expect(supplies.count == 2)
        let t1Supply = try #require(supplies.first { $0.cylinderSet.cylinder.name == "T1" })
        let t2Supply = try #require(supplies.first { $0.cylinderSet.cylinder.name == "T2" })
        let t1Gaps = try await store.pressureGaps(gasSupplyID: t1Supply.id)
        #expect(t1Gaps.count == 1)
        #expect(t1Gaps[0].startSampleIndex == 0)
        #expect(t1Gaps[0].endSampleIndex == 1)
        #expect(t1Gaps[0].reason == .aiOff)
        let t2Gaps = try await store.pressureGaps(gasSupplyID: t2Supply.id)
        #expect(t2Gaps.count == 1)
        #expect(t2Gaps[0].startSampleIndex == 0)
        #expect(t2Gaps[0].endSampleIndex == 1)
        #expect(t2Gaps[0].reason == .noSignal90SecondsPlus)
    }

    @Test func defaultClockBatchRefreshAndBleSessionRefreshAreRecorded() async throws {
        let fixture = try FixtureLoader.syntheticFixture(id: "ai-sentinels")
        let parsed = try PNFDecoder.decode(fixture.data)
        let identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(bytes: parsed.fingerprint)
        )
        let fixedClockStore = InMemoryGoodDiveStore()
        let fixedClockPipeline = ImportPipeline(store: fixedClockStore, now: { Self.fixedDate })
        let outcome = try await fixedClockPipeline.importDive(pnfData: fixture.data, serial: "00000000")
        let record = try #require(try await fixedClockStore.sourceRecord(id: outcome.recordID))
        #expect(record.createdAt == Self.fixedDate)

        let batchStore = InMemoryGoodDiveStore()
        try await batchStore.saveDive(
            Dive(id: identity.deterministicUUID, createdAt: Self.fixedDate)
        )
        let batchPipeline = ImportPipeline(store: batchStore, now: { Self.fixedDate })
        let batch = try await batchPipeline.importDives([
            PNFImportItem(pnfData: fixture.data, serial: "00000000")
        ])
        #expect(batch.summary.refreshed == 1)
        #expect(batch.summary.imported == 0)

        let transcript = try FixtureLoader.loadTranscript()
        let dive21Data = try Data(
            contentsOf: FixtureLoader.importRoot.appendingPathComponent(TranscriptGenerator.sourceDivePaths[0])
        )
        let dive21Identity = SourceRecordIdentity(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: try PNFDecoder.decode(dive21Data).timestampUnix)
        )
        let sessionStore = InMemoryGoodDiveStore()
        try await sessionStore.saveDive(
            Dive(id: dive21Identity.deterministicUUID, createdAt: Self.fixedDate)
        )
        let sessionPipeline = ImportPipeline(store: sessionStore, now: { Self.fixedDate })
        let transport = FakeBleTransport(events: transcriptEvents(for: transcript.exchanges))
        let result = try await sessionPipeline.run(
            transport: transport,
            requestComputerName: testComputerName
        )
        #expect(result.summary.imported == 1)
        #expect(result.summary.refreshed == 1)
    }

    @Test func failureMapperHandlesAllProtocolAndTransportCategories() {
        #expect(
            ImportFailureMapper.map(ImportFailure.connectionTimeout, importedCount: 0)
                == .connectionTimeout
        )
        #expect(
            ImportFailureMapper.map(PNFManifestError.invalidLength(1), importedCount: 0)
                == .refused(.malformedResponse("Manifest response was malformed"))
        )
        #expect(
            ImportFailureMapper.map(SlipError.missingEnd, importedCount: 0)
                == .refused(.protocolViolation("SLIP framing error"))
        )
        #expect(
            ImportFailureMapper.map(
                TestTransportError.disconnected,
                importedCount: 3
            ) == .disconnected(importedCount: 3)
        )

        let bleCases: [BleV1Error] = [
            .unsupportedModel(14),
            .unsupportedLogFormat(0xC000_0000),
            .malformedRDBI(id: 0x8010),
            .malformedWDBI(id: 0x9020),
            .timeout,
            .invalidResponseHeader,
            .responseLengthMismatch(expected: 1, actual: 2),
            .emptyResponsePayload,
            .nak(command: 0x22, code: 3),
            .commandMismatch(expected: 1, actual: 2),
            .dataItemMismatch(expected: 1, actual: 2),
            .invalidUploadInitResponse,
            .invalidUploadExitResponse,
            .invalidBlockResponse,
            .blockNumberMismatch(expected: 1, actual: 2),
            .responseTooLarge(limit: 1, actual: 2),
            .tooManyBlocks(limit: 1),
            .invalidRequestPayload,
            .sizeOutOfRange(1),
        ]
        for error in bleCases {
            #expect(!error.diagnosticsCode.isEmpty)
            let mapped = ImportFailureMapper.map(error, importedCount: 0)
            if case .refused(let refusal) = mapped {
                #expect(!refusal.message.isEmpty)
            } else if error == .timeout {
                #expect(mapped == .sessionTimeout(importedCount: 0))
                #expect(
                    ImportFailureMapper.map(error, importedCount: 2)
                        == .sessionTimeout(importedCount: 2)
                )
            } else if case .unsupportedModel = error {
                #expect(mapped == .refused(.unsupportedModel(14)))
            } else if case .unsupportedLogFormat = error {
                #expect(mapped == .refused(.unsupportedProtocol("unknown log format 0xC0000000")))
            } else if case .malformedRDBI = error {
                #expect(mapped == .refused(.malformedResponse("malformed RDBI 0x8010")))
            } else {
                Issue.record("unexpected mapping for \(error): \(mapped)")
            }
        }

        for error in [
            PNFError.emptyStream,
            .invalidLength(1),
            .missingRequiredRecord(0x10),
            .unsupportedUnits(2),
        ] as [PNFError] {
            #expect(!error.diagnosticsCode.isEmpty)
        }
        for error in [
            PNFCompressionError.bitCountNotMultipleOfNine(blockIndex: 0, byteCount: 1),
            .emptyOutput,
            .invalidOutputLength(1),
        ] as [PNFCompressionError] {
            #expect(!error.diagnosticsCode.isEmpty)
        }
    }

    @Test func bleSessionRefusesUnsupportedFinalModelInDownloadedDive() async throws {
        let unsupported = PNFTest.stream(
            PNFTest.baseOpening()
                + [PNFTest.sample()] + PNFTest.baseClosing(includeFinal: false)
                + [PNFTest.final(model: 14)]
        )
        let entry = PNFManifestDive(fingerprint: 0x4444_4444, address: 0x0000_1000)
        let page = TranscriptGenerator.manifestPage(entries: [entry])
        let blocks = PNFCompression.compress(unsupported, maxTokensPerBlock: 128)
        var events = try deviceInfoEvents()
        events += try manifestEvents(page: page)
        events += try diveEvents(blocks: blocks)

        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let transport = FakeBleTransport(events: events)
        await expectImportFailure(.refused(.unsupportedModel(14))) {
            _ = try await pipeline.run(
                transport: transport,
                requestComputerName: testComputerName
            )
        }
        #expect(try await store.allSourceRecords().isEmpty)
        #expect(try await store.dives().isEmpty)
    }

    @Test func cancellationBeforeDiveLoopAndCancellationErrorFromTransportStopCleanly() async throws {
        let fixture = try FixtureLoader.loadTranscript()
        let events = transcriptEvents(for: fixture.exchanges)

        let manifestReads = fixture.exchanges
            .filter {
                $0.name != "end-session"
                    && !$0.name.hasPrefix("dive-")
                    && $0.name != "rdbi-log-upload"
                    || $0.name == "rdbi-log-upload"
            }
            .prefix { $0.name != "dive-1-init" }
            .flatMap(\.reads)
            .count
        // Cancel after the handshake and manifest have been read, before the
        // dive loop starts.
        let manifestOnlyReads = fixture.exchanges
            .filter {
                !$0.name.hasPrefix("dive-") && $0.name != "end-session"
            }
            .flatMap(\.reads)
            .count
        #expect(manifestReads >= manifestOnlyReads)

        let topControl = CancellationControl()
        let topGate = LaunchGate()
        let topTransport = CancellingBleTransport(
            events: events,
            cancelOnReadNumber: manifestOnlyReads,
            control: topControl
        )
        let topStore = InMemoryGoodDiveStore()
        let topPipeline = ImportPipeline(store: topStore, now: { Self.fixedDate })
        let topTask = Task {
            await topGate.wait()
            return try await topPipeline.run(
                transport: topTransport,
                requestComputerName: testComputerName
            )
        }
        await topControl.set(topTask)
        await topGate.open()
        let topResult = try await topTask.value
        #expect(topResult.wasCancelled)
        #expect(topResult.summary.imported == 0)
        #expect(try await topStore.allSourceRecords().isEmpty)

        let keptExchanges = fixture.exchanges.filter {
            $0.name != "end-session" && !$0.name.hasPrefix("dive-2-")
        }
        let keptEvents = transcriptEvents(for: keptExchanges)
        let cancelTransport = DisconnectingBleTransport(
            events: keptEvents,
            disconnectAfterReads: keptEvents.count,
            failure: .cancelled
        )
        let cancelStore = InMemoryGoodDiveStore()
        let log = ImportDiagnosticsLog()
        let cancelPipeline = ImportPipeline(
            store: cancelStore,
            diagnosticsLog: log,
            now: { Self.fixedDate }
        )
        let cancelResult = try await cancelPipeline.run(
            transport: cancelTransport,
            requestComputerName: testComputerName
        )
        #expect(cancelResult.wasCancelled)
        #expect(cancelResult.summary.imported == 1)
        #expect(try await cancelStore.allSourceRecords().count == 1)
        let closed = await cancelTransport.isClosed
        #expect(closed)
        let session = try #require(await log.latestSession())
        #expect(session.outcome == .cancelled)
    }

    @Test func identifiablyNamedTankFillsPresetCylinderCapacityOtherwiseRemainsEditable() async throws {
        let presetStream = PNFTest.stream(
            PNFTest.baseOpening(
                logVersion: 17,
                units: 0,
                diveMode: 6,
                aiMode: 5,
                opening6Record: PNFTest.opening6(
                    tank0Enabled: 1,
                    tank0Name: [0x31, 0x32],  // "12" -> 12 L preset
                    tank1Enabled: 0
                )
            )
                + [PNFTest.sample(tank0Word: 0x0F00)]
                + PNFTest.baseClosing()
        )
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let identified = try await pipeline.importDive(
            pnfData: presetStream,
            serial: "00000000"
        )
        let supplies = try await store.gasSupplies(diveID: identified.recordID)
        let supply = try #require(supplies.first)
        #expect(supply.cylinderSet.cylinder.preset == .twelveLitre)
        #expect(supply.cylinderSet.cylinder.waterCapacity.millilitres == 12_000)
        #expect(CylinderPresetCatalog.tankFactor(for: supply.cylinderSet).hundredths > 0)

        // Generic computer label ("T1") is not identifiable; capacity starts at
        // zero and the app provides the cylinder editor path.
        let genericStream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, units: 0, diveMode: 6, aiMode: 5)
                + [PNFTest.sample(tank0Word: 0x0F00)]
                + PNFTest.baseClosing()
        )
        let genericStore = InMemoryGoodDiveStore()
        let genericPipeline = ImportPipeline(store: genericStore, now: { Self.fixedDate })
        let generic = try await genericPipeline.importDive(
            pnfData: genericStream,
            serial: "00000000"
        )
        let genericSupply = try #require(try await genericStore.gasSupplies(diveID: generic.recordID).first)
        #expect(genericSupply.cylinderSet.cylinder.preset == .custom)
        #expect(genericSupply.cylinderSet.cylinder.waterCapacity.millilitres == 0)
    }

    @Test func unknownSerialCancelDisconnectsBeforeManifestWithNothingWritten() async throws {
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let transport = FakeBleTransport(events: try deviceInfoEvents())
        let prompts = PromptRecorder()

        let result = try await pipeline.run(
            transport: transport,
            requestComputerName: { serial in await prompts.record(serial) }
        )

        #expect(result.wasCancelled)
        #expect(result.summary.imported == 0)
        #expect(await prompts.serials == [DiveComputerSerial("00000000")])
        #expect(try await store.allDiveComputers().isEmpty)
        #expect(try await store.allDives().isEmpty)
        #expect(try await store.allSourceRecords().isEmpty)
        #expect(await transport.isClosed)
        let commands = try await transport.writes.map { chunk -> [UInt8] in
            var decoder = SlipStreamDecoder()
            let frames = try decoder.feed(BleSegmentation.stripReadPrefix(chunk))
            return [UInt8](try #require(frames.first).dropFirst(4))
        }
        #expect(commands.count == 5)
        #expect(commands.dropLast().allSatisfy { $0.first == 0x22 })
        #expect(!commands.contains { $0.first == 0x35 })
        #expect(commands.last == [0x2E, 0x90, 0x20, 0x00])
    }

    @Test func unknownSerialNamedImportCompletesAndRegistryHoldsTheName() async throws {
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let transport = FakeBleTransport(events: try oneDiveEvents(serial: "00000000"))
        let prompts = PromptRecorder(answer: "  My Peregrine TX  ")

        let result = try await pipeline.run(
            transport: transport,
            requestComputerName: { serial in await prompts.record(serial) }
        )

        #expect(result.summary.imported == 1)
        #expect(await prompts.serials == [DiveComputerSerial("00000000")])
        let computer = try #require(
            try await store.diveComputer(serial: DiveComputerSerial("00000000"))
        )
        #expect(computer.name == "My Peregrine TX")
        #expect(computer.model == "Peregrine TX")
        #expect(computer.firmware == "V105 Classic")
        #expect(computer.lastSeen == Self.fixedDate)
    }

    @Test func unnamedExistingSerialPromptsAndUpdatesTheExistingRecord() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("00000000")
        let earlier = Date(timeIntervalSince1970: 1_700_000_000)
        try await store.upsertDiveComputerMetadata(
            serial: serial,
            model: "Old model",
            firmware: "V000",
            lastSeen: earlier
        )
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let prompts = PromptRecorder(answer: "Renamed computer")

        let result = try await pipeline.run(
            transport: FakeBleTransport(events: try oneDiveEvents(serial: serial.rawValue)),
            requestComputerName: { promptedSerial in
                await prompts.record(promptedSerial)
            }
        )

        #expect(result.summary.imported == 1)
        #expect(await prompts.serials == [serial])
        let computer = try #require(try await store.diveComputer(serial: serial))
        #expect(computer.id == DeterministicUUID.diveComputer(serial: serial))
        #expect(computer.name == "Renamed computer")
        #expect(computer.model == "Peregrine TX")
        #expect(computer.firmware == "V105 Classic")
        #expect(computer.lastSeen == Self.fixedDate)
    }

    @Test func knownNamedSerialProceedsWithoutPromptAndRefreshesMetadata() async throws {
        let store = InMemoryGoodDiveStore()
        let serial = DiveComputerSerial("00000000")
        try await store.upsertDiveComputerMetadata(
            serial: serial,
            model: "Old model",
            firmware: "V000",
            lastSeen: Date(timeIntervalSince1970: 1_700_000_000)
        )
        try await store.setDiveComputerName("Named computer", for: serial)
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })
        let prompts = PromptRecorder(answer: "Should not be used")

        let result = try await pipeline.run(
            transport: FakeBleTransport(events: try oneDiveEvents(serial: serial.rawValue)),
            requestComputerName: { promptedSerial in
                await prompts.record(promptedSerial)
            }
        )

        #expect(result.summary.imported == 1)
        #expect(await prompts.serials.isEmpty)
        let computer = try #require(try await store.diveComputer(serial: serial))
        #expect(computer.name == "Named computer")
        #expect(computer.model == "Peregrine TX")
        #expect(computer.firmware == "V105 Classic")
        #expect(computer.lastSeen == Self.fixedDate)
    }

    @Test func twoSerialsWithTheSameFingerprintProduceDistinctDives() async throws {
        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Self.fixedDate })

        let first = try await pipeline.run(
            transport: FakeBleTransport(events: try oneDiveEvents(serial: "11111111")),
            requestComputerName: { _ in "Primary" }
        )
        let second = try await pipeline.run(
            transport: FakeBleTransport(events: try oneDiveEvents(serial: "22222222")),
            requestComputerName: { _ in "Backup" }
        )

        #expect(first.summary.imported == 1)
        #expect(second.summary.imported == 1)
        #expect(second.summary.refreshed == 0)
        let dives = try await store.dives()
        #expect(dives.count == 2)
        #expect(Set(dives.map(\.id)).count == 2)
        let records = try await store.allSourceRecords()
        #expect(records.count == 2)
        #expect(
            Set(records.map(\.computerSerial))
                == [DiveComputerSerial("11111111"), DiveComputerSerial("22222222")]
        )
        #expect(Set(records.map(\.fingerprint.rawValue)).count == 1)
        #expect(try await store.allDiveComputers().compactMap(\.name).sorted() == ["Backup", "Primary"])
    }
}
