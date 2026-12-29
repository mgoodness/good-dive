import SwiftUI
import UniformTypeIdentifiers
import GoodDiveDomain

/// Settings screen for Variant A (SPEC §3, §6.2, §6.4).
///
/// Edits units and team size through the environment `AppShellViewModel`
/// (which persists through `GoodDiveStore`); shows non-blocking sync status
/// and the export archive action. Body mass is stored and wired through the
/// view-model helpers but its field is hidden until #67.
public struct SettingsScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @State private var bodyMassText: String = ""
    @State private var isRestoreImporterPresented = false
    @State private var restoreMode: ArchiveRestoreMode = .merge
    @State private var renamingComputer: DiveComputerSettingsRow?
    @State private var renameComputerText: String = ""

    public init() {}

    public var body: some View {
        LoadStateView(state: shell.state) { settings in
            Form {
                SettingsFormContent(
                    settings: settings,
                    bodyMassText: $bodyMassText,
                    restoreMode: $restoreMode,
                    onRename: { computer in
                        renameComputerText = computer.name ?? ""
                        renamingComputer = computer
                    },
                    onPresentRestoreImporter: {
                        isRestoreImporterPresented = true
                    }
                )
            }
            #if os(macOS)
                .formStyle(.grouped)
            #endif
        }
        .task {
            if shell.state.content == nil {
                await shell.load()
            }
            syncTextFields()
            await shell.loadDiveComputers()
        }
        .onChange(of: shell.settings.displayUnitSystem) { _, _ in
            bodyMassText = shell.bodyMassDisplayText
        }
        .fileImporter(
            isPresented: $isRestoreImporterPresented,
            allowedContentTypes: [.zip]
        ) { result in
            switch result {
            case .success(let url):
                let mode = restoreMode
                Task { await shell.restoreArchive(from: url, mode: mode) }
            case .failure(let error):
                shell.restoreMessage = "Could not open archive: \(error.localizedDescription)"
            }
        }
        .alert(
            "Delete existing data?",
            isPresented: Binding(
                get: { shell.pendingRestoreConfirmation != nil },
                set: { shown in
                    if !shown { shell.cancelPendingRestore() }
                }
            ),
            presenting: shell.pendingRestoreConfirmation
        ) { _ in
            Button("Cancel", role: .cancel) {
                shell.cancelPendingRestore()
            }
            Button("Delete and restore", role: .destructive) {
                Task { await shell.confirmPendingRestore() }
            }
        } message: { confirmation in
            Text(
                "Replace restore will delete \(confirmation.deletionPlan.totalCount) existing records not present in the archive. This cannot be undone."
            )
        }
        .alert(
            "Rename dive computer",
            isPresented: Binding(
                get: { renamingComputer != nil },
                set: { shown in
                    if !shown { renamingComputer = nil }
                }
            ),
            presenting: renamingComputer
        ) { computer in
            TextField("Name", text: $renameComputerText)
            Button("Cancel", role: .cancel) {
                renamingComputer = nil
            }
            Button("Save") {
                let name = renameComputerText
                renamingComputer = nil
                Task { await shell.renameDiveComputer(computer.serial, to: name) }
            }
        } message: { computer in
            Text(computer.serial.displayLabel)
        }
    }

    private func syncTextFields() {
        bodyMassText = shell.bodyMassDisplayText
    }
}

/// The Settings sections, matching the house `EditorDialogField` row style
/// used by the Edit logbook dialog (SPEC §6.2).
struct SettingsFormContent: View {
    let settings: AppSettings
    @Binding var bodyMassText: String
    @Binding var restoreMode: ArchiveRestoreMode
    let onRename: (DiveComputerSettingsRow) -> Void
    let onPresentRestoreImporter: () -> Void

    @Environment(AppShellViewModel.self) private var shell

    var body: some View {
        errorSections
        unitsAndProfileSection
        importSection
        peopleSection
        operatorsSection
        tripsSection
        diveComputersSection
        iCloudSyncSection
        archiveSection
    }

    // MARK: Errors

    private var errorMessages: [String] {
        [shell.reloadErrorMessage, shell.errorMessage, shell.diveComputersErrorMessage]
            .compactMap { $0 }
    }

    private var errorSections: some View {
        ForEach(Array(errorMessages.enumerated()), id: \.offset) { _, message in
            Section {
                EditorDialogErrorBanner(message: message)
            }
        }
    }

    // MARK: Units & profile

    private var unitsAndProfileSection: some View {
        Section("Units & profile") {
            EditorDialogField("Display units") {
                Picker(
                    "Display units",
                    selection: Binding(
                        get: { settings.displayUnitSystem },
                        set: { unitSystem in
                            Task { await shell.setDisplayUnitSystem(unitSystem) }
                        }
                    )
                ) {
                    Text("Metric").tag(UnitSystem.metric)
                    Text("Imperial").tag(UnitSystem.imperial)
                }
                .pickerStyle(.segmented)
            }

            // Body mass: post-v1, UI hidden until #67. Re-enable this field;
            // AppSettings.bodyMass and the view-model body-mass helpers are kept.
            // EditorDialogField("Body mass", hint: "Optional") {
            //     HStack(spacing: 8) {
            //         TextField("Body mass", text: $bodyMassText)
            //             .textFieldStyle(.roundedBorder)
            //             .multilineTextAlignment(.leading)
            //             .onChange(of: bodyMassText) { _, newText in
            //                 updateBodyMass(newText)
            //             }
            //             #if os(iOS)
            //             .keyboardType(.decimalPad)
            //             #endif
            //         Text(shell.bodyMassUnitSymbol)
            //             .foregroundStyle(.secondary)
            //             .accessibilityHidden(true)
            //     }
            // }

            EditorDialogField("Team size", hint: "Divers on the team, including you") {
                HStack(spacing: 8) {
                    Text("\(settings.teamSize)")
                        .monospacedDigit()
                    Stepper(
                        "Team size",
                        value: Binding(
                            get: { settings.teamSize },
                            set: { newValue in
                                Task { await shell.setTeamSize(newValue) }
                            }
                        ),
                        in: 1...12
                    )
                }
            }

            EditorDialogField("Default cylinder") {
                Picker(
                    "Default cylinder",
                    selection: Binding(
                        get: {
                            settings.hasExplicitDefaultCylinder
                                ? settings.defaultCylinder
                                : nil
                        },
                        set: { cylinder in
                            if let cylinder {
                                Task { await shell.setDefaultCylinder(cylinder) }
                            } else {
                                Task { await shell.clearExplicitDefaultCylinder() }
                            }
                        }
                    )
                ) {
                    Text("Unit default (D12 / AL80)")
                        .tag(DefaultCylinder?.none)
                    ForEach(DefaultCylinder.publishedOptions, id: \.self) { cylinder in
                        Text(cylinder.displayLabel(unitSystem: settings.displayUnitSystem))
                            .tag(Optional(cylinder))
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("settings-default-cylinder")
            }
        }
    }

    // MARK: Import

    private var importSection: some View {
        Section {
            EditorDialogField("Sync clock on import") {
                Toggle(
                    "Sync clock on import",
                    isOn: Binding(
                        get: { settings.syncComputerClockOnImport },
                        set: { enabled in
                            Task { await shell.setSyncComputerClockOnImport(enabled) }
                        }
                    )
                )
                .accessibilityIdentifier("settings-sync-computer-clock-on-import")
            }
        } header: {
            Text("Import")
        } footer: {
            Text("Sets the computer's clock to this device's local time at the start of each import.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: People

    private var peopleSection: some View {
        Section {
            Button("Manage people") {
                shell.openPeople()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("settings-manage-people")
        } header: {
            Text("People")
        } footer: {
            Text("Create, rename and delete reusable people without editing a dive.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Operators

    private var operatorsSection: some View {
        Section {
            Button("Manage operators") {
                shell.openOperators()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("settings-manage-operators")
        } header: {
            Text("Operators")
        } footer: {
            Text("Create, edit and delete dive shops, resorts and liveaboards.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Trips

    private var tripsSection: some View {
        Section {
            Button("Manage trips") {
                shell.openTrips()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("settings-manage-trips")
        } header: {
            Text("Trips")
        } footer: {
            Text("Create, edit and delete the trips that group your dives.")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Dive computers

    private var diveComputersSection: some View {
        Section("Dive computers") {
            if shell.diveComputers.isEmpty {
                Text("No dive computers yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(shell.diveComputers) { computer in
                    SettingsDiveComputerRow(
                        computer: computer,
                        onRename: { onRename(computer) },
                        onForget: {
                            Task { await shell.forgetDiveComputerName(computer.serial) }
                        }
                    )
                }
            }
        }
    }

    // MARK: iCloud sync

    private var iCloudSyncSection: some View {
        Section("iCloud sync") {
            EditorDialogRow(label: "iCloud sync") {
                Text(shell.syncStatus.settingsDetail)
            }
            if let lastSynced = shell.syncStatus.lastSynced {
                EditorDialogRow(label: "Last synced") {
                    Text(lastSynced.formatted(date: .abbreviated, time: .shortened))
                }
            }
            EditorDialogRow(label: "Account") {
                Text(shell.syncStatus.accountSummary)
            }
        }
    }

    // MARK: Archive

    private var archiveSection: some View {
        Section("Archive") {
            SettingsArchiveActionRow(
                title: "Export archive…",
                caption: "Versioned zip: JSON + raw PNF",
                message: shell.exportMessage,
                isWorking: shell.isExporting,
                isDisabled: shell.isExporting,
                action: {
                    Task { await shell.exportArchive() }
                }
            )

            EditorDialogField("Restore mode") {
                Picker("Restore mode", selection: $restoreMode) {
                    Text("Merge").tag(ArchiveRestoreMode.merge)
                    Text("Replace").tag(ArchiveRestoreMode.replace)
                }
                .pickerStyle(.segmented)
            }

            SettingsArchiveActionRow(
                title: "Restore archive…",
                caption: nil,
                message: shell.restoreMessage,
                isWorking: shell.isRestoring,
                isDisabled: shell.isRestoring,
                action: onPresentRestoreImporter
            )
        }
    }

    // MARK: Input handling

    private func updateBodyMass(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            Task { await shell.setBodyMass(nil) }
            return
        }
        guard let value = Decimal(string: trimmed) else { return }
        let unit = shell.settings.displayUnitSystem.massUnit
        Task { await shell.setBodyMass(UnitConversion.mass(value, in: unit)) }
    }
}

/// Labelless Settings action row: the button sits in the control column
/// aligned with the fields above it, with its captions beneath.
struct SettingsArchiveActionRow: View {
    let title: String
    let caption: String?
    let message: String?
    let isWorking: Bool
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        EditorDialogRow(label: "") {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Button(title, action: action)
                        .buttonStyle(.bordered)
                        .disabled(isDisabled)
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// One Dive computer row in Settings: the shared dialog row grid with the
/// name (or "Unnamed") and optional serial caption in the label column.
struct SettingsDiveComputerRow: View {
    let computer: DiveComputerSettingsRow
    let onRename: () -> Void
    let onForget: () -> Void

    var body: some View {
        EditorDialogRow(label: {
            VStack(alignment: .trailing, spacing: 2) {
                Text(computer.settingsLabel)
                if let serialCaption = computer.serialCaption {
                    Text(serialCaption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Button("Rename", action: onRename)
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("dive-computer-rename-\(computer.serial.rawValue)")
                    Button("Forget", action: onForget)
                        .buttonStyle(.bordered)
                        .disabled(!computer.canForgetName)
                        .accessibilityIdentifier("dive-computer-forget-\(computer.serial.rawValue)")
                }
                Text(computer.modelFirmwareText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(computer.lastSeenDiveCountText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
