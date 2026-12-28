import Foundation
import Testing
import GoodDiveDomain
import GoodDiveImport
@testable import GoodDiveUI

private struct FakeTransportProvider: BleCentral {
    let transport: FakeBleTransport

    func environmentState() async -> ImportEnvironmentState { .ready }
    func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        [PeripheralDiscovery(identifier: "peripheral-a", rssi: -50)]
    }
    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
        transport
    }
    func openBluetoothSettings() async {}
}

/// Production wiring of **Sync computer clock on import** (#83): the stored
/// setting, read when the import starts, decides whether the import writes the clock.
@Suite("Import clock sync setting")
struct ImportClockSyncSettingTests {
    private static let localSeconds: UInt32 = 0x6B31_84FB

    private func deviceEvents(_ payloads: [[UInt8]]) throws -> [FakeBleTransport.Event] {
        try payloads.flatMap { payload -> [FakeBleTransport.Event] in
            let packet = Data([0x01, 0xFF, UInt8(payload.count + 1), 0x00]) + Data(payload)
            return try BleSegmentation.encodeSegments(frame: SLIP.encode(packet), payloadSize: 75)
                .map { .notification($0) }
        }
    }

    private var handshake: [[UInt8]] {
        [
            [0x62, 0x80, 0x10] + Array("00000000".utf8),
            [0x62, 0x80, 0x11] + Array("V105 Classic".utf8),
            [0x62, 0x80, 0x60, 0x0D],
            [0x62, 0x80, 0x21, 0x01, 0x80, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x80],
        ]
    }

    /// Runs an import whose manifest never arrives; returns the commands written.
    private func writtenCommands(syncing enabled: Bool) async throws -> [[UInt8]] {
        let store = InMemoryGoodDiveStore()
        try await store.setDiveComputerName("Test Computer", for: DiveComputerSerial("00000000"))
        try await store.saveSettings(AppSettings(syncComputerClockOnImport: enabled))
        let transport = FakeBleTransport(
            events: try deviceEvents(handshake + [[0x6E, 0x90, 0x30]]) + [.timeout, .timeout, .timeout]
        )
        let session = ImportSessionDefaults.makeSessionDriver(
            store: store,
            central: FakeTransportProvider(transport: transport),
            diagnosticsLog: ImportDiagnosticsLog(),
            localSeconds: { Self.localSeconds }
        )

        _ = try? await session.runImport { _ in }

        return try await transport.writes.map { chunk in
            var decoder = SlipStreamDecoder()
            let frames = try decoder.feed(BleSegmentation.stripReadPrefix(chunk))
            return [UInt8](try #require(frames.first).dropFirst(4))
        }
    }

    @Test("toggle on writes the local wall-clock seconds right after the handshake")
    func enabledSettingWritesClock() async throws {
        let commands = try await writtenCommands(syncing: true)

        #expect(commands.count >= 5)
        #expect(commands[4] == [0x2E, 0x90, 0x30, 0x6B, 0x31, 0x84, 0xFB])
    }

    @Test("toggle off sends no clock write")
    func disabledSettingWritesNothing() async throws {
        let commands = try await writtenCommands(syncing: false)

        #expect(!commands.contains { $0.prefix(3) == [0x2E, 0x90, 0x30] })
    }

    private struct SettingsReadFailure: Error {}

    @Test("an unreadable setting skips the clock write")
    func unreadableSettingSkipsSync() async throws {
        let transport = FakeBleTransport(
            events: try deviceEvents(handshake + [[0x6E, 0x90, 0x30]]) + [.timeout, .timeout, .timeout]
        )
        let store = InMemoryGoodDiveStore()
        try await store.setDiveComputerName("Test Computer", for: DiveComputerSerial("00000000"))
        let session = PipelineImportSession(
            pipeline: ImportPipeline(store: store),
            central: FakeTransportProvider(transport: transport),
            localSeconds: { Self.localSeconds },
            syncClockOnImport: { throw SettingsReadFailure() }
        )

        _ = try? await session.runImport { _ in }

        let commands = try await transport.writes.map { chunk in
            var decoder = SlipStreamDecoder()
            let frames = try decoder.feed(BleSegmentation.stripReadPrefix(chunk))
            return [UInt8](try #require(frames.first).dropFirst(4))
        }
        #expect(commands.count >= 4)
        #expect(!commands.contains { $0.prefix(3) == [0x2E, 0x90, 0x30] })
    }

    @Test("the unreadable-setting warning names the skipped sync")
    func unreadableSettingWarningText() {
        let warning = PipelineImportSession.settingsUnreadableWarning
        #expect(warning.kind == .clockSyncFailed)
        #expect(warning.message == "Couldn't read settings, so the computer clock wasn't synced")
    }
}
