import Foundation
import GoodDiveDomain

/// Device-local, unsynced scan knowledge (ADR-0016): the map from CoreBluetooth
/// peripheral identifier to **Dive computer** serial, recorded after each
/// successful connect, plus which peripheral the diver prefers. Kept in
/// `UserDefaults` beside the other device-local flags — never in the
/// `GoodDiveStore`, CloudKit or the export archive, because a peripheral
/// identifier means nothing on another device.
public final class PeripheralPreferences: @unchecked Sendable {
    /// Defaults keys under the `GoodDive` device-local namespace.
    public static let serialMapKey = "GoodDive.peripheralSerialMap.v1"
    public static let preferredPeripheralKey = "GoodDive.preferredPeripheral.v1"

    /// `UserDefaults` is thread-safe; the class wrapper is only to carry that
    /// across the strict-concurrency boundary.
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The **Dive computer** serial last connected through this peripheral
    /// identifier, or `nil` when this device has never seen it connect.
    public func serial(forPeripheral identifier: String) -> DiveComputerSerial? {
        guard let raw = serialMap()[identifier] else { return nil }
        return DiveComputerSerial(raw)
    }

    /// Records that `identifier` is `serial`'s peripheral. Any stale entry
    /// pointing another identifier at the same serial is dropped, so one
    /// computer keeps one current peripheral identifier.
    public func record(serial: DiveComputerSerial, forPeripheral identifier: String) {
        var map = serialMap()
        for (existingIdentifier, existingSerial) in map
        where existingSerial == serial.rawValue && existingIdentifier != identifier {
            map.removeValue(forKey: existingIdentifier)
        }
        map[identifier] = serial.rawValue
        defaults.set(map, forKey: Self.serialMapKey)
    }

    /// The peripheral identifier the diver chose to connect to automatically
    /// when in range, or `nil` when no computer is preferred.
    public var preferredPeripheral: String? {
        defaults.string(forKey: Self.preferredPeripheralKey)
    }

    /// Sets or clears (`nil`) the preferred peripheral identifier.
    public func setPreferredPeripheral(_ identifier: String?) {
        if let identifier, !identifier.isEmpty {
            defaults.set(identifier, forKey: Self.preferredPeripheralKey)
        } else {
            defaults.removeObject(forKey: Self.preferredPeripheralKey)
        }
    }

    private func serialMap() -> [String: String] {
        defaults.dictionary(forKey: Self.serialMapKey) as? [String: String] ?? [:]
    }
}
