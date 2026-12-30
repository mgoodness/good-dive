import Foundation
import GoodDiveDomain
import Observation

/// Filter state for the dive log (SPEC §2.4): any-match labels combined with
/// site, teammate, **Dive leader**, **Instructor**, **Trip**, effective
/// **Operator**, **Dive computer** and inclusive date bounds.
struct DiveLogFilter: Hashable, Sendable {
    var labelIDs: Set<UUID> = []
    var diveSiteID: UUID?
    var teammateID: UUID?
    /// Matches dives whose Dive leader is this Person.
    var leaderID: UUID?
    /// Matches dives whose Instructor is this Person; distinct from `leaderID`
    /// and from `teammateID` (GLOSSARY: Dive leader, Instructor; ADR-0019).
    var instructorID: UUID?
    /// Matches dives linked to this Trip (GLOSSARY: Trip; ADR-0019).
    var tripID: UUID?
    /// Matches dives whose effective Operator is this Operator, whether it is
    /// the Dive's own override or inherited from its Trip (GLOSSARY: Operator;
    /// ADR-0019).
    var operatorID: UUID?
    /// Matches dives from this computer; manual dives match no computer.
    var computerSerial: DiveComputerSerial?
    /// Inclusive first calendar day of the date filter.
    var startDay: Date?
    /// Inclusive last calendar day of the date filter.
    var endDay: Date?

    var isActive: Bool {
        !labelIDs.isEmpty
            || diveSiteID != nil
            || teammateID != nil
            || leaderID != nil
            || instructorID != nil
            || tripID != nil
            || operatorID != nil
            || computerSerial != nil
            || startDay != nil
            || endDay != nil
    }

    func query(calendar: Calendar) -> DiveQuery {
        // The pickers hand back a `Date`; read its calendar day in the picker's
        // calendar, then bound by that day on the zone-free Dive start axis.
        var startDate: LocalDateTime?
        if let startDay {
            startDate = Self.localDay(of: startDay, calendar: calendar)
        }
        var endDate: LocalDateTime?
        if let endDay {
            endDate = Self.localDay(of: endDay, calendar: calendar).addingTimeInterval(86_399)
        }
        return DiveQuery(
            labelIDs: Array(labelIDs),
            diveSiteID: diveSiteID,
            teammateID: teammateID,
            leaderPersonID: leaderID,
            instructorPersonID: instructorID,
            tripID: tripID,
            operatorID: operatorID,
            computerSerial: computerSerial,
            startDate: startDate,
            endDate: endDate
        )
    }

    private static func localDay(of date: Date, calendar: Calendar) -> LocalDateTime {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return LocalDateTime(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }
}

/// What the dive log's multi-select is for. Merge and Add-to-Trip share one
/// selection set and are mutually exclusive, so `none`/`merge`/`trip` is the
/// whole state and "both active" cannot be represented.
enum SelectionMode: Hashable, Sendable {
    case none
    case merge
    case trip
}

/// Presentation values for one dive-log row (SPEC §2.4).
struct DiveLogRowPresentation: Identifiable, Hashable, Sendable {
    let diveID: UUID
    let displayName: String
    let displayNameSource: DiveDisplayNameSource
    /// Site shown only when it is not already the display name.
    let siteName: String?
    let dateTimeText: String
    let durationText: String
    let maxDepthText: String
    /// Computer name or "Serial …"; nil for a manual dive.
    let computerName: String?
    /// Shown for same-day dives with a preceding dive.
    let surfaceIntervalText: String?
    /// The Trip this Dive belongs to, if any, for the log's Trip actions.
    let tripID: UUID?
    let tripName: String?

    var id: UUID { diveID }
}

/// Fully loaded dive log presentation consumed non-optionally by the view.
struct DiveLogPresentation {
    let rows: [DiveLogRowPresentation]
    let labels: [Label]
    let sites: [DiveSite]
    /// The Person roster pickable as a Teammate, Dive leader or Instructor.
    let allPeople: [Person]
    /// Trips available to the log filter and the Add-to-Trip action.
    let trips: [Trip]
    /// Operators available to the effective-Operator filter (GLOSSARY: Operator).
    let operators: [Operator]
    /// Computers available to the log filter: every registry record plus any
    /// serial referenced by a source record.
    let computers: [DiveComputer]
}

/// `@MainActor` view model for the dive log list.
///
/// Drives the list off `GoodDiveStore` value types and the domain metadata and
/// editing APIs; it never touches SwiftData model types (ADR-0008).
@MainActor
@Observable
final class DiveLogViewModel {
    @ObservationIgnored let store: any GoodDiveStore
    @ObservationIgnored let editingService: DiveEditingService
    @ObservationIgnored let deletionService: DiveDeletionService
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let locale: Locale
    @ObservationIgnored let now: () -> Date

    var displayUnitSystem: UnitSystem
    var filter: DiveLogFilter

    private var loadState = LoadStateStore<DiveLogPresentation>()
    /// Loaded log presentation; `.initialLoading` until `reload()` completes.
    var state: LoadState<DiveLogPresentation> { loadState.state }
    /// Error from a reload after `.loaded`; loaded rows stay visible.
    var reloadErrorMessage: String? { loadState.reloadErrorMessage }
    private(set) var errorMessage: String?
    private(set) var statusMessage: String?
    private(set) var selectionMode: SelectionMode = .none
    /// True while the log is in either multi-select mode.
    var isSelecting: Bool { selectionMode != .none }
    private(set) var selectedDiveIDs: Set<UUID> = []
    /// The Trip the diver chose for the pending Add-to-Trip action.
    private(set) var tripSelectionTripID: UUID?
    /// Deletion awaiting the diver's confirmation (GLOSSARY "Dive deletion").
    private(set) var pendingDeletion: DiveDeletionPlan?

    var canCreateManualDive: Bool { state.content != nil }
    var canFilter: Bool { state.content != nil }

    var canMergeSelection: Bool {
        state.content != nil && selectedDiveIDs.count >= 2
    }

    var canAddSelectionToTrip: Bool {
        state.content != nil && !selectedDiveIDs.isEmpty
    }

    init(
        store: any GoodDiveStore,
        editingService: DiveEditingService,
        displayUnitSystem: UnitSystem = .metric,
        filter: DiveLogFilter = DiveLogFilter(),
        calendar: Calendar = .current,
        locale: Locale = .current,
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.editingService = editingService
        self.deletionService = DiveDeletionService(store: store)
        self.displayUnitSystem = displayUnitSystem
        self.filter = filter
        self.calendar = calendar
        self.locale = locale
        self.now = now
    }

    /// Loads metadata entities and the filtered dive rows. A reload after the
    /// initial load keeps the currently loaded rows visible while refreshing.
    func reload() async {
        loadState.beginLoad()
        do {
            let loadedLabels = try await store.allLabels().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let loadedSites = try await store.allDiveSites().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let loadedPeople = try await store.allPeople().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let loadedTrips = try await store.allTrips().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let tripNames = Dictionary(uniqueKeysWithValues: loadedTrips.map { ($0.id, $0.name) })
            let loadedOperators = try await store.allOperators().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let loadedComputers = try await store.allDiveComputers()
            let computerBySerial = Dictionary(
                uniqueKeysWithValues: loadedComputers.map { ($0.serial, $0) }
            )

            let siteNames = Dictionary(uniqueKeysWithValues: loadedSites.map { ($0.id, $0.name) })
            let sourceRecords = try await store.allSourceRecords()
            let sourceByID = Dictionary(uniqueKeysWithValues: sourceRecords.map { ($0.id, $0) })
            let recordSerials: [UUID: DiveComputerSerial] = Dictionary(
                uniqueKeysWithValues: sourceRecords.map { ($0.id, $0.computerSerial) }
            )
            let computerOptions = Set(loadedComputers.map(\.serial))
                .union(sourceRecords.map(\.computerSerial))
                .map { serial in computerBySerial[serial] ?? DiveComputer(serial: serial) }
                .sorted(by: DiveComputer.ordering)
            let dives = try await store.dives(matching: filter.query(calendar: calendar))
            let intervals = try await editingService.surfaceIntervals()
            let intervalByDive = Dictionary(
                uniqueKeysWithValues: intervals.map { ($0.currentDiveID, $0.duration.seconds) }
            )
            let dateFormatter = MetadataDateFormatter()

            var built: [DiveLogRowPresentation] = []
            built.reserveCapacity(dives.count)
            for dive in dives {
                let siteName = dive.diveSiteID.flatMap { siteNames[$0] }
                let listRow = DiveListRowResolver.resolve(
                    for: dive,
                    siteName: siteName,
                    dateFormatter: dateFormatter
                )
                let summary = try? await editingService.derivedSummary(for: dive.id)
                let source = dive.sourceRecordIDs.compactMap { sourceByID[$0] }.first
                let inWaterSeconds = summary?.duration.seconds ?? 0
                let durationSeconds: Int?
                if inWaterSeconds > 0 {
                    durationSeconds = inWaterSeconds
                } else if let deviceDuration = source?.deviceDuration {
                    durationSeconds = deviceDuration.seconds
                } else if summary != nil {
                    durationSeconds = inWaterSeconds
                } else {
                    durationSeconds = nil
                }
                let maxDepth = summary?.maxDepth ?? source?.deviceMaxDepth
                let computerName = dive.primaryComputerSerial(
                    sourceRecordSerials: recordSerials
                ).map { serial in
                    (computerBySerial[serial] ?? DiveComputer(serial: serial)).displayName
                }
                let dateTimeText: String
                if let start = dive.startDateTime {
                    dateTimeText = DiveDisplayFormat.dateTime(start)
                } else {
                    dateTimeText = "Undated"
                }
                built.append(
                    DiveLogRowPresentation(
                        diveID: dive.id,
                        displayName: listRow.displayName.value,
                        displayNameSource: listRow.displayName.source,
                        siteName: listRow.siteName,
                        dateTimeText: dateTimeText,
                        durationText: durationSeconds.map(DiveDisplayFormat.duration(seconds:)) ?? "—",
                        maxDepthText: maxDepth.map {
                            DiveDisplayFormat.depth($0, in: displayUnitSystem)
                        } ?? "—",
                        computerName: computerName,
                        surfaceIntervalText: intervalByDive[dive.id].map(
                            DiveDisplayFormat.duration(seconds:)
                        ),
                        tripID: dive.tripID,
                        tripName: dive.tripID.flatMap { tripNames[$0] }
                    )
                )
            }
            loadState.succeed(
                DiveLogPresentation(
                    rows: built,
                    labels: loadedLabels,
                    sites: loadedSites,
                    allPeople: loadedPeople,
                    trips: loadedTrips,
                    operators: loadedOperators,
                    computers: computerOptions
                )
            )
            errorMessage = nil
        } catch {
            loadState.fail("Could not load dive log: \(error.localizedDescription)")
        }
    }

    // MARK: Filters

    func setFilter(_ filter: DiveLogFilter) async {
        guard canFilter else { return }
        self.filter = filter
        await reload()
    }

    func toggleLabel(_ labelID: UUID) async {
        guard canFilter else { return }
        if filter.labelIDs.contains(labelID) {
            filter.labelIDs.remove(labelID)
        } else {
            filter.labelIDs.insert(labelID)
        }
        await reload()
    }

    func setSite(_ siteID: UUID?) async {
        await setFilter(by: \.diveSiteID, to: siteID)
    }

    func setTeammate(_ teammateID: UUID?) async {
        await setFilter(by: \.teammateID, to: teammateID)
    }

    func setLeader(_ personID: UUID?) async {
        await setFilter(by: \.leaderID, to: personID)
    }

    func setInstructor(_ personID: UUID?) async {
        await setFilter(by: \.instructorID, to: personID)
    }

    func setTrip(_ tripID: UUID?) async {
        await setFilter(by: \.tripID, to: tripID)
    }

    func setOperator(_ operatorID: UUID?) async {
        await setFilter(by: \.operatorID, to: operatorID)
    }

    func setDiveComputer(_ serial: DiveComputerSerial?) async {
        await setFilter(by: \.computerSerial, to: serial)
    }

    /// One field-set-then-reload path for every single-valued filter, so a new
    /// filter costs a key path rather than another copy of the guard.
    private func setFilter<Value>(by keyPath: WritableKeyPath<DiveLogFilter, Value>, to value: Value) async {
        guard canFilter else { return }
        filter[keyPath: keyPath] = value
        await reload()
    }

    func setDateRange(from startDay: Date?, to endDay: Date?) async {
        guard canFilter else { return }
        filter.startDay = startDay
        filter.endDay = endDay
        await reload()
    }

    func clearFilters() async {
        guard canFilter else { return }
        filter = DiveLogFilter()
        await reload()
    }

    /// Creates a manually entered Dive with a local UUID (SPEC §2.1).
    @discardableResult
    func createManualDive(
        name: String? = nil,
        startDateTime: LocalDateTime? = nil,
        waterType: WaterType? = nil
    ) async -> UUID? {
        guard canCreateManualDive else { return nil }
        let timestamp = now()
        let id = UUID()
        let dive = Dive(
            id: id,
            identityKind: .manual,
            sourceRecordIDs: [],
            createdAt: timestamp,
            startDateTime: startDateTime ?? LocalDateTime(instant: timestamp, in: calendar.timeZone),
            unitSystem: displayUnitSystem,
            waterType: waterType,
            name: name
        )
        do {
            try await store.saveDive(dive)
            errorMessage = nil
            statusMessage = "Manual dive created"
            await reload()
            return id
        } catch {
            errorMessage = "Could not create manual dive: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Merge selection (SPEC §2.1)

    func setMergeSelectionMode(_ active: Bool) {
        selectionMode = active ? .merge : .none
        selectedDiveIDs = []
    }

    /// Enters or leaves multi-select for **Add to Trip**; merge and trip
    /// selection share one selection set and are mutually exclusive.
    func setTripSelectionMode(_ active: Bool) {
        selectionMode = active ? .trip : .none
        selectedDiveIDs = []
        if !active { tripSelectionTripID = nil }
    }

    func setTripSelectionTrip(_ tripID: UUID?) {
        tripSelectionTripID = tripID
    }

    func cancelSelection() {
        selectionMode = .none
        selectedDiveIDs = []
        tripSelectionTripID = nil
    }

    func toggleMergeSelection(_ diveID: UUID) {
        guard state.content != nil, selectionMode == .merge else { return }
        toggleSelection(diveID)
    }

    func toggleTripSelection(_ diveID: UUID) {
        guard state.content != nil, selectionMode == .trip else { return }
        toggleSelection(diveID)
    }

    private func toggleSelection(_ diveID: UUID) {
        if selectedDiveIDs.contains(diveID) {
            selectedDiveIDs.remove(diveID)
        } else {
            selectedDiveIDs.insert(diveID)
        }
    }

    /// Links every selected Dive to `tripSelectionTripID`, bumping each changed
    /// Dive's `logbookRevision`. The Dive's other fields are untouched.
    @discardableResult
    func addSelectedToTrip() async -> Bool {
        guard state.content != nil else { return false }
        guard let tripID = tripSelectionTripID else {
            errorMessage = "Choose a trip"
            return false
        }
        guard !selectedDiveIDs.isEmpty else {
            errorMessage = "Select at least one dive"
            return false
        }
        do {
            var changed = 0
            for diveID in selectedDiveIDs {
                guard let dive = try await store.dive(id: diveID) else { continue }
                guard let linked = MetadataPropagation.linkingTrip(to: tripID, in: dive) else { continue }
                try await store.saveDive(linked)
                changed += 1
            }
            errorMessage = nil
            statusMessage = "Added \(changed) dives to the trip"
            selectionMode = .none
            selectedDiveIDs = []
            tripSelectionTripID = nil
            await reload()
            return true
        } catch {
            errorMessage = "Could not add dives to the trip: \(error.localizedDescription)"
            return false
        }
    }

    /// Removes a Dive from its Trip without deleting it, bumping the revision.
    @discardableResult
    func removeFromTrip(_ diveID: UUID) async -> Bool {
        guard state.content != nil else { return false }
        do {
            guard let dive = try await store.dive(id: diveID) else {
                errorMessage = "Dive not found"
                return false
            }
            guard let tripID = dive.tripID else {
                errorMessage = nil
                return true
            }
            guard let cleared = MetadataPropagation.clearingTrip(id: tripID, in: dive) else {
                errorMessage = nil
                return true
            }
            try await store.saveDive(cleared)
            errorMessage = nil
            statusMessage = "Removed from the trip"
            await reload()
            return true
        } catch {
            errorMessage = "Could not remove the dive from its trip: \(error.localizedDescription)"
            return false
        }
    }

    /// Merges the selected dives (requires 2+), keeping the earliest primary.
    func mergeSelected() async -> UUID? {
        guard state.content != nil else { return nil }
        guard selectedDiveIDs.count >= 2 else {
            errorMessage = "Select at least two dives to merge"
            return nil
        }
        do {
            let plan = try await editingService.merge(diveIDs: Array(selectedDiveIDs))
            errorMessage = nil
            statusMessage = "Merged \(plan.orderedDives.count) dives"
            selectionMode = .none
            selectedDiveIDs = []
            await reload()
            return plan.mergedDive.id
        } catch {
            errorMessage = "Could not merge dives: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Dive deletion (GLOSSARY "Dive deletion"; ADR-0017)

    /// Asks the diver to confirm deleting `diveID`; nothing is deleted yet.
    func requestDeletion(of diveID: UUID) async {
        guard state.content != nil else { return }
        do {
            pendingDeletion = try await deletionService.plan(for: diveID)
            errorMessage = nil
        } catch {
            errorMessage = "Could not delete dive: \(error.localizedDescription)"
        }
    }

    func cancelDeletion() {
        pendingDeletion = nil
    }

    /// Drops rows for deleted dives at once. A reload recomputes every row's
    /// summary and would leave a deleted dive visible while it runs.
    func removeRows(for diveIDs: Set<UUID>) {
        guard let content = state.content else { return }
        loadState.publishIfLoaded(
            DiveLogPresentation(
                rows: content.rows.filter { !diveIDs.contains($0.diveID) },
                labels: content.labels,
                sites: content.sites,
                allPeople: content.allPeople,
                trips: content.trips,
                operators: content.operators,
                computers: content.computers
            )
        )
    }

    /// Deletes the confirmed dive (and its derivation group) and reloads the
    /// log. Takes the plan the diver confirmed because the dialog clears
    /// `pendingDeletion` as it dismisses.
    func confirmDeletion(_ plan: DiveDeletionPlan) async {
        pendingDeletion = nil
        do {
            try await deletionService.deleteDive(id: plan.requestedDiveID)
            selectedDiveIDs.remove(plan.requestedDiveID)
            errorMessage = nil
            statusMessage = "Dive deleted"
            removeRows(for: Set(plan.dives.map(\.id)).union([plan.requestedDiveID]))
            await reload()
        } catch {
            errorMessage = "Could not delete dive: \(error.localizedDescription)"
        }
    }
}
