// PROTOTYPE — throwaway, not production.
//
// Question: what should the Settings screen look like?
// Three structurally different layouts of the same Settings content, switchable
// with ← / → or the floating bar at the bottom:
//
//   A — Logbook dialog style (Form + Section, fixed right-aligned 160 pt label
//       column, controls left-aligned in the second column, action buttons in
//       that column, hints under the control)
//   B — System Settings style (grouped Form, label leading / control trailing,
//       action buttons trailing, status messages under their row)
//   C — Category drill-in (sidebar list of categories with live summaries,
//       detail pane holding just the selected category)
//
// Run:  prototypes/settings-layout.sh            (opens variant A)
//       prototypes/settings-layout.sh b          (starts on B; a/b/c)
//
// No persistence: every control edits in-memory mock state only.

import AppKit
import SwiftUI

// MARK: - Mock data

let mockComputers: [(name: String?, serial: String, model: String, firmware: String, lastSeen: String, dives: Int)] = [
    (name: "Perry", serial: "12345678", model: "Peregrine TX", firmware: "105", lastSeen: "Today, 09:14", dives: 37),
    (name: nil, serial: "87654321", model: "Peregrine TX", firmware: "103", lastSeen: "12 Aug 2026", dives: 4),
]

// MARK: - Variant A: Logbook dialog style

private enum DialogMetrics {
    static let labelWidth: CGFloat = 160
    static let gap: CGFloat = 12
}

private struct DialogRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DialogMetrics.gap) {
            Text(label)
                .frame(width: DialogMetrics.labelWidth, alignment: .trailing)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct DialogField<Content: View>: View {
    let label: String
    var hint: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        DialogRow(label: label) {
            VStack(alignment: .leading, spacing: 4) {
                content
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let hint {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct VariantAHouseDialog: View {
    @State private var unit = 0
    @State private var bodyMass = ""
    @State private var planningSCR = ""
    @State private var teamSize = 3
    @State private var cylinder = 0
    @State private var syncOnImport = false
    @State private var restoreMode = 0

    var body: some View {
        Form {
            Section("Units & profile") {
                DialogField(label: "Display units") {
                    Picker("Display units", selection: $unit) {
                        Text("Metric").tag(0)
                        Text("Imperial").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                DialogField(label: "Body mass", hint: "Optional") {
                    HStack(spacing: 8) {
                        TextField("Body mass", text: $bodyMass, prompt: Text("82"))
                            .textFieldStyle(.roundedBorder)
                        Text("kg")
                            .foregroundStyle(.secondary)
                    }
                }
                DialogField(label: "Planning SCR", hint: "GUE default: 20 L/min") {
                    HStack(spacing: 8) {
                        TextField("Planning SCR", text: $planningSCR, prompt: Text("20"))
                            .textFieldStyle(.roundedBorder)
                        Text("L/min")
                            .foregroundStyle(.secondary)
                    }
                }
                DialogField(label: "Team size", hint: "Divers on the team, including you") {
                    HStack(spacing: 8) {
                        Text("\(teamSize)")
                        Stepper("Team size", value: $teamSize, in: 1...12)
                            .labelsHidden()
                    }
                }
                DialogField(label: "Default cylinder") {
                    Picker("Default cylinder", selection: $cylinder) {
                        Text("Unit default (D12 / AL80)").tag(0)
                        Text("D12 (24 L) · 200 bar").tag(1)
                        Text("AL80 · 207 bar").tag(2)
                        Text("HP100 · 232 bar").tag(3)
                    }
                }
            }

            Section {
                DialogField(label: "Sync clock on import") {
                    Toggle("Sync clock on import", isOn: $syncOnImport)
                }
            } header: {
                Text("Import")
            } footer: {
                Text("Sets the computer's clock to this device's local time at the start of each import.")
                    .foregroundStyle(.secondary)
            }

            Section("Dive computers") {
                ForEach(Array(mockComputers.enumerated()), id: \.offset) { _, computer in
                    DialogRow(label: computer.name ?? "Unnamed") {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Button("Rename") {}
                                    .buttonStyle(.bordered)
                                Button("Forget name") {}
                                    .buttonStyle(.bordered)
                                    .disabled(computer.name == nil)
                            }
                            if computer.name != nil {
                                Text("Serial \(computer.serial)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("Model \(computer.model) · Firmware \(computer.firmware)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Last seen \(computer.lastSeen) · \(computer.dives) dives")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("iCloud sync") {
                DialogField(label: "iCloud sync") {
                    Text("On · Private database")
                }
                DialogField(label: "Last synced") {
                    Text("Today, 09:20")
                }
                DialogField(label: "Account") {
                    Text("mgoodness@icloud.com")
                }
            }

            Section("Archive") {
                DialogField(label: "Export", hint: "Versioned zip: JSON + raw PNF") {
                    Button("Export archive…") {}
                        .buttonStyle(.bordered)
                }
                DialogField(label: "Restore mode") {
                    Picker("Restore mode", selection: $restoreMode) {
                        Text("Merge").tag(0)
                        Text("Replace").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                DialogField(label: "Restore") {
                    Button("Restore archive…") {}
                        .buttonStyle(.bordered)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Variant B: System Settings style

struct VariantBSystemSettings: View {
    @State private var unit = 0
    @State private var bodyMass = ""
    @State private var planningSCR = ""
    @State private var teamSize = 3
    @State private var cylinder = 0
    @State private var syncOnImport = false
    @State private var restoreMode = 0

    var body: some View {
        Form {
            Section {
                Picker("Display units", selection: $unit) {
                    Text("Metric").tag(0)
                    Text("Imperial").tag(1)
                }
                .pickerStyle(.segmented)

                LabeledContent("Diver body mass (optional)") {
                    HStack(spacing: 6) {
                        TextField("Optional", text: $bodyMass)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Text("kg")
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("Default planning SCR") {
                    HStack(spacing: 6) {
                        TextField("GUE default", text: $planningSCR)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Text("L/min")
                            .foregroundStyle(.secondary)
                    }
                }

                Stepper("Team size default: \(teamSize)", value: $teamSize, in: 1...12)

                Picker("Default cylinder", selection: $cylinder) {
                    Text("Unit default (D12 / AL80)").tag(0)
                    Text("D12 (24 L) · 200 bar").tag(1)
                    Text("AL80 · 207 bar").tag(2)
                    Text("HP100 · 232 bar").tag(3)
                }
            } header: {
                Text("Units & profile")
            }

            Section {
                Toggle("Sync computer clock on import", isOn: $syncOnImport)
            } header: {
                Text("Import")
            } footer: {
                Text("Sets the computer's clock to this device's local time at the start of each import.")
            }

            Section("Dive computers") {
                ForEach(Array(mockComputers.enumerated()), id: \.offset) { _, computer in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(computer.name ?? "Unnamed")
                                .font(.callout.weight(.semibold))
                            if computer.name != nil {
                                Text("Serial \(computer.serial)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("Model \(computer.model) · Firmware \(computer.firmware) · Last seen \(computer.lastSeen) · \(computer.dives) dives")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Button("Rename") {}
                            .buttonStyle(.bordered)
                        Button("Forget name") {}
                            .buttonStyle(.bordered)
                            .disabled(computer.name == nil)
                    }
                }
            }

            Section("iCloud sync") {
                LabeledContent("iCloud sync", value: "On · Private database")
                LabeledContent("Last synced", value: "Today, 09:20")
                LabeledContent("Account", value: "mgoodness@icloud.com")
            }

            Section("Archive") {
                HStack {
                    Spacer()
                    Button("Export archive…") {}
                        .buttonStyle(.bordered)
                }
                Text("Versioned zip: JSON + raw PNF")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)

                Picker("Restore mode", selection: $restoreMode) {
                    Text("Merge (keep existing)").tag(0)
                    Text("Replace (delete extras)").tag(1)
                }
                .pickerStyle(.segmented)

                HStack {
                    Spacer()
                    Button("Restore archive…") {}
                        .buttonStyle(.bordered)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Variant C: Category drill-in

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case unitsProfile = "Units & profile"
    case importSection = "Import"
    case computers = "Dive computers"
    case iCloudSync = "iCloud sync"
    case archive = "Archive"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .unitsProfile: "ruler"
        case .importSection: "arrow.down.circle"
        case .computers: "applewatch"
        case .iCloudSync: "icloud"
        case .archive: "archivebox"
        }
    }
}

private final class MockSettingsModel: ObservableObject {
    @Published var unit = 0
    @Published var bodyMass = ""
    @Published var planningSCR = ""
    @Published var teamSize = 3
    @Published var cylinder = 0
    @Published var syncOnImport = false
    @Published var restoreMode = 0

    var cylinderLabel: String {
        switch cylinder {
        case 1: "D12 (24 L)"
        case 2: "AL80"
        case 3: "HP100"
        default: "Unit default"
        }
    }

    func summary(for category: SettingsCategory) -> String {
        switch category {
        case .unitsProfile:
            let units = unit == 0 ? "Metric" : "Imperial"
            return "\(units) · Team \(teamSize) · \(cylinderLabel)"
        case .importSection:
            return syncOnImport ? "Clock sync on" : "Clock sync off"
        case .computers:
            return "\(mockComputers.count) computers"
        case .iCloudSync:
            return "On · Last synced 09:20"
        case .archive:
            return restoreMode == 0 ? "Merge restore" : "Replace restore"
        }
    }
}

struct VariantCCategoryDrillIn: View {
    @StateObject private var model = MockSettingsModel()
    @State private var selection: SettingsCategory? = .unitsProfile

    var body: some View {
        NavigationSplitView {
            List(SettingsCategory.allCases, selection: $selection) { category in
                HStack(spacing: 10) {
                    Image(systemName: category.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.rawValue)
                        Text(model.summary(for: category))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(category)
            }
            .navigationTitle("Settings")
            .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
        } detail: {
            detail(for: selection ?? .unitsProfile)
        }
        .navigationSplitViewStyle(.balanced)
    }

    @ViewBuilder
    private func detail(for category: SettingsCategory) -> some View {
        Form {
            switch category {
            case .unitsProfile:
                Section(category.rawValue) {
                    Picker("Display units", selection: $model.unit) {
                        Text("Metric").tag(0)
                        Text("Imperial").tag(1)
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("Diver body mass (optional)") {
                        HStack(spacing: 6) {
                            TextField("Optional", text: $model.bodyMass)
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                            Text("kg").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Default planning SCR") {
                        HStack(spacing: 6) {
                            TextField("GUE default", text: $model.planningSCR)
                                .textFieldStyle(.roundedBorder)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                            Text("L/min").foregroundStyle(.secondary)
                        }
                    }
                    Stepper("Team size default: \(model.teamSize)", value: $model.teamSize, in: 1...12)
                    Picker("Default cylinder", selection: $model.cylinder) {
                        Text("Unit default (D12 / AL80)").tag(0)
                        Text("D12 (24 L) · 200 bar").tag(1)
                        Text("AL80 · 207 bar").tag(2)
                        Text("HP100 · 232 bar").tag(3)
                    }
                }
            case .importSection:
                Section {
                    Toggle("Sync computer clock on import", isOn: $model.syncOnImport)
                } header: {
                    Text(category.rawValue)
                } footer: {
                    Text("Sets the computer's clock to this device's local time at the start of each import.")
                }
            case .computers:
                Section(category.rawValue) {
                    ForEach(Array(mockComputers.enumerated()), id: \.offset) { _, computer in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(computer.name ?? "Unnamed")
                                    .font(.callout.weight(.semibold))
                                Spacer()
                                Button("Rename") {}
                                    .buttonStyle(.bordered)
                                Button("Forget name") {}
                                    .buttonStyle(.bordered)
                                    .disabled(computer.name == nil)
                            }
                            if computer.name != nil {
                                Text("Serial \(computer.serial)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("Model \(computer.model) · Firmware \(computer.firmware)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Last seen \(computer.lastSeen) · \(computer.dives) dives")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            case .iCloudSync:
                Section(category.rawValue) {
                    LabeledContent("iCloud sync", value: "On · Private database")
                    LabeledContent("Last synced", value: "Today, 09:20")
                    LabeledContent("Account", value: "mgoodness@icloud.com")
                }
            case .archive:
                Section(category.rawValue) {
                    LabeledContent("Export archive", value: "Versioned zip: JSON + raw PNF")
                    Button("Export archive…") {}
                        .buttonStyle(.bordered)
                    Picker("Restore mode", selection: $model.restoreMode) {
                        Text("Merge (keep existing)").tag(0)
                        Text("Replace (delete extras)").tag(1)
                    }
                    .pickerStyle(.segmented)
                    Button("Restore archive…") {}
                        .buttonStyle(.bordered)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(category.rawValue)
    }
}

// MARK: - Switcher

enum SettingsVariant: Int, CaseIterable {
    case houseDialog
    case systemSettings
    case categoryDrillIn

    var key: String { String(UnicodeScalar(65 + rawValue)!) }
    var title: String {
        switch self {
        case .houseDialog: "Logbook dialog style"
        case .systemSettings: "System Settings style"
        case .categoryDrillIn: "Category drill-in"
        }
    }

    var next: SettingsVariant { Self(rawValue: (rawValue + 1) % Self.allCases.count)! }
    var previous: SettingsVariant { Self(rawValue: (rawValue + Self.allCases.count - 1) % Self.allCases.count)! }
}

final class PrototypeState: ObservableObject {
    @Published var variant: SettingsVariant = .houseDialog
}

struct PrototypeRoot: View {
    @ObservedObject var state: PrototypeState

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch state.variant {
                case .houseDialog: VariantAHouseDialog()
                case .systemSettings: VariantBSystemSettings()
                case .categoryDrillIn: VariantCCategoryDrillIn()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 12) {
                Button("◀") { state.variant = state.variant.previous }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Previous variant")
                Text("\(state.variant.key) — \(state.variant.title)")
                    .font(.callout.weight(.semibold))
                    .frame(minWidth: 190)
                Button("▶") { state.variant = state.variant.next }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next variant")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.black.opacity(0.82)))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            .padding(.bottom, 14)
        }
        .frame(minWidth: 392, minHeight: 640)
    }
}

// MARK: - Entry point

let state = PrototypeState()
if let first = CommandLine.arguments.dropFirst().first?.lowercased() {
    switch first {
    case "b": state.variant = .systemSettings
    case "c": state.variant = .categoryDrillIn
    default: break
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
    guard !(NSApp.keyWindow?.firstResponder is NSTextView) else { return event }
    switch event.keyCode {
    case 123:
        state.variant = state.variant.previous
        return nil
    case 124:
        state.variant = state.variant.next
        return nil
    default:
        return event
    }
}

let controller = NSHostingController(rootView: PrototypeRoot(state: state))
let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 560, height: 860),
    styleMask: [.titled, .closable, .miniaturizable, .resizable],
    backing: .buffered,
    defer: false
)
window.title = "PROTOTYPE — Settings layout (← / → to switch)"
window.contentViewController = controller
window.center()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
_ = monitor
app.run()
