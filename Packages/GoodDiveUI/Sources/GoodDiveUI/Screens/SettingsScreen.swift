import SwiftUI
import UniformTypeIdentifiers
import GoodDiveDomain

/// Settings screen for Variant A (SPEC §3, §6.2, §6.4).
///
/// Edits units, optional body mass, default Planning SCR and team size through
/// the environment `AppShellViewModel` (which persists through `GoodDiveStore`);
/// shows non-blocking sync status and the export archive action.
public struct SettingsScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @State private var bodyMassText: String = ""
    @State private var planningSCRText: String = ""
    @State private var isRestoreImporterPresented = false
    @State private var restoreMode: ArchiveRestoreMode = .merge

    public init() {}

    public var body: some View {
        LoadStateView(state: shell.state) { settings in
            ScrollView {
                settingsContent(settings)
            }
        }
        .task {
            if shell.state.content == nil {
                await shell.load()
            }
            syncTextFields()
        }
        .onChange(of: shell.settings.displayUnitSystem) { _, _ in
            bodyMassText = shell.bodyMassDisplayText
            planningSCRText = shell.planningSCRDisplayText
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
    }

    private func settingsContent(_ settings: AppSettings) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings")
                .font(.title2.bold())

            SettingsCard(title: "Units & profile") {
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

                HStack {
                    Text("Diver body mass (optional)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    TextField("Optional", text: $bodyMassText)
                        .onChange(of: bodyMassText) { _, newText in
                            updateBodyMass(newText)
                        }
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    Text(shell.bodyMassUnitSymbol)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Default planning SCR")
                        .foregroundStyle(.secondary)
                    Spacer()
                    TextField("GUE default", text: $planningSCRText)
                        .onChange(of: planningSCRText) { _, newText in
                            updatePlanningSCR(newText)
                        }
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    Text(shell.planningSCRUnitSymbol)
                        .foregroundStyle(.secondary)
                }

                Stepper(
                    "Team size default: \(settings.teamSize)",
                    value: Binding(
                        get: { settings.teamSize },
                        set: { newValue in
                            Task { await shell.setTeamSize(newValue) }
                        }
                    ),
                    in: 1...12
                )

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


            SettingsCard(title: "Import") {
                Toggle(
                    "Sync computer clock on import",
                    isOn: Binding(
                        get: { settings.syncComputerClockOnImport },
                        set: { enabled in
                            Task { await shell.setSyncComputerClockOnImport(enabled) }
                        }
                    )
                )
                .accessibilityIdentifier("settings-sync-computer-clock-on-import")
                Text("Sets the computer's clock to this device's local time at the start of each import.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            SettingsCard(title: "Sync & backup") {
                SettingsRow(label: "iCloud sync", value: shell.syncStatus.settingsDetail)
                if let lastSynced = shell.syncStatus.lastSynced {
                    SettingsRow(
                        label: "Last synced",
                        value: lastSynced.formatted(date: .abbreviated, time: .shortened)
                    )
                }
                SettingsRow(label: "Account", value: shell.syncStatus.accountSummary)
                SettingsRow(label: "Export archive", value: "versioned zip (JSON + raw PNF)")

                HStack(spacing: 10) {
                    Button("Export archive…") {
                        Task { await shell.exportArchive() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(shell.isExporting)

                    if shell.isExporting {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if let message = shell.exportMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider()

                Picker("Restore mode", selection: $restoreMode) {
                    Text("Merge (keep existing)").tag(ArchiveRestoreMode.merge)
                    Text("Replace (delete extras)").tag(ArchiveRestoreMode.replace)
                }
                .pickerStyle(.segmented)

                HStack(spacing: 10) {
                    Button("Restore archive…") {
                        isRestoreImporterPresented = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(shell.isRestoring)

                    if shell.isRestoring {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                if let message = shell.restoreMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let reloadErrorMessage = shell.reloadErrorMessage {
                LoadErrorView(message: reloadErrorMessage)
            }
            if let errorMessage = shell.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    private func syncTextFields() {
        bodyMassText = shell.bodyMassDisplayText
        planningSCRText = shell.planningSCRDisplayText
    }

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

    private func updatePlanningSCR(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            Task { await shell.setPlanningSCR(nil) }
            return
        }
        guard let value = Decimal(string: trimmed) else { return }
        let unitSystem = shell.planningSCRUnitSystem
        Task { await shell.setPlanningSCR(SCR(value: value, unitSystem: unitSystem)) }
    }
}

struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.secondary.opacity(0.06))
        )
    }
}

struct SettingsRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
        }
        .font(.callout)
    }
}
