import Foundation
import GoodDiveDomain
import GoodDiveImport

/// Injectable foreground import session seam for the Import screen (#43).
///
/// The default implementation wraps `ImportPipeline` over a `BleTransport`
/// from the app-layer `BleCentral`; tests use a scripted driver.
public protocol ImportSessionDriver: Sendable {
    /// Current Bluetooth permission/power precondition.
    func environmentState() async throws -> ImportEnvironmentState
    /// Runs one fresh manifest-driven import pass. `requestPeripheralChoice`
    /// asks the screen to pick among several matching peripherals and returns
    /// the chosen identifier, or nil to cancel; `requestComputerName` asks the
    /// screen to name an unknown or unnamed dive computer, returning nil to
    /// cancel before anything is downloaded or written.
    func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void,
        requestPeripheralChoice: @escaping @Sendable ([PeripheralOffer]) async -> String?,
        requestComputerName: @escaping @Sendable (DiveComputerSerial) async -> String?
    ) async throws -> ImportResult
    /// Opens the platform Bluetooth settings deep link for denied/off states.
    func openBluetoothSettings() async
    /// Label of the computer preferred for automatic connection on this
    /// device (its name or "Serial …"), or nil when none is preferred.
    func preferredComputerLabel() async -> String?
    /// Marks the peripheral with this identifier preferred, so the next scan
    /// connects to it automatically when in range.
    func preferPeripheral(_ identifier: String) async
    /// Clears the preferred computer; the next scan asks again.
    func clearPreferredComputer() async
}

public extension ImportSessionDriver {
    func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void
    ) async throws -> ImportResult {
        try await runImport(
            onProgress: onProgress,
            requestPeripheralChoice: { _ in nil },
            requestComputerName: { _ in nil }
        )
    }

    func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void,
        requestComputerName: @escaping @Sendable (DiveComputerSerial) async -> String?
    ) async throws -> ImportResult {
        try await runImport(
            onProgress: onProgress,
            requestPeripheralChoice: { _ in nil },
            requestComputerName: requestComputerName
        )
    }

    func preferredComputerLabel() async -> String? { nil }
    func preferPeripheral(_ identifier: String) async {}
    func clearPreferredComputer() async {}
}

/// App-layer seam for CoreBluetooth scanning/connection and permission state.
///
/// A scan collects every matching peripheral over a bounded discovery window
/// (instead of connecting to the first match), then the session connects to
/// exactly one identifier. The concrete CoreBluetooth adapter lives in the app
/// target so packages and `swift test` never require CoreBluetooth hardware or
/// framework access; tests use a fake central.
public protocol BleCentral: Sendable {
    func environmentState() async -> ImportEnvironmentState
    /// Collects matching peripherals until the discovery window closes, then
    /// returns them. Returns an empty list when nothing matched in the window.
    func scan(timeout: Duration) async throws -> [PeripheralDiscovery]
    /// Connects to the peripheral with this CoreBluetooth identifier.
    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport
    func openBluetoothSettings() async
}
