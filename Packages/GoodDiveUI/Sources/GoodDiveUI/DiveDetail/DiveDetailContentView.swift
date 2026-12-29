import SwiftUI
import GoodDiveDomain

/// Dive detail content: header, profile with Pressure gaps, logbook metadata,
/// linked weight check, equipment, derived values (SCR, surface interval) and
/// read-only imported data with Override provenance (SPEC §2.1, §2.4, §5.2).
struct DiveDetailContentView: View {
    @State private var model: DiveDetailViewModel
    @State private var showLogbookEditor = false
    @State private var showMergeSheet = false
    @State private var gasSupplyEditingDraft: DiveGasSupplyDraft?
    @State private var pendingGasSupplyDeletion: GasSupply?

    private let displayUnitSystem: UnitSystem
    private let defaultCylinder: DefaultCylinder
    private let hasExplicitDefaultCylinder: Bool
    private let onBack: () -> Void
    private let onOpenDive: (UUID) -> Void
    private let onDeleted: (Set<UUID>) -> Void

    init(
        store: any GoodDiveStore,
        editingService: DiveEditingService?,
        diveID: UUID,
        displayUnitSystem: UnitSystem,
        defaultCylinder: DefaultCylinder = .fallback,
        hasExplicitDefaultCylinder: Bool = false,
        onBack: @escaping () -> Void,
        onOpenDive: @escaping (UUID) -> Void,
        onDeleted: ((Set<UUID>) -> Void)? = nil
    ) {
        _model = State(
            initialValue: DiveDetailViewModel(
                store: store,
                editingService: editingService ?? DiveEditingService(store: store),
                diveID: diveID,
                displayUnitSystem: displayUnitSystem,
                defaultCylinder: defaultCylinder,
                hasExplicitDefaultCylinder: hasExplicitDefaultCylinder
            )
        )
        self.displayUnitSystem = displayUnitSystem
        self.defaultCylinder = defaultCylinder
        self.hasExplicitDefaultCylinder = hasExplicitDefaultCylinder
        self.onBack = onBack
        self.onOpenDive = onOpenDive
        self.onDeleted = onDeleted ?? { _ in onBack() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: onBack) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text(DiveDetailScreen.backTitle)
                }
                .font(.callout.weight(.semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to Dive log")

            LoadStateView(state: model.state) { presentation in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerCard(presentation)
                        if !presentation.splitCandidates.isEmpty {
                            splitCard(presentation)
                        }
                        profileCard(presentation)
                        logbookCard(presentation)
                        // Equipment configuration card: post-v1, UI hidden.
                        gasSupplyCard(presentation)
                        derivedCard(presentation)
                        if let imported = presentation.importedData {
                            importedCard(imported)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .sheet(isPresented: $showMergeSheet) {
                    MergeDivesSheet(model: model, mergeChoices: presentation.mergeChoices) { mergedDiveID in
                        showMergeSheet = false
                        if mergedDiveID != model.diveID {
                            onOpenDive(mergedDiveID)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding()
        .navigationTitle("Dive")
        .modifier(HideSystemBackButton())
        .task {
            await model.reload()
        }
        .onChange(of: displayUnitSystem) { _, newValue in
            model.displayUnitSystem = newValue
            Task { await model.reload() }
        }
        .onChange(of: defaultCylinder) { _, newValue in
            model.defaultCylinder = newValue
        }
        .onChange(of: hasExplicitDefaultCylinder) { _, newValue in
            model.hasExplicitDefaultCylinder = newValue
        }
        .sheet(isPresented: $showLogbookEditor) {
            DiveLogbookEditorView(model: model)
        }
        .sheet(item: $gasSupplyEditingDraft) { draft in
            DiveGasSupplyEditorSheet(model: model, draft: draft)
        }
        .sheet(
            isPresented: Binding(
                get: { model.isGasSupplyChooserPresented },
                set: { presented in
                    if !presented { model.cancelGasSupplyChooser() }
                }
            )
        ) {
            DiveGasSupplyChooserSheet(model: model)
        }
        .confirmationDialog(
            "Delete gas supply?",
            isPresented: Binding(
                get: { pendingGasSupplyDeletion != nil },
                set: { if !$0 { pendingGasSupplyDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let supply = pendingGasSupplyDeletion else { return }
                pendingGasSupplyDeletion = nil
                Task { _ = await model.deleteGasSupply(id: supply.id) }
            }
            Button("Cancel", role: .cancel) {
                pendingGasSupplyDeletion = nil
            }
        } message: {
            if let supply = pendingGasSupplyDeletion {
                Text("Delete “\(supply.cylinderDisplayName)”? The source record and its readings are kept.")
            }
        }
        .confirmationDialog(
            "Delete dive?",
            isPresented: Binding(
                get: { model.pendingDeletion != nil },
                set: { if !$0 { model.cancelDeletion() } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                guard let plan = model.pendingDeletion else { return }
                Task { await model.confirmDeletion(plan) }
            }
            Button("Cancel", role: .cancel) {
                model.cancelDeletion()
            }
        } message: {
            if let plan = model.pendingDeletion {
                Text(plan.confirmationMessage)
            }
        }
        .onChange(of: model.didDeleteDive) { _, deleted in
            if deleted { onDeleted(model.deletedDiveIDs) }
        }
        .alert(
            "Discard edits?",
            isPresented: Binding(
                get: { model.pendingUndoConfirmation != nil },
                set: { shown in
                    if !shown { model.cancelUndoConfirmation() }
                }
            ),
            presenting: model.pendingUndoConfirmation
        ) { _ in
            Button("Cancel", role: .cancel) {
                model.cancelUndoConfirmation()
            }
            Button("Discard edits", role: .destructive) {
                Task { await model.confirmPendingUndo() }
            }
        } message: { pending in
            Text(pending.message)
        }
    }

    // MARK: Header

    private func headerCard(_ presentation: DiveDetailPresentation) -> some View {
        DiveDetailCard {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(presentation.displayName)
                    .font(.title2.bold())
                if let badge = identityBadge(presentation.dive) {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.16)))
                }
            }
            if let siteSubtitle = presentation.siteSubtitle {
                Text(siteSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let dateTimeText = presentation.dateTimeText {
                Text(dateTimeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let computerName = presentation.computerName {
                Label(computerName, systemImage: "cpu")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("dive-detail-computer")
            }

            HStack(spacing: 10) {
                DiveDetailMetricTile(title: "Duration", value: presentation.durationText)
                DiveDetailMetricTile(title: "Max depth", value: presentation.maxDepthText)
            }

            HStack(spacing: 8) {
                Button("Edit logbook") {
                    showLogbookEditor = true
                }
                .buttonStyle(.bordered)
                .disabled(!model.canEditLogbook)

                if model.canMerge {
                    Button("Merge…") {
                        showMergeSheet = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(!model.canEditLogbook)
                }

                if let undoTitle = model.undoActionTitle {
                    Button(undoTitle) {
                        Task { await model.requestUndo() }
                    }
                    .buttonStyle(.bordered)
                }

                Button("Delete…", role: .destructive) {
                    Task { await model.requestDeletion() }
                }
                .buttonStyle(.bordered)
                .disabled(!model.canEditLogbook)
                .accessibilityIdentifier("dive-detail-delete")
            }

            if let reloadErrorMessage = model.reloadErrorMessage {
                LoadErrorView(message: reloadErrorMessage)
            }
            if let statusMessage = model.statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let errorMessage = model.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func identityBadge(_ dive: Dive) -> String? {
        switch dive.identityKind {
        case .manual:
            return "Manual"
        case .splitDerived:
            return "Split"
        case .computerSource:
            return dive.sourceRecordIDs.count > 1 ? "Merged" : "Imported"
        }
    }

    // MARK: Split

    private func splitCard(_ presentation: DiveDetailPresentation) -> some View {
        DiveDetailCard(title: "Split at surface interval") {
            ForEach(presentation.splitCandidates) { item in
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.callout.weight(.semibold))
                        Text(item.detailText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Split here") {
                        Task { await model.split(at: item.candidate) }
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isWorking)
                }
            }
        }
    }

    // MARK: Profile

    private func profileCard(_ presentation: DiveDetailPresentation) -> some View {
        DiveDetailCard(title: "Profile") {
            DiveProfileChartView(
                presentation: presentation.profile,
                unitSystem: model.displayUnitSystem
            )
            if let inWater = presentation.derived.inWaterDurationText {
                Text("In-water window \(inWater)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Logbook

    private func logbookCard(_ presentation: DiveDetailPresentation) -> some View {
        let logbook = presentation.logbook
        return DiveDetailCard(title: "Metadata & logbook") {
            fieldRow("Name", logbook.name ?? "—")
            fieldRow(
                "Dive number",
                logbook.diveNumberText ?? "—",
                detail: logbook.diveNumberIsOverridden
                    ? "Override · imported #\(logbook.importedDiveNumberText ?? "—") preserved on source record"
                    : nil
            )
            fieldRow("Site", logbook.siteName ?? "—")
            fieldRow(
                "Teammates",
                logbook.teammates.isEmpty ? "—" : logbook.teammates.joined(separator: ", ")
            )
            fieldRow(logbook.leadershipLabel, logbook.leadershipText ?? "—")
            fieldRow("Own role", logbook.ownRoleText ?? "—")
            fieldRow("Trip", logbook.tripName ?? "—")
            operatorRow(logbook)
            fieldRow(
                "Labels",
                logbook.labels.isEmpty ? "—" : logbook.labels.joined(separator: ", ")
            )
            fieldRow(
                "Water type",
                logbook.waterTypeText ?? "—",
                detail: logbook.waterTypeIsOverridden
                    ? "Override · imported \(logbook.importedWaterTypeText ?? "not recorded") preserved on source record · applies to weighting; depth readings unchanged"
                    : nil
            )
            fieldRow("Conditions", conditionsText(logbook))
            fieldRow("Entry", logbook.entryText ?? "—")
            fieldRow(
                "Weight carried",
                logbook.weightCarriedText ?? "—",
                detail: logbook.weightCarriedDetailText,
                detailColor: .secondary
            )
            fieldRow("Notes", logbook.notes ?? "—")
        }
    }

    /// Effective Operator with its provenance: inherited from the Trip, or the
    /// Dive's own override, which can be cleared here as well as in the editor.
    @ViewBuilder
    private func operatorRow(_ logbook: LogbookPresentation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldRow(
                "Operator",
                logbook.operatorName ?? "—",
                detail: logbook.operatorSourceText,
                detailColor: logbook.operatorIsOverridden ? .orange : .secondary
            )
            if logbook.operatorIsOverridden {
                HStack {
                    Spacer(minLength: 12)
                    Button("Clear override") {
                        Task { await model.clearOperatorOverride() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!model.canEditLogbook || model.isWorking)
                    .accessibilityIdentifier("dive-detail-clear-operator-override")
                }
            }
        }
    }

    private func conditionsText(_ logbook: LogbookPresentation) -> String {
        var parts: [String] = []
        if let weather = logbook.weather {
            parts.append(weather)
        }
        if let visibility = logbook.visibilityText {
            parts.append("Visibility \(visibility)")
        }
        if let temperature = logbook.airTemperatureText {
            parts.append("Air \(temperature)")
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    // Weight check card and Pre-dive lookup: post-v1, UI hidden (SPEC §6.4; #69).
    // Re-enable with #67: mount a card in `body` with `showWeightCheckEditor` /
    // `showPreDiveLookup` state and their sheets. View-model support
    // (`presentation.weightCheckSummary`, `canEditWeightCheck`) is kept.

    // MARK: Gas supply

    private func gasSupplyCard(_ presentation: DiveDetailPresentation) -> some View {
        DiveDetailCard(title: "Gas supplies") {
            if presentation.gasSupplies.isEmpty {
                Text("No gas supply on this dive")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button(model.addGasSupplyTitle) {
                    model.presentGasSupplyChooser()
                }
                .buttonStyle(.bordered)
                .disabled(!model.canEditGasSupplies)
                .accessibilityIdentifier("add-gas-supply")
            } else {
                ForEach(presentation.gasSupplies) { supply in
                    let cylinder = supply.cylinderSet.cylinder
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(supply.cylinderDisplayName)
                                .font(.callout.weight(.semibold))
                            Text(
                                DiveDisplayFormat.gasSupplySubtitle(
                                    supply.cylinderSet,
                                    in: model.displayUnitSystem
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            if cylinder.waterCapacity.millilitres <= 0 {
                                Text("Water capacity needed for Dive SCR")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            Button("Edit cylinder") {
                                gasSupplyEditingDraft = model.gasSupplyDraft(for: supply)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!model.canEditGasSupplies)
                            Button(role: .destructive) {
                                pendingGasSupplyDeletion = supply
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .disabled(!model.canEditGasSupplies)
                            .accessibilityLabel("Delete \(supply.cylinderDisplayName)")
                        }
                    }
                }
            }
        }
    }

    // MARK: Derived values

    private func derivedCard(_ presentation: DiveDetailPresentation) -> some View {
        let derived = presentation.derived
        return DiveDetailCard(title: "Derived values") {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("SCR")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    if derived.scr.isAvailable {
                        Text(derived.scr.valueText ?? "—")
                            .font(.callout.weight(.semibold))
                        if derived.scr.isOverridden {
                            Text("Override")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                    } else {
                        Text("Unavailable")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                if !derived.scr.unavailableReasons.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(derived.scr.unavailableReasons, id: \.self) { reason in
                            Text("• \(reason)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            fieldRow(
                "In-water duration",
                derived.inWaterDurationText ?? "—",
                detail: derived.deviceDurationDiffers
                    ? "Device duration (secondary): \(derived.deviceDurationText ?? "—")"
                    : nil,
                detailColor: .secondary
            )
            if let averageDepth = derived.averageDepthText {
                fieldRow("Average depth", averageDepth)
            }
            if let meanTemperature = derived.meanTemperatureText {
                let value =
                    derived.temperatureRangeText.map {
                        "\(meanTemperature) (\($0))"
                    } ?? meanTemperature
                fieldRow("Temperature", value)
            }
            fieldRow("Surface interval", derived.surfaceIntervalText ?? "—")
            if let start = derived.gasSupplyStartPressureText {
                fieldRow("Gas supply start pressure", start)
            }
            if let end = derived.gasSupplyEndPressureText {
                fieldRow("Gas supply end pressure", end)
            }

            if !derived.overrideProvenance.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Override provenance")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                    ForEach(derived.overrideProvenance) { override in
                        Text(
                            "\(override.fieldLabel): \(override.valueText) · \(override.sourceText) · \(override.recordedAtText)"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Imported data

    private func importedCard(_ imported: ImportedDataPresentation) -> some View {
        DiveDetailCard(title: "Imported data") {
            HStack {
                Text("Read-only source records")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("Read-only")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.secondary.opacity(0.16)))
            }
            ForEach(imported.records) { record in
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.modelText)
                        .font(.callout.weight(.semibold))
                    Text("Serial \(record.serialText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let firmware = record.firmwareText {
                        Text("Firmware \(firmware)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let logversion = record.logversionText {
                        Text("Logversion \(logversion)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let deviceDuration = record.deviceDurationText {
                        Text("Device duration \(deviceDuration)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let deviceMaxDepth = record.deviceMaxDepthText {
                        Text("Device max depth \(deviceMaxDepth)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(record.readOnlyNote)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.vertical, 2)
            }

            if !imported.overrides.isEmpty {
                Text("Overrides")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                ForEach(imported.overrides) { override in
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(override.fieldLabel): \(override.valueText)")
                            .font(.caption.weight(.semibold))
                        Text("\(override.sourceText) · \(override.recordedAtText)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Field row helper

    private func fieldRow(
        _ label: String,
        _ value: String,
        detail: String? = nil,
        detailColor: Color = .orange
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text(value)
                    .font(.callout)
                    .multilineTextAlignment(.trailing)
            }
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(detailColor)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

struct DiveDetailCard<Content: View>: View {
    let title: String?
    @ViewBuilder let content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.headline)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.secondary.opacity(0.07))
        )
    }
}

private struct DiveDetailMetricTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.semibold))
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.secondary.opacity(0.10))
        )
    }
}

private struct HideSystemBackButton: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
            content.navigationBarBackButtonHidden(true)
        #else
            content
        #endif
    }
}

/// Multi-select merge sheet: current dive is always included; at least one
/// other dive must be selected so the merge has 2+ dives (SPEC §2.1).
struct MergeDivesSheet: View {
    @Bindable var model: DiveDetailViewModel
    let mergeChoices: [MergeDiveChoice]
    let onMerged: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Select dives to merge with this one") {
                    ForEach(mergeChoices) { choice in
                        Button {
                            model.toggleMergeSelection(choice.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(
                                    systemName: model.mergeSelectionIDs.contains(choice.id)
                                        ? "checkmark.circle.fill"
                                        : "circle"
                                )
                                .foregroundStyle(
                                    model.mergeSelectionIDs.contains(choice.id)
                                        ? Color.accentColor
                                        : Color.secondary
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(choice.displayName)
                                        .foregroundStyle(.primary)
                                    Text(choice.dateTimeText)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if choice.isCurrentDive {
                                    Text("Current")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(choice.isCurrentDive)
                    }
                }
                if let errorMessage = model.errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Merge dives")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge \(model.mergeSelectionIDs.count)") {
                        Task {
                            await model.mergeSelected()
                            if model.errorMessage == nil {
                                let destination = model.replacementDiveID ?? model.diveID
                                onMerged(destination)
                                dismiss()
                            }
                        }
                    }
                    .disabled(!model.canMergeSelection || model.isWorking)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .frame(minWidth: 360, minHeight: 420)
    }
}
