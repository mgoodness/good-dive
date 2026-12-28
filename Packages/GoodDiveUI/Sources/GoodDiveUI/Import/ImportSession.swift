import Foundation
import GoodDiveDomain
import GoodDiveImport

/// Injectable foreground import session seam for the Import screen (#43).
///
/// The default implementation wraps `ImportPipeline` over a `BleTransport`
/// from the app-layer `BleTransportProvider`; tests use a scripted driver.
public protocol ImportSessionDriver: Sendable {
    /// Current Bluetooth permission/power precondition.
    func environmentState() async throws -> ImportEnvironmentState
    /// Runs one fresh manifest-driven import pass. `requestComputerName` asks
    /// the screen to name an unknown or unnamed dive computer; returning nil
    /// cancels the import before anything is downloaded or written.
    func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void,
        requestComputerName: @escaping @Sendable (DiveComputerSerial) async -> String?
    ) async throws -> ImportResult
    /// Opens the platform Bluetooth settings deep link for denied/off states.
    func openBluetoothSettings() async
}

public extension ImportSessionDriver {
    func runImport(
        onProgress: @escaping @Sendable (ImportProgressEvent) async -> Void
    ) async throws -> ImportResult {
        try await runImport(onProgress: onProgress, requestComputerName: { _ in nil })
    }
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
