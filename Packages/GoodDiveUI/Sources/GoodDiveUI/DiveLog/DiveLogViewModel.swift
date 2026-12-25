import Foundation
import GoodDiveDomain
import Observation

/// Filter state for the dive log (SPEC §2.4): any-match labels combined with
/// site, teammate and inclusive date bounds.
struct DiveLogFilter: Hashable, Sendable {
    var labelIDs: Set<UUID> = []
    var diveSiteID: UUID?
    var teammateID: UUID?
    /// Inclusive first calendar day of the date filter.
    var startDay: Date?
    /// Inclusive last calendar day of the date filter.
    var endDay: Date?

    var isActive: Bool {
        !labelIDs.isEmpty
            || diveSiteID != nil
            || teammateID != nil
            || startDay != nil
            || endDay != nil
    }

    func query(calendar: Calendar) -> DiveQuery {
        var startDate: Date?
        if let startDay {
            startDate = calendar.startOfDay(for: startDay)
        }
        var endDate: Date?
        if let endDay {
            let dayStart = calendar.startOfDay(for: endDay)
            endDate = calendar.date(byAdding: .second, value: 86_399, to: dayStart)
                ?? dayStart.addingTimeInterval(86_399)
        }
        return DiveQuery(
            labelIDs: Array(labelIDs),
            diveSiteID: diveSiteID,
            teammateID: teammateID,
            startDate: startDate,
            endDate: endDate
        )
    }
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
    /// Shown for same-day dives with a preceding dive.
    let surfaceIntervalText: String?

    var id: UUID { diveID }
}

/// Fully loaded dive log presentation consumed non-optionally by the view.
struct DiveLogPresentation {
    let rows: [DiveLogRowPresentation]
    let labels: [Label]
    let sites: [DiveSite]
    let teammates: [Teammate]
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
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let timeZone: TimeZone
    @ObservationIgnored let locale: Locale
    @ObservationIgnored let now: () -> Date

    var displayUnitSystem: UnitSystem
    var filter: DiveLogFilter

    /// Loaded log presentation; `.initialLoading` until `reload()` completes.
    private(set) var state: LoadState<DiveLogPresentation> = .initialLoading
    private(set) var errorMessage: String?
    private(set) var statusMessage: String?
    private(set) var isSelectingForMerge = false
    private(set) var selectedDiveIDs: Set<UUID> = []

    var rows: [DiveLogRowPresentation] { state.content?.rows ?? [] }
    var labels: [Label] { state.content?.labels ?? [] }
    var sites: [DiveSite] { state.content?.sites ?? [] }
    var teammates: [Teammate] { state.content?.teammates ?? [] }

    var canCreateManualDive: Bool { state.content != nil }
    var canFilter: Bool { state.content != nil }

    var canMergeSelection: Bool {
        state.content != nil && selectedDiveIDs.count >= 2
    }

    init(
        store: any GoodDiveStore,
        editingService: DiveEditingService,
        displayUnitSystem: UnitSystem = .metric,
        filter: DiveLogFilter = DiveLogFilter(),
        calendar: Calendar = .current,
        timeZone: TimeZone = .current,
        locale: Locale = .current,
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.editingService = editingService
        self.displayUnitSystem = displayUnitSystem
        self.filter = filter
        self.calendar = calendar
        self.timeZone = timeZone
        self.locale = locale
        self.now = now
    }

    /// Loads metadata entities and the filtered dive rows. A reload after the
    /// initial load keeps the currently loaded rows visible while refreshing.
    func reload() async {
        if state.content == nil {
            state = .initialLoading
        }
        do {
            let loadedLabels = try await store.allLabels().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let loadedSites = try await store.allDiveSites().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let loadedTeammates = try await store.allTeammates().sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }

            let siteNames = Dictionary(uniqueKeysWithValues: loadedSites.map { ($0.id, $0.name) })
            let sourceRecords = try await store.allSourceRecords()
            let sourceByID = Dictionary(uniqueKeysWithValues: sourceRecords.map { ($0.id, $0) })
            let dives = try await store.dives(matching: filter.query(calendar: calendar))
            let intervals = try await editingService.surfaceIntervals(calendar: calendar)
            let intervalByDive = Dictionary(
                uniqueKeysWithValues: intervals.map { ($0.currentDiveID, $0.duration.seconds) }
            )
            let dateFormatter = MetadataDateFormatter(timeZone: timeZone, locale: locale)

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
                let dateTimeText: String
                if let startTime = dive.startTime {
                    dateTimeText = DiveDisplayFormat.dateTime(
                        startTime,
                        calendar: calendar,
                        locale: locale
                    )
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
                        surfaceIntervalText: intervalByDive[dive.id].map(
                            DiveDisplayFormat.duration(seconds:)
                        )
                    )
                )
            }
            state = .loaded(
                DiveLogPresentation(
                    rows: built,
                    labels: loadedLabels,
                    sites: loadedSites,
                    teammates: loadedTeammates
                )
            )
            errorMessage = nil
        } catch {
            let message = "Could not load dive log: \(error.localizedDescription)"
            if state.content == nil {
                state = .failed(message)
            }
            errorMessage = message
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
        guard canFilter else { return }
        filter.diveSiteID = siteID
        await reload()
    }

    func setTeammate(_ teammateID: UUID?) async {
        guard canFilter else { return }
        filter.teammateID = teammateID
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
        startTime: Date? = nil,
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
            startTime: startTime ?? timestamp,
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
        isSelectingForMerge = active
        if !active {
            selectedDiveIDs = []
        }
    }

    func toggleMergeSelection(_ diveID: UUID) {
        guard state.content != nil, isSelectingForMerge else { return }
        if selectedDiveIDs.contains(diveID) {
            selectedDiveIDs.remove(diveID)
        } else {
            selectedDiveIDs.insert(diveID)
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
            isSelectingForMerge = false
            selectedDiveIDs = []
            await reload()
            return plan.mergedDive.id
        } catch {
            errorMessage = "Could not merge dives: \(error.localizedDescription)"
            return nil
        }
    }
}
