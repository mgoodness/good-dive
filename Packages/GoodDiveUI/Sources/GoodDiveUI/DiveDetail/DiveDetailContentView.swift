import SwiftUI
import GoodDiveDomain

/// Dive detail content: header, profile with Pressure gaps, logbook metadata,
/// linked weight check, equipment, derived values (SCR, surface interval) and
/// read-only imported data with Override provenance (SPEC §2.1, §2.4, §5.2).
struct DiveDetailContentView: View {
    @State private var model: DiveDetailViewModel
    @State private var showLogbookEditor = false
    @State private var showMergeSheet = false
    @State private var showPreDiveLookup = false
    @State private var showWeightCheckEditor = false
    @State private var gasSupplyEditingDraft: DiveGasSupplyDraft?
    @State private var pendingGasSupplyDeletion: GasSupply?

    private let displayUnitSystem: UnitSystem
    private let defaultCylinder: DefaultCylinder
    private let hasExplicitDefaultCylinder: Bool
    private let onBack: () -> Void
    private let onOpenDive: (UUID) -> Void

    init(
        store: any GoodDiveStore,
        editingService: DiveEditingService?,
        diveID: UUID,
        displayUnitSystem: UnitSystem,
        defaultCylinder: DefaultCylinder = .fallback,
        hasExplicitDefaultCylinder: Bool = true,
        onBack: @escaping () -> Void,
        onOpenDive: @escaping (UUID) -> Void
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
    }

    var body: some View {
        ScrollView {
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

                if model.isNotFound {
                    Text("Dive not found")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                } else {
                    headerCard
                    if model.canSplit {
                        splitCard
                    }
                    profileCard
                    logbookCard
                    weightCheckCard
                    equipmentCard
                    gasSupplyCard
                    derivedCard
                    if let imported = model.importedData {
                        importedCard(imported)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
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
        .sheet(isPresented: $showMergeSheet) {
            MergeDivesSheet(model: model) { mergedDiveID in
                showMergeSheet = false
                if mergedDiveID != model.diveID {
                    onOpenDive(mergedDiveID)
                }
            }
        }
        .sheet(isPresented: $showPreDiveLookup) {
            if let dive = model.dive {
                DiveWeightCheckLookupPanel(
                    dive: dive,
                    check: model.linkedWeightCheck,
                    allowsSelection: false
                )
                .padding()
            }
        }
        .sheet(isPresented: $showWeightCheckEditor) {
            DiveWeightCheckEditorSheet(model: model)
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

    private var headerCard: some View {
        DiveDetailCard {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.displayName)
                    .font(.title2.bold())
                if let badge = identityBadge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.16)))
                }
            }
            if let siteSubtitle = model.siteSubtitle {
                Text(siteSubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let dateTimeText = model.dateTimeText {
                Text(dateTimeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                DiveDetailMetricTile(title: "Duration", value: model.durationText)
                DiveDetailMetricTile(title: "Max depth", value: model.maxDepthText)
            }

            HStack(spacing: 8) {
                Button("Edit logbook") {
                    showLogbookEditor = true
                }
                .buttonStyle(.bordered)

                if model.mergeChoices.count >= 2 {
                    Button("Merge…") {
                        showMergeSheet = true
                    }
                    .buttonStyle(.bordered)
                }

                if let undoTitle = model.undoActionTitle {
                    Button(undoTitle) {
                        Task { await model.requestUndo() }
                    }
                    .buttonStyle(.bordered)
                }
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

    private var identityBadge: String? {
        guard let dive = model.dive else { return nil }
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

    private var splitCard: some View {
        DiveDetailCard(title: "Split at surface interval") {
            ForEach(model.splitCandidates) { item in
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

    private var profileCard: some View {
        DiveDetailCard(title: "Profile") {
            DiveProfileChartView(
                presentation: model.profile,
                unitSystem: model.displayUnitSystem
            )
            if let inWater = model.derived.inWaterDurationText {
                Text("In-water window \(inWater)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Logbook

    private var logbookCard: some View {
        DiveDetailCard(title: "Metadata & logbook") {
            fieldRow("Name", model.logbook.name ?? "—")
            fieldRow(
                "Dive number",
                model.logbook.diveNumberText ?? "—",
                detail: model.logbook.diveNumberIsOverridden
                    ? "Override · imported #\(model.logbook.importedDiveNumberText ?? "—") preserved on source record"
                    : nil
            )
            fieldRow("Site", model.logbook.siteName ?? "—")
            fieldRow(
                "Teammates",
                model.logbook.teammates.isEmpty ? "—" : model.logbook.teammates.joined(separator: ", ")
            )
            fieldRow(
                "Labels",
                model.logbook.labels.isEmpty ? "—" : model.logbook.labels.joined(separator: ", ")
            )
            fieldRow("Notes", model.logbook.notes ?? "—")
            fieldRow("Conditions", conditionsText)
            fieldRow("Entry", model.logbook.entryText ?? "—")
            fieldRow("Equipment", model.logbook.equipmentName ?? "—")
        }
    }

    private var conditionsText: String {
        var parts: [String] = []
        if let weather = model.logbook.weather {
            parts.append(weather)
        }
        if let visibility = model.logbook.visibility {
            parts.append("Visibility \(visibility)")
        }
        if let temperature = model.logbook.airTemperatureText {
            parts.append("Air \(temperature)")
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    // MARK: Weight check

    private var weightCheckCard: some View {
        DiveDetailCard(title: "Weight check") {
            if let weight = model.weightCheckSummary {
                VStack(alignment: .leading, spacing: 2) {
                    Text(weight.configurationName)
                        .font(.callout.weight(.semibold))
                    Text(weight.dateTimeText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                fieldRow("Water type", weight.waterTypeText)
                fieldRow("Total weight", weight.totalWeightText)
                fieldRow("Distribution", weight.distributionText)
                fieldRow("Gas state", weight.tankGasStateText)
                fieldRow("Outcome", weight.outcomeText)
                if let provenance = weight.provenanceText {
                    fieldRow("Provenance", provenance)
                }
                if let notes = weight.notes {
                    fieldRow("Notes", notes)
                }
            } else {
                Text("No weight check linked")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(model.linkedWeightCheck == nil ? "Log weight check" : "Edit weight check") {
                    showWeightCheckEditor = true
                }
                .buttonStyle(.bordered)

                Button("Pre-dive lookup") {
                    showPreDiveLookup = true
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: Equipment

    private var equipmentCard: some View {
        DiveDetailCard(title: "Equipment configuration") {
            if let equipment = model.equipment {
                VStack(alignment: .leading, spacing: 2) {
                    Text(equipment.name)
                        .font(.callout.weight(.semibold))
                    Text(
                        equipment.components.isEmpty
                            ? "No components"
                            : equipment.components.joined(separator: " · ")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            } else {
                Text("No equipment configuration linked")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Gas supply

    private var gasSupplyCard: some View {
        DiveDetailCard(title: "Gas supplies") {
            if model.gasSupplies.isEmpty {
                Text("No gas supply on this dive")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button(model.addGasSupplyTitle) {
                    model.presentGasSupplyChooser()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("add-gas-supply")
            } else {
                ForEach(model.gasSupplies) { supply in
                    let cylinder = supply.cylinderSet.cylinder
                    let capacityText = DiveDisplayFormat.volumeValue(
                        cylinder.waterCapacity,
                        in: model.displayUnitSystem
                    )
                    let ratedText = DiveDisplayFormat.pressureValue(
                        cylinder.ratedPressure,
                        in: model.displayUnitSystem
                    )
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(supply.cylinderDisplayName)
                                .font(.callout.weight(.semibold))
                            Text(
                                "\(capacityText) \(model.displayUnitSystem.volumeUnit.symbol) · \(ratedText) \(model.displayUnitSystem.pressureUnit.symbol) · \(supply.cylinderSet.count == .doubles ? "Doubles" : "Single")"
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
                            Button(role: .destructive) {
                                pendingGasSupplyDeletion = supply
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete \(supply.cylinderDisplayName)")
                        }
                    }
                }
            }
        }
    }

    // MARK: Derived values

    private var derivedCard: some View {
        DiveDetailCard(title: "Derived values") {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("SCR")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    if model.derived.scr.isAvailable {
                        Text(model.derived.scr.valueText ?? "—")
                            .font(.callout.weight(.semibold))
                        if model.derived.scr.isOverridden {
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
                if !model.derived.scr.unavailableReasons.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(model.derived.scr.unavailableReasons, id: \.self) { reason in
                            Text("• \(reason)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            fieldRow(
                "In-water duration",
                model.derived.inWaterDurationText ?? "—",
                detail: model.derived.deviceDurationDiffers
                    ? "Device duration (secondary): \(model.derived.deviceDurationText ?? "—")"
                    : nil,
                detailColor: .secondary
            )
            if let averageDepth = model.derived.averageDepthText {
                fieldRow("Average depth", averageDepth)
            }
            if let meanTemperature = model.derived.meanTemperatureText {
                let value = model.derived.temperatureRangeText.map {
                    "\(meanTemperature) (\($0))"
                } ?? meanTemperature
                fieldRow("Temperature", value)
            }
            fieldRow("Surface interval", model.derived.surfaceIntervalText ?? "—")
            if let start = model.derived.gasSupplyStartPressureText {
                fieldRow("Gas supply start pressure", start)
            }
            if let end = model.derived.gasSupplyEndPressureText {
                fieldRow("Gas supply end pressure", end)
            }

            if !model.derived.overrideProvenance.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Override provenance")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                    ForEach(model.derived.overrideProvenance) { override in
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
    let onMerged: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Select dives to merge with this one") {
                    ForEach(model.mergeChoices) { choice in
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
                }
            }
        }
        .frame(minWidth: 360, minHeight: 420)
    }
}
