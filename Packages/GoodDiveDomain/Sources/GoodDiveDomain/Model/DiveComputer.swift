import Foundation

/// A physical dive computer identified by its canonical serial, optionally
/// given a user-chosen name plus model, firmware and last-seen metadata
/// (GLOSSARY: Dive computer; ADR-0016).
///
/// Its UUID is derived deterministically from the canonical serial so two
/// devices that backfill or name the same computer converge on one record.
/// Dives and Source records keep referencing the bare serial with no foreign
/// key, so names are looked up from this registry rather than stored on dives.
public struct DiveComputer: Identifiable, Hashable, Sendable, Codable {
    public let serial: DiveComputerSerial
    public var name: String?
    public var model: String?
    public var firmware: String?
    public var lastSeen: Date?

    /// Deterministic UUID derived from the canonical serial (ADR-0002).
    public var id: UUID {
        DeterministicUUID.diveComputer(serial: serial)
    }

    public init(
        serial: DiveComputerSerial,
        name: String? = nil,
        model: String? = nil,
        firmware: String? = nil,
        lastSeen: Date? = nil
    ) {
        self.serial = serial
        self.name = name
        self.model = model
        self.firmware = firmware
        self.lastSeen = lastSeen
    }

    /// Trims surrounding whitespace and treats a blank name as no name, so
    /// clearing a computer's name (forgetting it) removes the text.
    public static func normalizedName(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines),
            !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }

    /// User-facing label: the user-chosen name or `Serial <serial>` when
    /// unnamed (ADR-0016).
    public static func displayName(serial: DiveComputerSerial, name: String?) -> String {
        normalizedName(name) ?? serial.displayLabel
    }

    /// User-facing label for this registry record.
    public var displayName: String {
        Self.displayName(serial: serial, name: name)
    }

    /// Settings-list ordering: display label case-insensitively ascending,
    /// then serial ascending.
    public static func ordering(_ lhs: DiveComputer, _ rhs: DiveComputer) -> Bool {
        let comparison = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
        if comparison == .orderedSame {
            return lhs.serial.rawValue < rhs.serial.rawValue
        }
        return comparison == .orderedAscending
    }
}
