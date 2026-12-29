import SwiftUI
import GoodDiveDomain

/// Content for the dive log screen: filters, display-name fallback rows and
/// multi-select merge (SPEC §2.4, §6.2).
struct DiveLogContentView: View {
    private let model: DiveLogViewModel
    @State private var dateFilterEnabled = false
    @State private var dateFrom = Date()
    @State private var dateTo = Date()

    private let displayUnitSystem: UnitSystem
    private let refreshToken: Int
    private let onOpenDive: (UUID) -> Void

    init(
        model: DiveLogViewModel,
        displayUnitSystem: UnitSystem,
        refreshToken: Int = 0,
        onOpenDive: @escaping (UUID) -> Void
    ) {
        self.model = model
        self.displayUnitSystem = displayUnitSystem
        self.refreshToken = refreshToken
        self.onOpenDive = onOpenDive
    }

    var body: some View {
        LoadStateView(state: model.state) { content in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header(content)
                    filterBar(content)

                    if let reloadError = model.reloadErrorMessage {
                        LoadErrorView(message: reloadError)
                    }
                    if let errorMessage = model.errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if let statusMessage = model.statusMessage {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if model.isSelectingForMerge {
                        mergeBar
                    }
                    if model.isSelectingForTrip {
                        tripBar(content)
                    }

                    if content.rows.isEmpty {
                        emptyState
                    } else {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(content.rows) { row in
                                Button {
                                    if model.isSelectingForMerge {
                                        model.toggleMergeSelection(row.diveID)
                                    } else if model.isSelectingForTrip {
                                        model.toggleTripSelection(row.diveID)
                                    } else {
                                        onOpenDive(row.diveID)
                                    }
                                } label: {
                                    DiveLogRowView(
                                        row: row,
                                        isSelecting: model.isSelectingForMerge || model.isSelectingForTrip,
                                        isSelected: model.selectedDiveIDs.contains(row.diveID)
                                    )
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    if row.tripID != nil {
                                        Button("Remove from Trip") {
                                            Task { await model.removeFromTrip(row.diveID) }
                                        }
                                    }
                                    Button("Delete…", role: .destructive) {
                                        Task { await model.requestDeletion(of: row.diveID) }
                                    }
                                }
                                .accessibilityIdentifier("dive-log-row-\(row.diveID.uuidString)")
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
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
        .task {
            await model.reload()
        }
        .onChange(of: displayUnitSystem) { _, _ in
            Task { await model.reload() }
        }
        .onChange(of: refreshToken) { _, _ in
            Task { await model.reload() }
        }
    }

    private func header(_ content: DiveLogPresentation) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Dive log")
                    .font(.title2.bold())
                Text(content.rows.count == 1 ? "1 dive" : "\(content.rows.count) dives")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("New dive") {
                Task {
                    if let id = await model.createManualDive() {
                        onOpenDive(id)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canCreateManualDive)
            .accessibilityIdentifier("dive-log-new-dive")
            if !content.rows.isEmpty || model.isSelectingForMerge || model.isSelectingForTrip {
                if model.isSelectingForMerge || model.isSelectingForTrip {
                    Button("Cancel") {
                        model.cancelSelection()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Cancel dive selection")
                } else {
                    Button("Add to Trip") {
                        model.setTripSelectionMode(true)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("dive-log-add-to-trip")
                    Button("Select") {
                        model.setMergeSelectionMode(true)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Select dives to merge")
                }
            }
        }
    }

    private func filterBar(_ content: DiveLogPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !content.labels.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(content.labels) { label in
                            let selected = model.filter.labelIDs.contains(label.id)
                            Button {
                                Task { await model.toggleLabel(label.id) }
                            } label: {
                                Text(label.name)
                                    .font(.caption)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .foregroundStyle(selected ? Color.accentColor : Color.primary)
                                    .background(
                                        Capsule().fill(
                                            selected
                                                ? Color.accentColor.opacity(0.18)
                                                : Color.secondary.opacity(0.12)
                                        )
                                    )
                                    .overlay(
                                        Capsule().stroke(
                                            selected ? Color.accentColor : Color.clear,
                                            lineWidth: 1
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Filter label \(label.name)")
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                sitePicker(content)
                teammatePicker(content)
                computerPicker(content)
            }

            HStack(spacing: 12) {
                leaderPicker(content)
                instructorPicker(content)
                tripPicker(content)
            }

            HStack(spacing: 12) {
                operatorPicker(content)
            }

            HStack(spacing: 10) {
                Toggle(
                    "Date",
                    isOn: Binding(
                        get: { dateFilterEnabled },
                        set: { enabled in
                            dateFilterEnabled = enabled
                            Task {
                                await model.setDateRange(
                                    from: enabled ? dateFrom : nil,
                                    to: enabled ? dateTo : nil
                                )
                            }
                        }
                    )
                )
                .toggleStyle(.switch)
                .labelsHidden()
                Text("Date filter")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if model.filter.isActive {
                    Button("Clear filters") {
                        dateFilterEnabled = false
                        Task { await model.clearFilters() }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }

            if dateFilterEnabled {
                HStack(spacing: 12) {
                    DatePicker(
                        "From",
                        selection: Binding(
                            get: { dateFrom },
                            set: { newValue in
                                dateFrom = newValue
                                if dateFilterEnabled {
                                    Task { await model.setDateRange(from: dateFrom, to: dateTo) }
                                }
                            }
                        ),
                        displayedComponents: .date
                    )
                    DatePicker(
                        "To",
                        selection: Binding(
                            get: { dateTo },
                            set: { newValue in
                                dateTo = newValue
                                if dateFilterEnabled {
                                    Task { await model.setDateRange(from: dateFrom, to: dateTo) }
                                }
                            }
                        ),
                        displayedComponents: .date
                    )
                }
                .font(.caption)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(0.08))
        )
    }

    private func sitePicker(_ content: DiveLogPresentation) -> some View {
        Picker(
            "Site",
            selection: Binding(
                get: { model.filter.diveSiteID },
                set: { newValue in
                    Task { await model.setSite(newValue) }
                }
            )
        ) {
            Text("All sites").tag(Optional<UUID>.none)
            ForEach(content.sites) { site in
                Text(site.name).tag(Optional(site.id))
            }
        }
        .pickerStyle(.menu)
    }

    private func teammatePicker(_ content: DiveLogPresentation) -> some View {
        Picker(
            "Teammate",
            selection: Binding(
                get: { model.filter.teammateID },
                set: { newValue in
                    Task { await model.setTeammate(newValue) }
                }
            )
        ) {
            Text("All teammates").tag(Optional<UUID>.none)
            ForEach(content.teammates) { teammate in
                Text(teammate.name).tag(Optional(teammate.id))
            }
        }
        .pickerStyle(.menu)
    }

    private func leaderPicker(_ content: DiveLogPresentation) -> some View {
        Picker(
            "Dive leader",
            selection: Binding(
                get: { model.filter.leaderID },
                set: { newValue in
                    Task { await model.setLeader(newValue) }
                }
            )
        ) {
            Text("All Dive leaders").tag(Optional<UUID>.none)
            ForEach(content.teammates) { person in
                Text(person.name).tag(Optional(person.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("dive-log-filter-leader")
    }

    private func instructorPicker(_ content: DiveLogPresentation) -> some View {
        Picker(
            "Instructor",
            selection: Binding(
                get: { model.filter.instructorID },
                set: { newValue in
                    Task { await model.setInstructor(newValue) }
                }
            )
        ) {
            Text("All Instructors").tag(Optional<UUID>.none)
            ForEach(content.teammates) { person in
                Text(person.name).tag(Optional(person.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("dive-log-filter-instructor")
    }

    private func tripPicker(_ content: DiveLogPresentation) -> some View {
        Picker(
            "Trip",
            selection: Binding(
                get: { model.filter.tripID },
                set: { newValue in
                    Task { await model.setTrip(newValue) }
                }
            )
        ) {
            Text("All trips").tag(Optional<UUID>.none)
            ForEach(content.trips) { trip in
                Text(trip.name).tag(Optional(trip.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("dive-log-filter-trip")
    }

    /// Filters by the **effective** Operator: the Dive's override or the value
    /// inherited from its Trip (GLOSSARY: Operator; ADR-0019).
    private func operatorPicker(_ content: DiveLogPresentation) -> some View {
        Picker(
            "Operator",
            selection: Binding(
                get: { model.filter.operatorID },
                set: { newValue in
                    Task { await model.setOperator(newValue) }
                }
            )
        ) {
            Text("All operators").tag(Optional<UUID>.none)
            ForEach(content.operators) { diveOperator in
                Text(diveOperator.name).tag(Optional(diveOperator.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("dive-log-filter-operator")
    }

    private func computerPicker(_ content: DiveLogPresentation) -> some View {
        Picker(
            "Computer",
            selection: Binding(
                get: { model.filter.computerSerial },
                set: { newValue in
                    Task { await model.setDiveComputer(newValue) }
                }
            )
        ) {
            Text("All computers").tag(Optional<DiveComputerSerial>.none)
            ForEach(content.computers) { computer in
                Text(computer.displayName).tag(Optional(computer.serial))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("dive-log-filter-computer")
    }

    private var mergeBar: some View {
        HStack {
            Text("\(model.selectedDiveIDs.count) selected")
                .font(.callout)
            Spacer()
            Button("Merge \(model.selectedDiveIDs.count) dives") {
                Task {
                    if let mergedID = await model.mergeSelected() {
                        onOpenDive(mergedID)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canMergeSelection)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.accentColor.opacity(0.10))
        )
    }

    private func tripBar(_ content: DiveLogPresentation) -> some View {
        HStack {
            Text("\(model.selectedDiveIDs.count) selected")
                .font(.callout)
            Spacer()
            Picker(
                "Trip",
                selection: Binding(
                    get: { model.tripSelectionTripID },
                    set: { model.setTripSelectionTrip($0) }
                )
            ) {
                Text("Choose a trip").tag(Optional<UUID>.none)
                ForEach(content.trips) { trip in
                    Text(trip.name).tag(Optional(trip.id))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("dive-log-trip-picker")
            Button("Add to Trip") {
                Task { await model.addSelectedToTrip() }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canAddSelectionToTrip || model.tripSelectionTripID == nil)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.accentColor.opacity(0.10))
        )
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.filter.isActive ? "No dives match these filters" : "No dives yet")
                .font(.headline)
            Text(
                model.filter.isActive
                    ? "Adjust or clear the label, site, teammate, leader, instructor, trip, computer and date filters."
                    : "Import dives from your dive computer to fill the log."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 24)
    }
}

private struct DiveLogRowView: View {
    let row: DiveLogRowPresentation
    let isSelecting: Bool
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .font(.title3)
                    .padding(.top, 2)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.displayName)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    if let siteName = row.siteName {
                        Text(siteName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Text(row.dateTimeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 14) {
                    Label(row.durationText, systemImage: "clock")
                    Label(row.maxDepthText, systemImage: "arrow.down.to.line")
                    if let computerName = row.computerName {
                        Label(computerName, systemImage: "cpu")
                    }
                    if let surfaceIntervalText = row.surfaceIntervalText {
                        Label("Surface \(surfaceIntervalText)", systemImage: "hourglass")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            if !isSelecting {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(0.07))
        )
        .contentShape(Rectangle())
    }
}
