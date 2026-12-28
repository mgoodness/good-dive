import Foundation
import GoodDiveDomain

/// One row in the Settings "Dive computers" list (ADR-0016): the registry
/// record's name/serial, connect metadata, last-seen date and dive count.
public struct DiveComputerSettingsRow: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let serial: DiveComputerSerial
    public let name: String?
    /// The user-chosen name or "Serial <serial>" when unnamed.
    public let displayName: String
    public let model: String?
    public let firmware: String?
    public let lastSeen: Date?
    public let lastSeenText: String?
    public let diveCount: Int

    public init(
        id: UUID,
        serial: DiveComputerSerial,
        name: String?,
        displayName: String,
        model: String?,
        firmware: String?,
        lastSeen: Date?,
        lastSeenText: String?,
        diveCount: Int
    ) {
        self.id = id
        self.serial = serial
        self.name = name
        self.displayName = displayName
        self.model = model
        self.firmware = firmware
        self.lastSeen = lastSeen
        self.lastSeenText = lastSeenText
        self.diveCount = diveCount
    }

    /// Forget name is enabled only while a name is set.
    public var canForgetName: Bool { name != nil }

    public var diveCountText: String {
        diveCount == 1 ? "1 dive" : "\(diveCount) dives"
    }
}
