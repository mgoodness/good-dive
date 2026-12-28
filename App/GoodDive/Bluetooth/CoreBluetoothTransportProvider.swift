@preconcurrency import CoreBluetooth
import Foundation
import GoodDiveImport
import GoodDiveUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// App-layer CoreBluetooth adapter implementing the package's
/// `BleTransportProvider` seam (SPEC §4.1). Scans for the Shearwater serial
/// service, connects, discovers the notify/write characteristic, enables
/// notifications, and returns a `BleTransport`. The pipeline still validates
/// model identity via RDBI `0x8060` — the advertised name is never trusted.
final class CoreBluetoothTransportProvider: BleTransportProvider, @unchecked Sendable {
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

    func connect() async throws -> any BleTransport {
        if await environmentState() == .bluetoothAccessDenied {
            throw ImportFailure.refused(
                .protocolViolation("Bluetooth access is denied")
            )
        }
        let transport = CoreBluetoothBleTransport()
        do {
            try await transport.connect(
                timeout: .seconds(ImportFailure.connectTimeoutSeconds)
            )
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

enum CoreBluetoothTransportError: Error, Sendable {
    case timeout
    case notConnected
    case authorizationDenied
    case noMatchingCharacteristic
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

/// Connected CoreBluetooth transport for one foreground import session.
private final class CoreBluetoothBleTransport: NSObject, BleTransport, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private nonisolated(unsafe) static let serviceUUID = CBUUID(string: "FE25C237-0ECE-443C-B0AA-E02033E7029D")
    private nonisolated(unsafe) static let preferredCharacteristicUUID = CBUUID(
        string: "27B7570B-359E-45A3-91BB-CF7E70049BD2"
    )
    private static let readTimeoutSeconds: TimeInterval = 10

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
                self.central?.stopScan()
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
            if peripheral == nil, connectContinuation != nil {
                central.scanForPeripherals(withServices: [Self.serviceUUID], options: nil)
            }
        case .unauthorized:
            completeConnect(.failure(CoreBluetoothTransportError.authorizationDenied))
        case .poweredOff, .unsupported, .unknown, .resetting:
            completeConnect(.failure(CoreBluetoothTransportError.notConnected))
        @unknown default:
            completeConnect(.failure(CoreBluetoothTransportError.notConnected))
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard self.peripheral == nil else { return }
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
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
