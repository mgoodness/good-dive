import Foundation

/// Transport seam for the BLE V1 client. The CoreBluetooth adapter lives in
/// the app layer and implements this protocol; tests use
/// ``FakeBleTransport``.
public protocol BleTransport: Sendable {
    /// Writes one GATT chunk (already prefixed and SLIP-encoded by the
    /// client).
    func write(_ chunk: Data) async throws
    /// Returns the next GATT notification chunk. Throws
    /// `BleV1Error.timeout` when no notification arrives in time.
    func read() async throws -> Data
    /// Disconnects from the device.
    func close() async
}

/// In-memory scripted transport for deterministic BLE session tests.
public actor FakeBleTransport: BleTransport {
    public enum Event: Equatable, Sendable {
        case notification(Data)
        case timeout
    }

    private var events: [Event]
    public private(set) var writes: [Data] = []
    public private(set) var isClosed = false

    public init(events: [Event] = []) {
        self.events = events
    }

    public init(notifications: [Data]) {
        self.events = notifications.map { .notification($0) }
    }

    public var remainingEventCount: Int {
        events.count
    }

    public func write(_ chunk: Data) async throws {
        writes.append(chunk)
    }

    public func read() async throws -> Data {
        guard !events.isEmpty else {
            throw BleV1Error.timeout
        }
        switch events.removeFirst() {
        case .notification(let data):
            return data
        case .timeout:
            throw BleV1Error.timeout
        }
    }

    public func close() async {
        isClosed = true
    }
}
