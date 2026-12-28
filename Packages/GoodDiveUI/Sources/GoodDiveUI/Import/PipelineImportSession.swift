import Foundation
import GoodDiveDomain
import GoodDiveImport

/// Default production `ImportSessionDriver`: emits the connect phase, asks the
/// app-layer `BleCentral` to scan (collecting every matching peripheral), picks
/// one via `PeripheralSelection` or the diver's choice, connects it, then runs
/// a fresh manifest-driven `ImportPipeline` pass.
public struct PipelineImportSession: ImportSessionDriver {
    public let pipeline: ImportPipeline
    public let central: any BleCentral
    public let preferences: PeripheralPreferences
    public let configuration: BleSessionConfiguration
    public let context: ImportRunContext
    /// Bounded discovery window passed to the central's scan.
    public let scanTimeout: Duration
    /// Resolves a known computer's registry name for the picker rows.
    public let resolveComputerName: @Sendable (DiveComputerSerial) async -> String?
    private let localSeconds: @Sendable () -> UInt32
    private let syncClockOnImport: @Sendable () async throws -> Bool
    private let now: @Sendable () -> Date

    public init(
        pipeline: ImportPipeline,
        central: any BleCentral,
        preferences: PeripheralPreferences = PeripheralPreferences(),
        configuration: BleSessionConfiguration = BleSessionConfiguration(),
        context: ImportRunContext = ImportRunContext(),
        scanTimeout: Duration = .seconds(ImportFailure.connectTimeoutSeconds),
        resolveComputerName: @escaping @Sendable (DiveComputerSerial) async -> String? = { _ in nil },
        localSeconds: @escaping @Sendable () -> UInt32 = { LocalWallClock.seconds() },
        syncClockOnImport: @escaping @Sendable () async throws -> Bool = { false },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.localSeconds = localSeconds
        self.syncClockOnImport = syncClockOnImport
        self.now = now
        self.pipeline = pipeline
        self.central = central
        self.preferences = preferences
        self.configuration = configuration
        self.context = context
        self.scanTimeout = scanTimeout
        self.resolveComputerName = resolveComputerName
    }

    public func environmentState() async throws -> ImportEnvironmentState {
        await central.environmentState()
    }

    public func openBluetoothSettings() async {
        await central.openBluetoothSettings()
    }

    public func preferredComputerLabel() async -> String? {
        guard let identifier = preferences.preferredPeripheral else { return nil }
        guard let serial = preferences.serial(forPeripheral: identifier) else {
            // Preferred before its first successful connect has a serial yet.
            return "Preferred computer"
        }
        let name = await resolveComputerName(serial)
        return DiveComputer.displayName(serial: serial, name: name)
    }

    public func preferPeripheral(_ identifier: String) async {
        preferences.setPreferredPeripheral(identifier)
    }

    public func clearPreferredComputer() async {
        preferences.setPreferredPeripheral(nil)
    }

    public func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void,
        requestPeripheralChoice: @escaping @Sendable ([PeripheralOffer]) async -> String?,
        requestComputerName: @escaping @Sendable (DiveComputerSerial) async -> String?
    ) async throws -> ImportResult {
        if Task.isCancelled {
            return ImportResult(wasCancelled: true)
        }
        await onProgress(.connecting)
        let startedAt = now()
        let transport: any BleTransport
        let peripheralIdentifier: String
        do {
            let (identifier, connectedTransport) = try await connectPeripheral(
                requestPeripheralChoice: requestPeripheralChoice
            )
            guard !Task.isCancelled else {
                await connectedTransport.close()
                await pipeline.recordCancelledConnect(
                    context: context,
                    startedAt: startedAt,
                    endedAt: now()
                )
                return ImportResult(wasCancelled: true)
            }
            peripheralIdentifier = identifier
            transport = connectedTransport
        } catch ImportCancelledDuringScan.cancelled {
            await pipeline.recordCancelledConnect(
                context: context,
                startedAt: startedAt,
                endedAt: now()
            )
            return ImportResult(wasCancelled: true)
        } catch {
            if Task.isCancelled || error is CancellationError {
                await pipeline.recordCancelledConnect(
                    context: context,
                    startedAt: startedAt,
                    endedAt: now()
                )
                return ImportResult(wasCancelled: true)
            }
            await pipeline.recordConnectFailure(
                context: context,
                startedAt: startedAt,
                endedAt: now(),
                error: error
            )
            throw error
        }
        // An unreadable setting skips the sync and says so; it never blocks the import.
        var unreadableSetting: ImportWarning?
        let syncsClock: Bool
        do {
            syncsClock = try await syncClockOnImport()
        } catch {
            syncsClock = false
            unreadableSetting = Self.settingsUnreadableWarning
        }
        let preferences = self.preferences
        var result = try await pipeline.run(
            transport: transport,
            configuration: configuration,
            context: context,
            onProgress: { event in
                if case .computerIdentified(let computer) = event {
                    // The serial is only readable after the handshake, so the
                    // device-local peripheral map learns which computer this
                    // peripheral identifier is here (ADR-0016).
                    preferences.record(
                        serial: computer.serial,
                        forPeripheral: peripheralIdentifier
                    )
                }
                await onProgress(event)
            },
            autoClockSync: syncsClock ? localSeconds : nil,
            requestComputerName: requestComputerName
        )
        if let unreadableSetting {
            result.warnings.append(unreadableSetting)
        }
        return result
    }

    /// Scans, decides, and connects one peripheral. Returns the connected
    /// transport and the identifier it was connected through.
    private func connectPeripheral(
        requestPeripheralChoice: @escaping @Sendable ([PeripheralOffer]) async -> String?
    ) async throws -> (String, any BleTransport) {
        let discoveries = try await central.scan(timeout: scanTimeout)
        let decision = PeripheralSelection.decide(
            discoveries: discoveries,
            preferredIdentifier: preferences.preferredPeripheral
        )
        let identifier: String
        switch decision {
        case .noMatches:
            throw ImportFailure.connectionTimeout
        case .connect(let chosen):
            identifier = chosen
        case .askUser(let matches):
            let offers = await offers(for: matches)
            guard let chosen = await requestPeripheralChoice(offers) else {
                throw ImportCancelledDuringScan.cancelled
            }
            identifier = chosen
        }
        let transport = try await central.connect(
            identifier: identifier,
            timeout: .seconds(ImportFailure.connectTimeoutSeconds)
        )
        return (identifier, transport)
    }

    /// Picker rows: known computers keep their registry name, resolved from
    /// the device-local identifier map; advertised names are never shown.
    private func offers(for discoveries: [PeripheralDiscovery]) async -> [PeripheralOffer] {
        let preferences = self.preferences
        let base = PeripheralSelection.offers(
            for: discoveries,
            serial: { preferences.serial(forPeripheral: $0) },
            name: { _ in nil }
        )
        var resolved: [PeripheralOffer] = []
        for offer in base {
            var computerName: String?
            if let serial = offer.serial {
                computerName = await resolveComputerName(serial)
            }
            resolved.append(
                PeripheralOffer(
                    identifier: offer.identifier,
                    rssi: offer.rssi,
                    serial: offer.serial,
                    computerName: computerName
                )
            )
        }
        return resolved
    }

    static let settingsUnreadableWarning = ImportWarning(
        kind: .clockSyncFailed,
        identity: nil,
        logversion: nil,
        firmwareVersion: nil,
        message: "Couldn't read settings, so the computer clock wasn't synced"
    )
}

/// Internal signal that the diver cancelled the scan picker before connecting.
private enum ImportCancelledDuringScan: Error {
    case cancelled
}

/// Offline-safe fallback central used by previews and tests when no
/// CoreBluetooth app-layer adapter is injected.
public struct UnavailableBleCentral: BleCentral {
    public init() {}

    public func environmentState() async -> ImportEnvironmentState {
        .ready
    }

    public func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        []
    }

    public func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
        throw ImportFailure.connectionTimeout
    }

    public func openBluetoothSettings() async {}
}
