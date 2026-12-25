import Foundation
import GoodDiveDomain
import Observation

/// `@MainActor` view model for dive detail.
///
/// Reads only `GoodDiveStore` value types and domain services; imported data is
/// presented read-only with Override provenance (ADR-0003, ADR-0008). The
/// screen waits on `state` so no card, field value or field action is shown
/// until the initial load completes.
@MainActor
@Observable
final class DiveDetailViewModel {
    @ObservationIgnored let store: any GoodDiveStore
    @ObservationIgnored let editingService: DiveEditingService
    @ObservationIgnored let diveID: UUID
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let timeZone: TimeZone
    @ObservationIgnored let locale: Locale
    @ObservationIgnored let now: () -> Date

    var displayUnitSystem: UnitSystem
    var defaultCylinder: DefaultCylinder
    /// Whether Settings holds an explicitly chosen default Cylinder; a legacy
    /// setting keeps the 12 L single fallback for new Gas supplies (SPEC §2.2).
    var hasExplicitDefaultCylinder: Bool

    var isGasSupplyChooserPresented = false
    var gasSupplyChooserSelection: DefaultCylinder

    /// Loaded dive presentation; `.initialLoading` until `reload()` finishes.
    private(set) var state: LoadState<DiveDetailPresentation> = .initialLoading
    var errorMessage: String?
    var statusMessage: String?

    var mergeSelectionIDs: Set<UUID> = []

    var pendingUndoConfirmation: UndoConfirmationPresentation?
    var replacementDiveID: UUID?
    var isWorking = false

    init(
        store: any GoodDiveStore,
        editingService: DiveEditingService,
        diveID: UUID,
        displayUnitSystem: UnitSystem = .metric,
        defaultCylinder: DefaultCylinder = .fallback,
        hasExplicitDefaultCylinder: Bool = false,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current,
        locale: Locale = .current,
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.editingService = editingService
        self.diveID = diveID
        self.displayUnitSystem = displayUnitSystem
        self.defaultCylinder = defaultCylinder
        self.hasExplicitDefaultCylinder = hasExplicitDefaultCylinder
        self.gasSupplyChooserSelection = Self.resolveDefaultCylinder(
            defaultCylinder: defaultCylinder,
            hasExplicitDefaultCylinder: hasExplicitDefaultCylinder
        )
        self.calendar = calendar
        self.timeZone = timeZone
        self.locale = locale
        self.now = now
    }

    /// Explicit-vs-fallback rule for the default Cylinder: an explicit
    /// Settings choice wins, otherwise the legacy 12 L single applies.
    static func resolveDefaultCylinder(
        defaultCylinder: DefaultCylinder,
        hasExplicitDefaultCylinder: Bool
    ) -> DefaultCylinder {
        hasExplicitDefaultCylinder ? defaultCylinder : .fallback
    }

    // MARK: Loaded presentation accessors

    private var content: DiveDetailPresentation? {
        state.content
    }

    var dive: Dive? { content?.dive }
    var isNotFound: Bool {
        if case .failed(let message) = state {
            return message == "Dive not found"
        }
        return false
    }
    var displayName: String { content?.displayName ?? "" }
    var displayNameSource: DiveDisplayNameSource { content?.displayNameSource ?? .placeholder }
    var siteSubtitle: String? { content?.siteSubtitle }
    var dateTimeText: String? { content?.dateTimeText }
    var durationText: String { content?.durationText ?? "—" }
    var maxDepthText: String { content?.maxDepthText ?? "—" }
    /// Effective duration shown/prefilled for logbook edits: in-water duration,
    /// falling back to Device duration when samples are absent or empty.
    var derivedDuration: DeviceDuration? { content?.derivedDuration }
    /// Effective average depth shown/prefilled for logbook edits: in-water
    /// average depth, falling back to the imported summary average depth.
    var derivedAverageDepth: Depth? { content?.derivedAverageDepth }

    var logbook: LogbookPresentation { content?.logbook ?? .empty }
    var equipment: EquipmentSummaryPresentation? { content?.equipment }
    var weightCheckSummary: WeightCheckSummaryPresentation? { content?.weightCheckSummary }
    var derived: DerivedValuesPresentation { content?.derived ?? .empty }
    var importedData: ImportedDataPresentation? { content?.importedData }
    var profile: DiveProfilePresentation {
        content?.profile ?? DiveProfilePresentation.build(samples: [], storedGaps: [])
    }

    var splitCandidates: [SplitCandidatePresentation] { content?.splitCandidates ?? [] }
    var undoKind: DiveUndoKind? { content?.undoKind }
    var mergeChoices: [MergeDiveChoice] { content?.mergeChoices ?? [] }

    var allSites: [DiveSite] { content?.allSites ?? [] }
    var allTeammates: [Teammate] { content?.allTeammates ?? [] }
    var allLabels: [Label] { content?.allLabels ?? [] }
    var allEquipmentConfigurations: [EquipmentConfiguration] {
        content?.allEquipmentConfigurations ?? []
    }
    var allWeightChecks: [WeightCheck] { content?.allWeightChecks ?? [] }
    var activeOverrides: [Override] { content?.activeOverrides ?? [] }
    var gasSupplies: [GasSupply] { content?.gasSupplies ?? [] }
    var linkedWeightCheck: WeightCheck? { content?.linkedWeightCheck }

    // MARK: Action availability (loaded state only)

    var canEditLogbook: Bool { content != nil }
    var canEditGasSupplies: Bool { content != nil }
    var canEditWeightCheck: Bool { content != nil }

    var canSplit: Bool {
        content != nil && !splitCandidates.isEmpty
    }

    var canUndo: Bool {
        content != nil && undoKind != nil
    }

    var canMerge: Bool {
        content != nil && mergeChoices.count >= 2
    }

    var canMergeSelection: Bool {
        content != nil && mergeSelectionIDs.count >= 2
    }

    var undoActionTitle: String? {
        guard content != nil else { return nil }
        switch undoKind {
        case .split: return "Unsplit"
        case .merge: return "Unmerge"
        case nil: return nil
        }
    }

    // MARK: Load

    func reload() async {
        if state.content == nil {
            state = .initialLoading
        }
        do {
            guard let loaded = try await store.dive(id: diveID) else {
                let message = "Dive not found"
                if state.content == nil {
                    state = .failed(message)
                }
                errorMessage = message
                return
            }

            let sites = try await store.allDiveSites()
            let teammates = try await store.allTeammates()
            let labels = try await store.allLabels()
            let sortedSites = sites.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let sortedTeammates = teammates.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let sortedLabels = labels.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let configurations = try await store.allEquipmentConfigurations()
            let weightChecks = try await store.allWeightChecks()

            let siteByID = Dictionary(uniqueKeysWithValues: sites.map { ($0.id, $0) })
            let teammateByID = Dictionary(uniqueKeysWithValues: teammates.map { ($0.id, $0) })
            let labelByID = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, $0) })
            let configurationByID = Dictionary(
                uniqueKeysWithValues: configurations.map { ($0.id, $0) }
            )
            let weightCheckByID = Dictionary(uniqueKeysWithValues: weightChecks.map { ($0.id, $0) })

            let siteName = loaded.diveSiteID.flatMap { siteByID[$0]?.name }
            let dateFormatter = MetadataDateFormatter(timeZone: timeZone, locale: locale)
            let listRow = DiveListRowResolver.resolve(
                for: loaded,
                siteName: siteName,
                dateFormatter: dateFormatter
            )
            let loadedDisplayName = listRow.displayName.value
            let loadedDisplayNameSource = listRow.displayName.source
            let loadedSiteSubtitle = listRow.siteName
            let loadedDateTimeText = loaded.startTime.map {
                DiveDisplayFormat.dateTime($0, calendar: calendar, locale: locale)
            }

            // Source records and their Overrides.
            var sourceRecords: [SourceRecord] = []
            for recordID in loaded.sourceRecordIDs {
                if let record = try await store.sourceRecord(id: recordID) {
                    sourceRecords.append(record)
                }
            }
            let supplies = try await store.gasSupplies(diveID: loaded.id)
            let overrides = try await collectOverrides(
                dive: loaded,
                sourceRecordIDs: sourceRecords.map(\.id),
                supplyIDs: supplies.map(\.id)
            )
            let overridePresentations = overrides.map { presentOverride($0) }

            // Derived values and profile.
            let summary = try? await editingService.derivedSummary(for: loaded.id)
            let samples = (try? await editingService.samples(for: loaded.id)) ?? []
            var storedGaps: [PressureGap] = []
            if let primarySupply = supplies.first(where: { $0.role == .primary }) ?? supplies.first {
                storedGaps = try await store.pressureGaps(gasSupplyID: primarySupply.id)
            }
            let loadedProfile = DiveProfilePresentation.build(
                samples: samples,
                storedGaps: storedGaps
            )
            let surfaceIntervals = try await editingService.surfaceIntervals(calendar: calendar)
            let surfaceInterval = surfaceIntervals.first { $0.currentDiveID == loaded.id }

            let firstSource = sourceRecords.first
            let inWaterSeconds = summary?.duration.seconds ?? 0
            let durationSeconds: Int?
            if inWaterSeconds > 0 {
                durationSeconds = inWaterSeconds
            } else if let deviceDuration = firstSource?.deviceDuration {
                durationSeconds = deviceDuration.seconds
            } else if summary != nil {
                durationSeconds = inWaterSeconds
            } else {
                durationSeconds = nil
            }
            let maxDepth = summary?.maxDepth ?? firstSource?.deviceMaxDepth
            let loadedDurationText =
                durationSeconds.map(DiveDisplayFormat.duration(seconds:)) ?? "—"
            let loadedMaxDepthText =
                maxDepth.map { DiveDisplayFormat.depth($0, in: displayUnitSystem) } ?? "—"
            let loadedDerivedDuration = durationSeconds.map(DeviceDuration.init(seconds:))
            let loadedDerivedAverageDepth =
                summary?.averageDepth ?? firstSource?.deviceAverageDepth

            let loadedDerived = presentDerived(
                summary: summary,
                surfaceInterval: surfaceInterval,
                overrides: overridePresentations,
                hasGasSupplies: !supplies.isEmpty
            )

            // Linked Weight check summary.
            let linkedCheck: WeightCheck?
            if let checkID = loaded.weightCheckID, let check = weightCheckByID[checkID] {
                linkedCheck = check
            } else if let fallback = try await store.weightCheck(forDiveID: loaded.id) {
                linkedCheck = fallback
            } else {
                linkedCheck = nil
            }
            let loadedWeightCheckSummary = linkedCheck.map {
                presentWeightCheck(
                    $0,
                    configurationName: configurationByID[$0.equipmentConfigurationID]?.name
                        ?? "Unknown configuration"
                )
            }

            // Equipment configuration link.
            let loadedEquipment: EquipmentSummaryPresentation?
            if let configurationID = loaded.equipmentConfigurationID,
               let configuration = configurationByID[configurationID]
            {
                loadedEquipment = presentEquipment(configuration)
            } else {
                loadedEquipment = nil
            }

            // Logbook fields.
            let sourceDiveNumber = sourceRecords.compactMap(\.diveNumber).first
            let diveNumberOverridden: Bool
            if let sourceDiveNumber, let diveNumber = loaded.diveNumber {
                diveNumberOverridden = sourceDiveNumber != diveNumber
            } else {
                diveNumberOverridden = false
            }
            let airTemperatureText = loaded.conditions.airTemperature.map { entered in
                DiveDisplayFormat.temperature(entered.canonical, in: displayUnitSystem)
            }
            let loadedLogbook = LogbookPresentation(
                name: nonBlank(loaded.name),
                diveNumberText: loaded.diveNumber.map(String.init),
                diveNumberIsOverridden: diveNumberOverridden,
                importedDiveNumberText: sourceDiveNumber.map(String.init),
                siteName: nonBlank(siteName),
                teammates: loaded.teammateIDs.compactMap { teammateByID[$0]?.name },
                labels: loaded.labelIDs.compactMap { labelByID[$0]?.name },
                notes: nonBlank(loaded.notes),
                weather: nonBlank(loaded.conditions.weather),
                visibility: nonBlank(loaded.conditions.visibility),
                airTemperatureText: airTemperatureText,
                entryText: loaded.entry.map(DiveDisplayFormat.entry),
                equipmentName: loaded.equipmentConfigurationID
                    .flatMap { configurationByID[$0]?.name }
            )

            // Imported Source records rendered read-only.
            let loadedImportedData: ImportedDataPresentation?
            if sourceRecords.isEmpty {
                loadedImportedData = nil
            } else {
                loadedImportedData = ImportedDataPresentation(
                    isReadOnly: true,
                    records: sourceRecords.map { presentSourceRecord($0) },
                    overrides: overridePresentations
                )
            }

            // Valid split points and undo availability.
            let rawCandidates = (try? await editingService.splitCandidates(for: loaded.id)) ?? []
            let loadedSplitCandidates = rawCandidates.map { candidate in
                let splitMilliseconds = samples.indices.contains(candidate.splitPoint.sampleIndex)
                    ? samples[candidate.splitPoint.sampleIndex].timeMilliseconds
                    : 0
                let splitText = DiveDisplayFormat.duration(
                    seconds: Int(max(0, splitMilliseconds) / 1_000)
                )
                let surfaceText = DiveDisplayFormat.duration(candidate.surfaceDuration)
                return SplitCandidatePresentation(
                    candidate: candidate,
                    title: "Split at \(splitText)",
                    detailText: "Surface interval \(surfaceText) · \(candidate.firstHalfSampleCount) samples before, \(candidate.secondHalfSampleCount) after"
                )
            }
            let loadedUndoKind = await editingService.pendingUndo(for: loaded.id)

            // Merge selection choices.
            let visibleDives = try await store.dives()
            let loadedMergeChoices = visibleDives.map { choiceDive in
                let choiceSite = choiceDive.diveSiteID.flatMap { siteID in
                    sites.first { $0.id == siteID }?.name
                }
                let choiceRow = DiveListRowResolver.resolve(
                    for: choiceDive,
                    siteName: choiceSite,
                    dateFormatter: dateFormatter
                )
                let choiceDate = choiceDive.startTime.map {
                    DiveDisplayFormat.dateTime($0, calendar: calendar, locale: locale)
                } ?? "Undated"
                return MergeDiveChoice(
                    id: choiceDive.id,
                    displayName: choiceRow.displayName.value,
                    dateTimeText: choiceDate,
                    isCurrentDive: choiceDive.id == loaded.id
                )
            }
            if mergeSelectionIDs.isEmpty {
                mergeSelectionIDs = [loaded.id]
            } else {
                mergeSelectionIDs.insert(loaded.id)
            }

            let presentation = DiveDetailPresentation(
                dive: loaded,
                displayName: loadedDisplayName,
                displayNameSource: loadedDisplayNameSource,
                siteSubtitle: loadedSiteSubtitle,
                dateTimeText: loadedDateTimeText,
                durationText: loadedDurationText,
                maxDepthText: loadedMaxDepthText,
                derivedDuration: loadedDerivedDuration,
                derivedAverageDepth: loadedDerivedAverageDepth,
                logbook: loadedLogbook,
                equipment: loadedEquipment,
                weightCheckSummary: loadedWeightCheckSummary,
                derived: loadedDerived,
                importedData: loadedImportedData,
                profile: loadedProfile,
                splitCandidates: loadedSplitCandidates,
                undoKind: loadedUndoKind,
                mergeChoices: loadedMergeChoices,
                allSites: sortedSites,
                allTeammates: sortedTeammates,
                allLabels: sortedLabels,
                allEquipmentConfigurations: configurations,
                allWeightChecks: weightChecks,
                activeOverrides: overrides,
                gasSupplies: supplies,
                linkedWeightCheck: linkedCheck
            )
            state = .loaded(presentation)
            errorMessage = nil
        } catch {
            let message = "Could not load dive: \(error.localizedDescription)"
            if state.content == nil {
                state = .failed(message)
            }
            errorMessage = message
        }
    }
}
