@preconcurrency import CoreBluetooth
import Foundation
import GoodDiveImport
import GoodDiveUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// App-layer CoreBluetooth adapter implementing the package's `BleCentral`
/// seam (SPEC §4.1; ADR-0016). A scan collects every peripheral advertising
/// the Shearwater serial service over a bounded window — it no longer connects
/// to the first match — then connects exactly the identifier the session
/// chose. The pipeline still validates model identity via RDBI `0x8060`; the
/// advertised name is never trusted.
final class CoreBluetoothCentral: BleCentral, @unchecked Sendable {
    /// How long the scan keeps collecting after the first match, so a second
    /// computer in range is also seen before the selection policy decides.
    static let settleWindow: Duration = .seconds(2)

    init() {}

    func environmentState() async -> ImportEnvironmentState {
        let authorization = CBManager.authorization
        if authorization == .denied || authorization == .restricted {
            return .bluetoothAccessDenied
        }
        let probe = CoreBluetoothStateProbe()
        let state = await probe.currentState()
        switch state {
        case .poweredOn:
            return .ready
        case .poweredOff:
            return .bluetoothOff
        case .unauthorized:
            return .bluetoothAccessDenied
        default:
            return .bluetoothOff
        }
    }

    func scan(timeout: Duration) async throws -> [PeripheralDiscovery] {
        if await environmentState() == .bluetoothAccessDenied {
            throw ImportFailure.refused(
                .protocolViolation("Bluetooth access is denied")
            )
        }
        let scan = CoreBluetoothScan(timeout: timeout, settleWindow: Self.settleWindow)
        return try await scan.run()
    }

    func connect(identifier: String, timeout: Duration) async throws -> any BleTransport {
        if await environmentState() == .bluetoothAccessDenied {
            throw ImportFailure.refused(
                .protocolViolation("Bluetooth access is denied")
            )
        }
        guard let target = UUID(uuidString: identifier) else {
            throw ImportFailure.connectionTimeout
        }
        let transport = CoreBluetoothBleTransport(targetIdentifier: target)
        do {
            try await transport.connect(timeout: timeout)
            return transport
        } catch CoreBluetoothTransportError.authorizationDenied {
            await transport.close()
            throw ImportFailure.refused(
                .protocolViolation("Bluetooth access is denied")
            )
        } catch is CancellationError {
            await transport.close()
            throw CancellationError()
        } catch {
            if Task.isCancelled {
                await transport.close()
                throw CancellationError()
            }
            await transport.close()
            throw ImportFailure.connectionTimeout
        }
    }

    func openBluetoothSettings() async {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            await MainActor.run {
                UIApplication.shared.open(url)
            }
        }
        #elseif os(macOS)
        if let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
        ) {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

private nonisolated(unsafe) let shearwaterServiceUUID = CBUUID(
    string: "FE25C237-0ECE-443C-B0AA-E02033E7029D"
)

enum CoreBluetoothTransportError: Error, Sendable {
    case timeout
    case notConnected
    case authorizationDenied
    case noMatchingCharacteristic
    case noPeripheral
}

/// One-shot probe that reads the current `CBCentralManager.state`.
private final class CoreBluetoothStateProbe: NSObject, CBCentralManagerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.gooddive.bluetooth.state")
    private var central: CBCentralManager?
    private var continuation: CheckedContinuation<CBManagerState, Never>?
    private var finished = false

    func currentState() async -> CBManagerState {
        await withCheckedContinuation { continuation in
            queue.async {
                self.continuation = continuation
                self.central = CBCentralManager(
                    delegate: self,
                    queue: self.queue,
                    options: [CBCentralManagerOptionShowPowerAlertKey: false]
                )
                self.queue.asyncAfter(deadline: .now() + 1.0) {
                    self.finish(with: self.central?.state ?? .unknown)
                }
            }
        }
    }

    private func finish(with state: CBManagerState) {
        guard !finished else { return }
        finished = true
        continuation?.resume(returning: state)
        continuation = nil
        central?.delegate = nil
        central = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        finish(with: central.state)
    }
}

/// Collects every matching peripheral over a bounded window: it stops once a
/// settle window has passed since the first match (so several computers in
/// range are all seen) or when the overall timeout elapses with no match.
private final class CoreBluetoothScan: NSObject, CBCentralManagerDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.gooddive.bluetooth.scan")
    private let timeout: TimeInterval
    private let settleWindow: TimeInterval
    private var central: CBCentralManager?
    private var continuation: CheckedContinuation<[PeripheralDiscovery], Error>?
    private var discoveries: [String: PeripheralDiscovery] = [:]
    private var deadline: DispatchWorkItem?
    private var settle: DispatchWorkItem?
    private var finished = false

    init(timeout: Duration, settleWindow: Duration) {
        self.timeout = Self.seconds(timeout)
        self.settleWindow = Self.seconds(settleWindow)
    }

    func run() async throws -> [PeripheralDiscovery] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<[PeripheralDiscovery], Error>) in
                queue.async {
                    guard !Task.isCancelled else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    self.continuation = continuation
                    self.central = CBCentralManager(
                        delegate: self,
                        queue: self.queue,
                        options: [CBCentralManagerOptionShowPowerAlertKey: false]
                    )
                    let deadline = DispatchWorkItem {
                        self.finish()
                    }
                    self.deadline = deadline
                    self.queue.asyncAfter(deadline: .now() + self.timeout, execute: deadline)
                }
            }
        } onCancel: {
            queue.async { self.finish(throwing: CancellationError()) }
        }
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        Double(duration.components.seconds)
            + Double(duration.components.attoseconds) / 1e18
    }

    private func finish(throwing error: Error? = nil) {
        guard !finished else { return }
        finished = true
        deadline?.cancel()
        deadline = nil
        settle?.cancel()
        settle = nil
        central?.stopScan()
        central?.delegate = nil
        central = nil
        let continuation = self.continuation
        self.continuation = nil
        guard let continuation else { return }
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume(
                returning: discoveries.values.sorted { $0.identifier < $1.identifier }
            )
        }
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard !finished else { return }
        var poweredOn = false
        switch central.state {
        case .poweredOn:
            poweredOn = true
        case .unauthorized:
            finish(throwing: CoreBluetoothTransportError.authorizationDenied)
            return
        default:
            break
        }
        guard poweredOn else {
            // Powered off, unsupported, unknown or resetting: no matches.
            finish()
            return
        }
        central.scanForPeripherals(withServices: [shearwaterServiceUUID], options: nil)
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard !finished else { return }
        let identifier = peripheral.identifier.uuidString
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        discoveries[identifier] = PeripheralDiscovery(
            identifier: identifier,
            rssi: RSSI.intValue,
            advertisedName: advertisedName
        )
        guard settle == nil else { return }
        let settle = DispatchWorkItem {
            self.finish()
        }
        self.settle = settle
        queue.asyncAfter(deadline: .now() + settleWindow, execute: settle)
    }
}

/// Connected CoreBluetooth transport for one foreground import session.
private final class CoreBluetoothBleTransport: NSObject, BleTransport, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private nonisolated(unsafe) static let serviceUUID = shearwaterServiceUUID
    private nonisolated(unsafe) static let preferredCharacteristicUUID = CBUUID(
        string: "27B7570B-359E-45A3-91BB-CF7E70049BD2"
    )
    private static let readTimeoutSeconds: TimeInterval = 10

    private let targetIdentifier: UUID
    private let queue = DispatchQueue(label: "com.gooddive.bluetooth.transport")
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var connectTimeout: DispatchWorkItem?
    private var buffer: [Data] = []
    private var readContinuation: CheckedContinuation<Data, Error>?
    private var readTimeout: DispatchWorkItem?
    private var writeContinuations: [CheckedContinuation<Void, Error>] = []
    private var connected = false
    private var closed = false
    private var lastWriteAt: ContinuousClock.Instant?

    init(targetIdentifier: UUID) {
        self.targetIdentifier = targetIdentifier
    }

    func connect(timeout: Duration) async throws {
        let seconds = Double(timeout.components.seconds)
            + Double(timeout.components.attoseconds) / 1e18
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, Error>) in
                queue.async {
                    guard !Task.isCancelled else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    guard !self.closed else {
                        continuation.resume(throwing: CoreBluetoothTransportError.notConnected)
                        return
                    }
                    self.connectContinuation = continuation
                    let timeoutItem = DispatchWorkItem {
                        self.completeConnect(.failure(CoreBluetoothTransportError.timeout))
                    }
                    self.connectTimeout = timeoutItem
                    self.queue.asyncAfter(deadline: .now() + seconds, execute: timeoutItem)
                    self.central = CBCentralManager(
                        delegate: self,
                        queue: self.queue,
                        options: [CBCentralManagerOptionShowPowerAlertKey: false]
                    )
                }
            }
        } onCancel: {
            queue.async {
                self.cancelConnect()
            }
        }
    }

    private func cancelConnect() {
        completeConnect(.failure(CancellationError()))
    }

    func write(_ chunk: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                guard !self.closed,
                      self.connected,
                      let peripheral = self.peripheral,
                      let characteristic = self.characteristic
                else {
                    continuation.resume(throwing: CoreBluetoothTransportError.notConnected)
                    return
                }
                self.lastWriteAt = .now
                if characteristic.properties.contains(.writeWithoutResponse) {
                    peripheral.writeValue(chunk, for: characteristic, type: .withoutResponse)
                    continuation.resume()
                } else {
                    self.writeContinuations.append(continuation)
                    peripheral.writeValue(chunk, for: characteristic, type: .withResponse)
                }
            }
        }
    }

    func read() async throws -> Data {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Data, Error>) in
                queue.async {
                    guard !Task.isCancelled else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    if self.closed {
                        continuation.resume(throwing: BleV1Error.timeout)
                        return
                    }
                    if !self.buffer.isEmpty {
                        continuation.resume(returning: self.buffer.removeFirst())
                        return
                    }
                    guard self.readContinuation == nil else {
                        continuation.resume(throwing: BleV1Error.timeout)
                        return
                    }
                    self.readContinuation = continuation
                    let timeoutItem = DispatchWorkItem {
                        self.timeoutRead()
                    }
                    self.readTimeout = timeoutItem
                    self.queue.asyncAfter(
                        deadline: .now() + Self.readTimeoutSeconds,
                        execute: timeoutItem
                    )
                }
            }
        } onCancel: {
            queue.async {
                self.cancelRead()
            }
        }
    }

    private func cancelRead() {
        if let continuation = readContinuation {
            readContinuation = nil
            readTimeout?.cancel()
            readTimeout = nil
            continuation.resume(throwing: CancellationError())
        } else {
            failPending(CancellationError())
        }
    }

    func close() async {
        // Let the last write reach the computer before the link goes down; it
        // otherwise never sees the end of the session (#88, WriteFlushPolicy).
        let wait: Duration = await withCheckedContinuation { continuation in
            queue.async {
                let sinceLastWrite = self.lastWriteAt.map { ContinuousClock.now - $0 }
                let active = !self.closed && self.connected
                continuation.resume(
                    returning: active
                        ? WriteFlushPolicy.remainingWait(sinceLastWrite: sinceLastWrite)
                        : .zero
                )
            }
        }
        if wait > .zero {
            try? await Task.sleep(for: wait)
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                guard !self.closed else {
                    continuation.resume()
                    return
                }
                self.closed = true
                self.connectTimeout?.cancel()
                self.connectTimeout = nil
                self.readTimeout?.cancel()
                self.readTimeout = nil
                self.completeConnect(.failure(CoreBluetoothTransportError.notConnected))
                self.failPending(CoreBluetoothTransportError.notConnected)
                if let peripheral = self.peripheral {
                    self.central?.cancelPeripheralConnection(peripheral)
                }
                self.central?.delegate = nil
                self.peripheral?.delegate = nil
                self.peripheral = nil
                self.characteristic = nil
                self.central = nil
                continuation.resume()
            }
        }
    }

    private func completeConnect(_ result: Result<Void, Error>) {
        guard let continuation = connectContinuation else { return }
        connectContinuation = nil
        connectTimeout?.cancel()
        connectTimeout = nil
        switch result {
        case .success:
            continuation.resume()
        case .failure(let error):
            continuation.resume(throwing: error)
        }
    }

    private func failPending(_ error: Error) {
        if let continuation = readContinuation {
            readContinuation = nil
            readTimeout?.cancel()
            readTimeout = nil
            continuation.resume(throwing: error)
        }
        let writes = writeContinuations
        writeContinuations = []
        for continuation in writes {
            continuation.resume(throwing: error)
        }
    }

    private func timeoutRead() {
        guard let continuation = readContinuation else { return }
        readContinuation = nil
        readTimeout = nil
        continuation.resume(throwing: BleV1Error.timeout)
    }

    // MARK: CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            guard peripheral == nil, connectContinuation != nil else { return }
            let retrieved = central.retrievePeripherals(withIdentifiers: [targetIdentifier])
            guard let target = retrieved.first else {
                completeConnect(.failure(CoreBluetoothTransportError.noPeripheral))
                return
            }
            self.peripheral = target
            target.delegate = self
            central.connect(target, options: nil)
        case .unauthorized:
            completeConnect(.failure(CoreBluetoothTransportError.authorizationDenied))
        case .poweredOff, .unsupported, .unknown, .resetting:
            completeConnect(.failure(CoreBluetoothTransportError.notConnected))
        @unknown default:
            completeConnect(.failure(CoreBluetoothTransportError.notConnected))
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.serviceUUID])
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        completeConnect(.failure(error ?? CoreBluetoothTransportError.notConnected))
    }

    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        connected = false
        let disconnectError = error ?? CoreBluetoothTransportError.notConnected
        failPending(disconnectError)
        completeConnect(.failure(disconnectError))
    }

    // MARK: CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            completeConnect(.failure(error))
            return
        }
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            completeConnect(.failure(CoreBluetoothTransportError.notConnected))
            return
        }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        if let error {
            completeConnect(.failure(error))
            return
        }
        let characteristics = service.characteristics ?? []
        let preferred = characteristics.first {
            $0.uuid == Self.preferredCharacteristicUUID
                && $0.properties.contains(.notify)
                && ($0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse))
        }
        let fallback = characteristics.first {
            $0.properties.contains(.notify)
                && ($0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse))
        }
        guard let characteristic = preferred ?? fallback else {
            completeConnect(.failure(CoreBluetoothTransportError.noMatchingCharacteristic))
            return
        }
        self.characteristic = characteristic
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            completeConnect(.failure(error))
            return
        }
        guard characteristic.isNotifying else {
            completeConnect(.failure(CoreBluetoothTransportError.notConnected))
            return
        }
        connected = true
        completeConnect(.success(()))
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let error {
            failPending(error)
            return
        }
        guard let value = characteristic.value else { return }
        if let continuation = readContinuation {
            readContinuation = nil
            readTimeout?.cancel()
            readTimeout = nil
            continuation.resume(returning: value)
        } else {
            buffer.append(value)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard !writeContinuations.isEmpty else { return }
        let continuation = writeContinuations.removeFirst()
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }
}
