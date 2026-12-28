import Foundation
import GoodDiveDomain

/// One row in the Settings "Dive computers" list (ADR-0016): the registry
/// record plus its formatted last-seen date and visible dive count.
struct DiveComputerSettingsRow: Identifiable, Hashable, Sendable {
    let computer: DiveComputer
    let lastSeenText: String?
    let diveCount: Int

    var id: UUID { computer.id }
    var serial: DiveComputerSerial { computer.serial }
    var name: String? { DiveComputer.normalizedName(computer.name) }
    var displayName: String { computer.displayName }
    var model: String? { DiveComputer.normalizedName(computer.model) }
    var firmware: String? { DiveComputer.normalizedName(computer.firmware) }
    var lastSeen: Date? { computer.lastSeen }

    /// Forget is enabled only while a name is set.
    var canForgetName: Bool { name != nil }

    var diveCountText: String {
        diveCount == 1 ? "1 dive" : "\(diveCount) dives"
    }

    /// Settings row label: the chosen name, or "Unnamed" when unnamed.
    var settingsLabel: String { name ?? "Unnamed" }

    /// Serial caption shown under the name in Settings only when named.
    var serialCaption: String? { name == nil ? nil : serial.displayLabel }

    /// First Settings detail line: model and firmware.
    var modelFirmwareText: String {
        "Model \(model ?? "—") · Firmware \(firmware ?? "—")"
    }

    /// Second Settings detail line: last seen and dive count.
    var lastSeenDiveCountText: String {
        "Last seen \(lastSeenText ?? "—") · \(diveCountText)"
    }
}
