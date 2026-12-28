import Foundation
import Testing
@testable import GoodDiveImport

private func responseEvents(_ payloads: [[UInt8]]) throws -> [FakeBleTransport.Event] {
    try payloads.flatMap { payload -> [FakeBleTransport.Event] in
        let packet = TranscriptGenerator.devicePacket(payload: Data(payload))
        return try BleSegmentation.encodeSegments(frame: SLIP.encode(packet), payloadSize: 75)
            .map { .notification($0) }
    }
}

private func expectedWrite(_ payload: [UInt8]) throws -> [Data] {
    let packet = try BleV1Packet.encodeRequest(payload: Data(payload))
    return try BleSegmentation.encodeWrites(frame: SLIP.encode(packet))
}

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

@Suite("Clock sync protocol")
struct ClockSyncProtocolTests {
    // 2026-12-27 21:36:59 local wall clock = 0x6B3184FB (hardware probe, #81).
    private static let localSeconds: UInt32 = 0x6B31_84FB

    @Test func clockWriteSendsFourByteBigEndianLocalSeconds() async throws {
        let transport = FakeBleTransport(events: try responseEvents([[0x6E, 0x90, 0x30]]))
        let session = BleSession(transport: transport)

        try await session.writeClock(localSeconds: Self.localSeconds)

        let writes = await transport.writes
        #expect(writes == (try expectedWrite([0x2E, 0x90, 0x30, 0x6B, 0x31, 0x84, 0xFB])))
    }

    @Test func clockWriteNakIsNotRetried() async throws {
        let transport = FakeBleTransport(events: try responseEvents([[0x7F, 0x2E, 0x22]]))
        let session = BleSession(transport: transport)

        await expectError(BleV1Error.nak(command: 0x2E, code: 0x22)) {
            try await session.writeClock(localSeconds: Self.localSeconds)
        }

        let writes = await transport.writes
        #expect(writes.count == (try expectedWrite([0x2E, 0x90, 0x30, 0x6B, 0x31, 0x84, 0xFB])).count)
    }

    @Test func clockWriteTimeoutRetriesThenFails() async throws {
        let transport = FakeBleTransport(events: [.timeout, .timeout, .timeout])
        let session = BleSession(transport: transport)

        await expectError(BleV1Error.timeout) {
            try await session.writeClock(localSeconds: Self.localSeconds)
        }

        let single = try expectedWrite([0x2E, 0x90, 0x30, 0x6B, 0x31, 0x84, 0xFB])
        let writes = await transport.writes
        #expect(writes == single + single + single)
    }

    @Test func clockWriteTimeoutThenSuccessRecovers() async throws {
        let events = [FakeBleTransport.Event.timeout] + (try responseEvents([[0x6E, 0x90, 0x30]]))
        let transport = FakeBleTransport(events: events)
        let session = BleSession(transport: transport)

        try await session.writeClock(localSeconds: Self.localSeconds)
    }

    @Test func clockReadParsesFourByteBigEndianLocalSeconds() async throws {
        let transport = FakeBleTransport(
            events: try responseEvents([[0x62, 0x90, 0x30, 0x6B, 0x31, 0x84, 0xA8]])
        )
        let session = BleSession(transport: transport)

        let seconds = try await session.readClock()

        #expect(seconds == 0x6B31_84A8)
        let writes = await transport.writes
        #expect(writes == (try expectedWrite([0x22, 0x90, 0x30])))
    }

    @Test func clockReadNakSurfacesAsNak() async throws {
        let transport = FakeBleTransport(events: try responseEvents([[0x7F, 0x22, 0x31]]))
        let session = BleSession(transport: transport)

        await expectError(BleV1Error.nak(command: 0x22, code: 0x31)) {
            _ = try await session.readClock()
        }
    }

    @Test func clockReadMalformedLengthIsRejected() async throws {
        let transport = FakeBleTransport(events: try responseEvents([[0x62, 0x90, 0x30, 0x6B, 0x31]]))
        let session = BleSession(transport: transport)

        await expectError(BleV1Error.malformedRDBI(id: 0x9030)) {
            _ = try await session.readClock()
        }
    }
}
