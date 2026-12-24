import Foundation
import Testing
@testable import GoodDiveImport

@Suite("Fake BLE transport")
struct FakeTransportTests {
    @Test func recordsWritesAndDeliversScriptedNotifications() async throws {
        let transport = FakeBleTransport(events: [
            .notification(Data([0x01, 0x02])),
            .timeout,
        ])
        let initialRemaining = await transport.remainingEventCount
        #expect(initialRemaining == 2)

        try await transport.write(Data([0xAA]))
        try await transport.write(Data([0xBB]))
        let writes = await transport.writes
        #expect(writes == [Data([0xAA]), Data([0xBB])])

        let first = try await transport.read()
        #expect(first == Data([0x01, 0x02]))

        do {
            _ = try await transport.read()
            Issue.record("expected timeout event")
        } catch let error as BleV1Error {
            #expect(error == .timeout)
        }

        let emptyRemaining = await transport.remainingEventCount
        #expect(emptyRemaining == 0)
        do {
            _ = try await transport.read()
            Issue.record("expected timeout on empty script")
        } catch let error as BleV1Error {
            #expect(error == .timeout)
        }

        let closedBefore = await transport.isClosed
        #expect(!closedBefore)
        await transport.close()
        let closedAfter = await transport.isClosed
        #expect(closedAfter)
    }

    @Test func notificationConvenienceInitializerBuildsEvents() async throws {
        let transport = FakeBleTransport(notifications: [Data([0x03])])
        let remaining = await transport.remainingEventCount
        #expect(remaining == 1)
        let next = try await transport.read()
        #expect(next == Data([0x03]))
    }
}
