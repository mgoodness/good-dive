import Foundation
import GoodDiveImport

/// Injectable foreground import session seam for the Import screen (#43).
///
/// The default implementation wraps `ImportPipeline` over a `BleTransport`
/// from the app-layer `BleTransportProvider`; tests use a scripted driver.
public protocol ImportSessionDriver: Sendable {
    /// Current Bluetooth permission/power precondition.
    func environmentState() async throws -> ImportEnvironmentState
    /// Runs one fresh manifest-driven import pass.
    func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void
    ) async throws -> ImportResult
    /// Runs one manual **Clock sync** over its own fresh connection. Throws
    /// `ClockSyncFailure`, or `CancellationError` when cancelled.
    func syncClock() async throws -> ClockSyncResult
    /// Opens the platform Bluetooth settings deep link for denied/off states.
    func openBluetoothSettings() async
}

/// App-layer seam for CoreBluetooth scanning/connection and permission state.
///
/// The concrete CoreBluetooth adapter lives in the app target so packages and
/// `swift test` never require CoreBluetooth hardware or framework access.
public protocol BleTransportProvider: Sendable {
    func environmentState() async -> ImportEnvironmentState
    func connect() async throws -> any BleTransport
    func openBluetoothSettings() async
}
