import Foundation
import GoodDiveDomain
import Observation

/// `@MainActor` view model for dive detail.
///
/// Reads only `GoodDiveStore` value types and domain services; imported data is
/// presented read-only with Override provenance (ADR-0003, ADR-0008).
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

    var dive: Dive?
    var isNotFound = false
    var isLoading = false
    var errorMessage: String?
    var statusMessage: String?

    var displayName = ""
    var displayNameSource: DiveDisplayNameSource = .placeholder
    var siteSubtitle: String?
    var dateTimeText: String?
    var durationText = "—"
    var maxDepthText = "—"
    /// Effective duration shown/prefilled for logbook edits: in-water duration,
    /// falling back to Device duration when samples are absent or empty.
    var derivedDuration: DeviceDuration?
    /// Effective average depth shown/prefilled for logbook edits: in-water
    /// average depth, falling back to the imported summary average depth.
    var derivedAverageDepth: Depth?

    var logbook = LogbookPresentation.empty
    var equipment: EquipmentSummaryPresentation?
    var weightCheckSummary: WeightCheckSummaryPresentation?
    var derived = DerivedValuesPresentation.empty
    var importedData: ImportedDataPresentation?
    var profile = DiveProfilePresentation.build(samples: [], storedGaps: [])

    var splitCandidates: [SplitCandidatePresentation] = []
    var undoKind: DiveUndoKind?
    var mergeChoices: [MergeDiveChoice] = []
    var mergeSelectionIDs: Set<UUID> = []

    var allSites: [DiveSite] = []
    var allTeammates: [Teammate] = []
    var allLabels: [Label] = []
    var allEquipmentConfigurations: [EquipmentConfiguration] = []
    var allWeightChecks: [WeightCheck] = []
    var activeOverrides: [Override] = []
    var gasSupplies: [GasSupply] = []
    var linkedWeightCheck: WeightCheck?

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

    var canSplit: Bool {
        !splitCandidates.isEmpty
    }

    var canUndo: Bool {
        undoKind != nil
    }

    var canMergeSelection: Bool {
        mergeSelectionIDs.count >= 2
    }

    var undoActionTitle: String? {
        switch undoKind {
        case .split: "Unsplit"
        case .merge: "Unmerge"
        case nil: nil
        }
    }

    // MARK: Load

    func reload() async {
        isLoading = true
        defer { isLoading = false }
        do {
            guard let loaded = try await store.dive(id: diveID) else {
                isNotFound = true
                dive = nil
                errorMessage = "Dive not found"
                return
            }
            isNotFound = false
            dive = loaded

            let sites = try await store.allDiveSites()
            let teammates = try await store.allTeammates()
            let labels = try await store.allLabels()
            allSites = sites.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            allTeammates = teammates.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            allLabels = labels.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            allEquipmentConfigurations = try await store.allEquipmentConfigurations()
            allWeightChecks = try await store.allWeightChecks()

            let siteByID = Dictionary(uniqueKeysWithValues: sites.map { ($0.id, $0) })
            let teammateByID = Dictionary(uniqueKeysWithValues: teammates.map { ($0.id, $0) })
            let labelByID = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, $0) })
            let configurationByID = Dictionary(
                uniqueKeysWithValues: allEquipmentConfigurations.map { ($0.id, $0) }
            )
            let weightCheckByID = Dictionary(uniqueKeysWithValues: allWeightChecks.map { ($0.id, $0) })

            let siteName = loaded.diveSiteID.flatMap { siteByID[$0]?.name }
            let dateFormatter = MetadataDateFormatter(timeZone: timeZone, locale: locale)
            let listRow = DiveListRowResolver.resolve(
                for: loaded,
                siteName: siteName,
                dateFormatter: dateFormatter
            )
            displayName = listRow.displayName.value
            displayNameSource = listRow.displayName.source
            siteSubtitle = listRow.siteName
            dateTimeText = loaded.startTime.map {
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
            gasSupplies = supplies
            let overrides = try await collectOverrides(
                dive: loaded,
                sourceRecordIDs: sourceRecords.map(\.id),
                supplyIDs: supplies.map(\.id)
            )
            activeOverrides = overrides
            let overridePresentations = overrides.map { presentOverride($0) }

            // Derived values and profile.
            let summary = try? await editingService.derivedSummary(for: loaded.id)
            let samples = (try? await editingService.samples(for: loaded.id)) ?? []
            var storedGaps: [PressureGap] = []
            if let primarySupply = supplies.first(where: { $0.role == .primary }) ?? supplies.first {
                storedGaps = try await store.pressureGaps(gasSupplyID: primarySupply.id)
            }
            profile = DiveProfilePresentation.build(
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
            durationText = durationSeconds.map(DiveDisplayFormat.duration(seconds:)) ?? "—"
            maxDepthText = maxDepth.map { DiveDisplayFormat.depth($0, in: displayUnitSystem) } ?? "—"
            derivedDuration = durationSeconds.map(DeviceDuration.init(seconds:))
            derivedAverageDepth = summary?.averageDepth ?? firstSource?.deviceAverageDepth

            derived = presentDerived(
                summary: summary,
                surfaceInterval: surfaceInterval,
                overrides: overridePresentations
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
            linkedWeightCheck = linkedCheck
            weightCheckSummary = linkedCheck.map {
                presentWeightCheck(
                    $0,
                    configurationName: configurationByID[$0.equipmentConfigurationID]?.name
                        ?? "Unknown configuration"
                )
            }

            // Equipment configuration link.
            if let configurationID = loaded.equipmentConfigurationID,
               let configuration = configurationByID[configurationID]
            {
                equipment = presentEquipment(configuration)
            } else {
                equipment = nil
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
            logbook = LogbookPresentation(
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
            if sourceRecords.isEmpty {
                importedData = nil
            } else {
                importedData = ImportedDataPresentation(
                    isReadOnly: true,
                    records: sourceRecords.map { presentSourceRecord($0) },
                    overrides: overridePresentations
                )
            }

            // Valid split points and undo availability.
            let rawCandidates = (try? await editingService.splitCandidates(for: loaded.id)) ?? []
            splitCandidates = rawCandidates.map { candidate in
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
            undoKind = await editingService.pendingUndo(for: loaded.id)

            // Merge selection choices.
            let visibleDives = try await store.dives()
            mergeChoices = visibleDives.map { choiceDive in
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

            errorMessage = nil
        } catch {
            errorMessage = "Could not load dive: \(error.localizedDescription)"
        }
    }
}
