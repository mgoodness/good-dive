import Foundation
import GoodDiveDomain

/// One matching dive computer found during the scan window. `identifier` is
/// the CoreBluetooth peripheral identifier string of this device; the
/// advertised name is carried only for completeness and is never used for
/// identity (SPEC §4.4; ADR-0016).
public struct PeripheralDiscovery: Equatable, Sendable {
    public let identifier: String
    public let rssi: Int
    public let advertisedName: String?

    public init(identifier: String, rssi: Int, advertisedName: String? = nil) {
        self.identifier = identifier
        self.rssi = rssi
        self.advertisedName = advertisedName
    }
}

/// One row offered to the diver when the scan cannot pick a computer on its
/// own. The label comes from the device-local identifier→serial map plus the
/// synced registry name — never from the advertised name.
public struct PeripheralOffer: Equatable, Sendable, Identifiable {
    public let identifier: String
    public let rssi: Int
    public let serial: DiveComputerSerial?
    public let computerName: String?

    public init(
        identifier: String,
        rssi: Int,
        serial: DiveComputerSerial? = nil,
        computerName: String? = nil
    ) {
        self.identifier = identifier
        self.rssi = rssi
        self.serial = serial
        self.computerName = computerName
    }

    public var id: String { identifier }

    /// The known **Dive computer**'s display name, or "Unknown computer" when
    /// this peripheral identifier has never completed a connect.
    public var displayName: String {
        guard let serial else { return "Unknown computer" }
        return DiveComputer.displayName(serial: serial, name: computerName)
    }

    /// Signal strength shown beside the computer.
    public var signalText: String {
        "\(rssi) dBm"
    }
}

/// What a completed scan implies: connect to one peripheral, ask the diver to
/// choose among several, or report that nothing matched.
public enum ScanDecision: Equatable, Sendable {
    case connect(identifier: String)
    case askUser([PeripheralDiscovery])
    case noMatches
}

/// Pure scan selection policy (ADR-0016): a preferred peripheral in range
/// wins; one match with no conflicting preference connects as before; several
/// matches, or a single match that is not the preferred peripheral, ask the
/// diver.
public enum PeripheralSelection {
    public static func decide(
        discoveries: [PeripheralDiscovery],
        preferredIdentifier: String?
    ) -> ScanDecision {
        let sorted = sortedStrongestFirst(discoveries)
        if let preferredIdentifier,
            sorted.contains(where: { $0.identifier == preferredIdentifier })
        {
            return .connect(identifier: preferredIdentifier)
        }
        guard !sorted.isEmpty else { return .noMatches }
        if sorted.count == 1 && preferredIdentifier == nil {
            return .connect(identifier: sorted[0].identifier)
        }
        return .askUser(sorted)
    }

    /// Builds the picker rows from a scan's discoveries, strongest signal
    /// first, resolving each peripheral identifier to its known computer.
    public static func offers(
        for discoveries: [PeripheralDiscovery],
        serial: (String) -> DiveComputerSerial?,
        name: (DiveComputerSerial) -> String?
    ) -> [PeripheralOffer] {
        sortedStrongestFirst(discoveries).map { discovery in
            let knownSerial = serial(discovery.identifier)
            return PeripheralOffer(
                identifier: discovery.identifier,
                rssi: discovery.rssi,
                serial: knownSerial,
                computerName: knownSerial.flatMap(name)
            )
        }
    }

    /// Deduplicates repeated advertisements for one peripheral, keeping its
    /// strongest signal, then orders strongest signal first (higher RSSI is
    /// closer), breaking ties by identifier for determinism.
    private static func sortedStrongestFirst(
        _ discoveries: [PeripheralDiscovery]
    ) -> [PeripheralDiscovery] {
        var strongest: [String: PeripheralDiscovery] = [:]
        for discovery in discoveries {
            if let existing = strongest[discovery.identifier],
                existing.rssi >= discovery.rssi
            {
                continue
            }
            strongest[discovery.identifier] = discovery
        }
        return strongest.values.sorted { lhs, rhs in
            if lhs.rssi != rhs.rssi { return lhs.rssi > rhs.rssi }
            return lhs.identifier < rhs.identifier
        }
    }
}
