import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveImport

@Suite("PNF decoder")
struct PNFDecoderTests {
    @Test func decodesOpeningClosingFinalAndSampleCoreFields() throws {
        let timestamp: UInt32 = 1_766_486_121
        let stream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, units: 1, diveMode: 6, aiMode: 0, gasMask: 0x0001)
                + [
                    PNFTest.sample(
                        depthRaw: 82,
                        decoStopDepthRaw: 30,
                        timeToSurfaceMinutes: 42,
                        circuitPPO2: 0,
                        gasO2: 21,
                        gasHe: 0,
                        decoStopTimeMinutes: 5,
                        statusFlags: 0x12,
                        temperatureRaw: 74,
                        setpoint: 0,
                        cns: 12,
                        rbt: 0xFA,
                        tank0Word: 0xFFFF,
                        tank1Word: 0xFFFF
                    ),
                    PNFTest.sample(
                        depthRaw: 120,
                        statusFlags: 0x12,
                        temperatureRaw: 74,
                        tank0Word: 0xFFFF,
                        tank1Word: 0xFFFF
                    ),
                ]
                + PNFTest.baseClosing(maxDepthRaw: 510, diveTimeSeconds: 3528)
        )
        let dive = try PNFDecoder.decode(stream)
        // timestamp default in opening0 helper is 1_766_486_121
        #expect(dive.timestampUnix == timestamp)
        #expect(dive.diveNumber == nil)
        #expect(dive.fingerprint == [0x69, 0x4A, 0x70, 0x69])
        #expect(dive.units == .imperial)
        #expect(dive.gfLow == 50)
        #expect(dive.gfHigh == 85)
        #expect(dive.waterDensityKgM3 == 1020)
        #expect(dive.waterType == .salt)
        #expect(dive.atmosphericPressureMbar == 1013)
        #expect(dive.logVersion == 17)
        #expect(dive.diveMode == .ocRec)
        #expect(dive.aiMode == .off)
        #expect(dive.sampleIntervalMilliseconds == 10_000)
        #expect(dive.maxDepthRaw == 510)
        #expect(dive.deviceDurationSeconds == 3528)
        #expect(dive.serial == 0)
        #expect(dive.firmwareBCD == 0xA5)
        #expect(dive.firmwareVersion == 105)
        #expect(dive.model == 13)
        #expect(dive.samples.count == 2)

        let first = try #require(dive.samples.first)
        #expect(first.timeMilliseconds == 10_000)
        #expect(first.depthRaw == 82)
        #expect(first.decoStopDepthRaw == 30)
        #expect(first.timeToSurfaceMinutes == 42)
        #expect(first.gasO2Percent == 21)
        #expect(first.gasHePercent == 0)
        #expect(first.decoStopTimeMinutes == 5)
        #expect(first.statusFlags == 0x12)
        #expect(first.temperatureRaw == 74)
        #expect(first.cnsHundredths == 12)
        #expect(first.rbtMinutes == nil)
        #expect(!first.isCCR)

        let second = try #require(dive.samples.last)
        #expect(second.timeMilliseconds == 20_000)
        #expect(second.depthRaw == 120)
    }

    @Test func metricUnitsAndFreshWater() throws {
        let stream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, units: 0)
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.units == .metric)
        #expect(dive.waterDensityKgM3 == 1020)
        #expect(dive.waterType == .salt)

        let fresh = PNFTest.stream(
            [
                PNFTest.opening0(units: 0), PNFTest.opening1(), PNFTest.opening2(), PNFTest.opening3(densityKgM3: 1000),
                PNFTest.opening4(logVersion: 17), PNFTest.opening5(), PNFTest.opening6(), PNFTest.opening7(),
                PNFTest.sample(),
            ]
                + PNFTest.baseClosing()
        )
        #expect(try PNFDecoder.decode(fresh).waterType == .fresh)
    }

    @Test func rbtReportedOnlyBelowSpecialThreshold() throws {
        let stream = PNFTest.stream(
            PNFTest.baseOpening()
                + [
                    PNFTest.sample(rbt: 10),
                    PNFTest.sample(rbt: 0xEF),
                    PNFTest.sample(rbt: 0xF0),
                    PNFTest.sample(rbt: 0xFF),
                ]
                + PNFTest.baseClosing()
        )
        let dive = try PNFDecoder.decode(stream)
        #expect(dive.samples.map(\.rbtMinutes) == [10, 239, nil, nil])
    }

    @Test func decodeCompressedBlocksDecompressesThenParses() throws {
        let plain = PNFTest.stream(
            PNFTest.baseOpening()
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        let blocks = PNFCompression.compress(plain)
        let dive = try PNFDecoder.decode(compressedBlocks: blocks)
        #expect(dive.samples.count == 1)
    }

    @Test func rejectsNonMultipleOfRecordSize() {
        #expect(throws: PNFError.invalidLength(33)) {
            try PNFDecoder.decode(Data(count: 33))
        }
    }

    @Test func rejectsEmptyStream() {
        #expect(throws: PNFError.emptyStream) {
            try PNFDecoder.decode(Data())
        }
    }

    @Test func rejectsMissingRequiredOpeningAndClosingRecords() {
        var missingOpening = PNFTest.baseOpening()
        missingOpening.remove(at: 0)
        let missingOpeningStream = PNFTest.stream(missingOpening + PNFTest.baseClosing())
        #expect(throws: PNFError.missingRequiredRecord(0x10)) {
            try PNFDecoder.decode(missingOpeningStream)
        }

        var missingClosing = PNFTest.baseClosing()
        missingClosing.remove(at: 2)  // closing 2 (0x22)
        let missingClosingStream = PNFTest.stream(PNFTest.baseOpening() + [PNFTest.sample()] + missingClosing)
        #expect(throws: PNFError.missingRequiredRecord(0x22)) {
            try PNFDecoder.decode(missingClosingStream)
        }
    }

    @Test func rejectsUnsupportedUnitsFlag() {
        let stream = PNFTest.stream(
            PNFTest.baseOpening(units: 2)
                + [PNFTest.sample()]
                + PNFTest.baseClosing()
        )
        #expect(throws: PNFError.unsupportedUnits(2)) {
            try PNFDecoder.decode(stream)
        }
    }

    @Test func observedFixturesShareExpectedInvariants() throws {
        let summary = try FixtureLoader.loadObservedSummary()
        #expect(summary.dives.count == 61)
        for dive in summary.dives {
            #expect(dive.model == 13)
            #expect(dive.firmwareBCD == 165)
            #expect(dive.logVersion == 17)
            #expect(dive.diveMode == 6)
            #expect(dive.unitsImperial == 1)
            #expect(dive.aiMode == 0)
            #expect([1020, 1030].contains(Int(dive.densityKgM3)))
            #expect(dive.samples > 0)
            #expect(dive.bytes % 32 == 0)
        }
    }

    @Test func allObservedFixturesParseMatchingSummary() throws {
        let fixtures = try FixtureLoader.loadObserved()
        #expect(fixtures.count == 61)
        for fixture in fixtures {
            let summary = fixture.summary
            let dive = try PNFDecoder.decode(fixture.data)

            #expect(dive.timestampUnix == summary.timestampUTC, "\(summary.file) timestamp")
            let expectedFingerprint: [UInt8] = [
                UInt8((summary.timestampUTC >> 24) & 0xFF),
                UInt8((summary.timestampUTC >> 16) & 0xFF),
                UInt8((summary.timestampUTC >> 8) & 0xFF),
                UInt8(summary.timestampUTC & 0xFF),
            ]
            #expect(dive.fingerprint == expectedFingerprint, "\(summary.file) fingerprint")
            #expect(dive.units.rawValue == summary.unitsImperial, "\(summary.file) units")
            #expect(dive.waterDensityKgM3 == summary.densityKgM3, "\(summary.file) density")
            #expect(dive.diveMode.rawValue == summary.diveMode, "\(summary.file) divemode")
            #expect(dive.aiMode.rawValue == summary.aiMode, "\(summary.file) ai mode")
            #expect(dive.logVersion == summary.logVersion, "\(summary.file) logversion")
            #expect(dive.maxDepthRaw == summary.maxDepthRaw, "\(summary.file) max depth")
            #expect(dive.deviceDurationSeconds == summary.diveTimeSeconds, "\(summary.file) duration")
            #expect(dive.samples.count == summary.samples, "\(summary.file) samples")
            #expect(dive.model == summary.model, "\(summary.file) model")
            #expect(dive.firmwareBCD == summary.firmwareBCD, "\(summary.file) firmware")
            #expect(dive.firmwareVersion == 105, "\(summary.file) firmware version")

            #expect(dive.sampleIntervalMilliseconds == 10_000)
            #expect(dive.serial == 0)
            #expect(dive.decompressionModel == .buhlmann)
            #expect(dive.waterType == (summary.densityKgM3 == 1000 ? .fresh : .salt))
            #expect(!dive.isSidemount)
            #expect(dive.tanks.count == 4)
            #expect(dive.tanks.map(\.name) == ["T1", "T2", "T3", "T4"])
            #expect(dive.gasMixes.map(\.index) == [0])
            #expect(dive.gasMixes[0].oxygenPercent > 0)
            #expect(dive.gasMixes[0].heliumPercent == 0)

            var previousTime: UInt32 = 0
            for (index, sample) in dive.samples.enumerated() {
                let expectedTime = UInt32(index + 1) * dive.sampleIntervalMilliseconds
                #expect(sample.timeMilliseconds == expectedTime, "\(summary.file) sample \(index) time")
                #expect(sample.timeMilliseconds > previousTime, "\(summary.file) sample time monotonic")
                previousTime = sample.timeMilliseconds
                #expect(sample.pressures.count == 2, "\(summary.file) sample \(index) pressure count")
                #expect(
                    sample.pressures.allSatisfy { $0.rawWord == 0xFFFF && $0.value == .gap(.aiOff) },
                    "\(summary.file) sample \(index) pressure gaps"
                )
            }
        }
    }

    @Test func decodesDiveNumberFromOpeningRecordAndPreservesItThroughImport() async throws {
        let stream = PNFTest.stream(
            PNFTest.baseOpening(logVersion: 17, units: 0, diveNumber: 88)
                + [PNFTest.sample(depthRaw: 100, tank0Word: 0x0000)]
                + PNFTest.baseClosing()
        )
        let parsed = try PNFDecoder.decode(stream)
        #expect(parsed.diveNumber == 88)

        let store = InMemoryGoodDiveStore()
        let pipeline = ImportPipeline(store: store, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let outcome = try await pipeline.importDive(pnfData: stream, serial: "00000000")
        let record = try #require(try await store.sourceRecord(id: outcome.recordID))
        #expect(record.diveNumber == 88)
        let dive = try #require(try await store.dive(id: outcome.recordID))
        #expect(dive.diveNumber == 88)
    }

    @Test func observedFixturesCarryComputerDiveNumbers() throws {
        let fixtures = try FixtureLoader.loadObserved()
        let first = try #require(fixtures.first)
        let parsed = try PNFDecoder.decode(first.data)
        #expect(parsed.diveNumber == 88)
    }
}
