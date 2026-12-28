import SwiftUI
import GoodDiveDomain
import GoodDiveImport

/// BLE-only foreground import screen content, driven entirely by
/// `ImportViewModel` values (SPEC §4.3, §6.2; ADR-0012).
struct ImportView: View {
    let model: ImportViewModel
    let presentation: ImportScreenPresentation

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Import")
                    .font(.title2.bold())

                if let reloadError = model.reloadErrorMessage {
                    LoadErrorView(message: reloadError)
                }

                connectionCard

                clockSyncCard

                if let failureMessage = model.failureMessage {
                    failureCard(message: failureMessage)
                }

                if let summary = model.lastSummary {
                    summaryCard(summary: summary)
                }

                diagnosticsCard
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
    }

    private var connectionCard: some View {
        ImportCard(title: "Peregrine TX over Bluetooth") {
            Text("Foreground Bluetooth LE import from your Shearwater Peregrine TX. There is no file import.")
                .font(.callout)
                .foregroundStyle(.secondary)

            if model.isRunning {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    if let description = ImportPresentation.progressDescription(for: model.phase) {
                        Text(description)
                            .font(.callout)
                    }
                    Spacer(minLength: 0)
                    Button("Cancel") {
                        model.cancelImport()
                    }
                    .buttonStyle(.bordered)
                }
                if !model.liveSkipped.isEmpty {
                    skippedList(model.liveSkipped)
                }
            } else if presentation.environmentState != .ready {
                VStack(alignment: .leading, spacing: 8) {
                    Text(presentation.environmentState.message)
                        .font(.callout)
                    HStack(spacing: 10) {
                        if let title = model.recoveryActionTitle {
                            Button(title) {
                                Task { await model.performRecovery() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        Button("Refresh") {
                            Task { await model.refreshEnvironment() }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            } else {
                Button("Scan for computer") {
                    model.startImport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canStartImport)
                if let guidance = model.scanGuidance {
                    Text(guidance)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var clockSyncCard: some View {
        ImportCard(title: "Clock sync") {
            Text("Clock sync writes this device's current local time to the dive computer. Run it before diving if you changed time zones.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                if model.isSyncingClock {
                    ProgressView()
                        .controlSize(.small)
                }
                if let message = ImportPresentation.clockSyncMessage(model.clockSyncStatus) {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(clockSyncStatusStyle)
                }
                Spacer(minLength: 0)
                if model.isSyncingClock {
                    Button("Cancel") {
                        model.cancelClockSync()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button("Sync computer clock") {
                        model.syncClock()
                    }
                    .buttonStyle(.bordered)
                    .disabled(!model.canSyncClock)
                }
            }
        }
    }

    private var clockSyncStatusStyle: HierarchicalShapeStyle {
        if case .failed = model.clockSyncStatus { .primary } else { .secondary }
    }

    private func failureCard(message: String) -> some View {
        ImportCard(title: "Import stopped") {
            Text(message)
                .font(.callout)
            if case .failed(let failure) = model.phase {
                switch failure {
                case .connectionTimeout, .sessionTimeout, .disconnected:
                    Button("Retry") {
                        model.retry()
                    }
                    .buttonStyle(.bordered)
                    .disabled(!model.canStartImport)
                case .refused:
                    EmptyView()
                }
            }
        }
    }

    private func summaryCard(summary: ImportSummary) -> some View {
        ImportCard(title: "Last import") {
            if case .completed(_, let wasCancelled) = model.phase, wasCancelled {
                Text("Import cancelled — completed dives were saved.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(ImportPresentation.summaryLine(summary))
                .font(.callout)
            if let note = ImportPresentation.autoClockSyncNote(model.lastClockSync) {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !model.lastWarnings.isEmpty {
                ForEach(Array(model.lastWarnings.enumerated()), id: \.offset) { _, warning in
                    Text(warning.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !summary.skipped.isEmpty {
                skippedList(summary.skipped)
            }
        }
    }

    private var diagnosticsCard: some View {
        ImportCard(title: "Import diagnostics") {
            Text("Local only — not synced and excluded from the export archive. The last 10 sessions stay on this device.")
                .font(.callout)
                .foregroundStyle(.secondary)

            if presentation.diagnosticsSessions.isEmpty {
                Text("No import sessions recorded yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(presentation.diagnosticsSessions.enumerated()), id: \.offset) { _, session in
                        Text(ImportPresentation.diagnosticsSessionLine(session))
                            .font(.caption.monospaced())
                    }
                }
            }

            ShareLink(item: presentation.diagnosticsText) {
                Label("Export diagnostics", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .disabled(presentation.diagnosticsText.isEmpty)
        }
    }

    private func skippedList(_ skipped: [ImportSkippedDive]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(skipped.enumerated()), id: \.offset) { _, entry in
                VStack(alignment: .leading, spacing: 1) {
                    Text(ImportPresentation.skippedIdentityText(entry))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(entry.reason)
                        .font(.callout)
                }
            }
        }
    }
}

private struct ImportCard<Content: View>: View {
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
