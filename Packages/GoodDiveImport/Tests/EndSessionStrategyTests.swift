import Foundation
import Testing
@testable import GoodDiveImport

private actor StepRecorder: BleSessionObserver {
    private(set) var steps: [BleSessionStep] = []
    func recordStep(_ step: BleSessionStep) { steps.append(step) }
}

private func replyEvents(_ payload: [UInt8]) throws -> [FakeBleTransport.Event] {
    let packet = TranscriptGenerator.devicePacket(payload: Data(payload))
    return try BleSegmentation.encodeSegments(frame: SLIP.encode(packet), payloadSize: 75)
        .map { .notification($0) }
}

@Suite("End-of-session strategy (#88 experiment)")
struct EndSessionStrategyTests {
    @Test("the default strategy writes 0x9020 once and waits for nothing")
    func immediateIsDefault() async throws {
        let transport = FakeBleTransport(events: [])
        let recorder = StepRecorder()
        let session = BleSession(transport: transport, observer: recorder)

        try await session.endSession()

        #expect(BleSessionConfiguration().endSessionStrategy == .immediate)
        #expect(await transport.writes.count == 1)
        #expect(await recorder.steps.map(\.command) == ["WDBI 0x9020"])
    }

    @Test("settle strategy writes 0x9020 once, waits, and reads nothing")
    func settleWritesOnce() async throws {
        let transport = FakeBleTransport(events: [])
        let session = BleSession(
            transport: transport,
            configuration: BleSessionConfiguration(endSessionStrategy: .settle(milliseconds: 5))
        )
        let started = ContinuousClock.now

        try await session.endSession()

        #expect(ContinuousClock.now - started >= .milliseconds(5))
        #expect(await transport.writes.count == 1)
    }

    @Test("readReply records an accepted 0x9020 reply")
    func readReplyAccepted() async throws {
        let transport = FakeBleTransport(events: try replyEvents([0x6E, 0x90, 0x20]))
        let recorder = StepRecorder()
        let session = BleSession(
            transport: transport,
            configuration: BleSessionConfiguration(endSessionStrategy: .readReply),
            observer: recorder
        )

        try await session.endSession()

        let steps = await recorder.steps
        #expect(steps.map(\.command) == ["WDBI 0x9020", "end-session reply"])
        #expect(steps[1].outcome == .ok)
        #expect(steps[1].responseBytes == 3)
        #expect(await transport.remainingEventCount == 0)
    }

    @Test("readReply records a NAK and does not throw")
    func readReplyNAK() async throws {
        let transport = FakeBleTransport(events: try replyEvents([0x7F, 0x2E, 0x31]))
        let recorder = StepRecorder()
        let session = BleSession(
            transport: transport,
            configuration: BleSessionConfiguration(endSessionStrategy: .readReply),
            observer: recorder
        )

        try await session.endSession()

        let reply = try #require(await recorder.steps.last)
        #expect(reply.command == "end-session reply")
        #expect(reply.outcome == .error)
        #expect(reply.errorCode != nil)
    }

    @Test("readReply records silence as a timeout and does not throw")
    func readReplyTimeout() async throws {
        let transport = FakeBleTransport(events: [.timeout])
        let recorder = StepRecorder()
        let session = BleSession(
            transport: transport,
            configuration: BleSessionConfiguration(endSessionStrategy: .readReply),
            observer: recorder
        )

        try await session.endSession()

        let reply = try #require(await recorder.steps.last)
        #expect(reply.outcome == .error)
        #expect(reply.errorCode == BleV1Error.timeout.diagnosticsCode)
    }

    @Test("debug values parse into strategies and reject everything else")
    func parsesDebugValues() {
        #expect(EndSessionStrategy(debugValue: "immediate") == .immediate)
        #expect(EndSessionStrategy(debugValue: "settle:1500") == .settle(milliseconds: 1_500))
        #expect(EndSessionStrategy(debugValue: "readReply") == .readReply)
        #expect(EndSessionStrategy(debugValue: "settle:0") == nil)
        #expect(EndSessionStrategy(debugValue: "settle:abc") == nil)
        #expect(EndSessionStrategy(debugValue: "") == nil)
    }
}
