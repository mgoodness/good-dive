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
    @ObservationIgnored let deletionService: DiveDeletionService
    @ObservationIgnored let diveID: UUID
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let locale: Locale
    @ObservationIgnored let now: () -> Date

    var displayUnitSystem: UnitSystem
    var defaultCylinder: DefaultCylinder
    /// Whether Settings holds an explicitly chosen default Cylinder; a legacy
    /// setting keeps the 12 L single fallback for new Gas supplies (SPEC §2.2).
    var hasExplicitDefaultCylinder: Bool

    var isGasSupplyChooserPresented = false
    var gasSupplyChooserSelection: DefaultCylinder

    private var loadState = LoadStateStore<DiveDetailPresentation>()
    /// Loaded dive presentation; `.initialLoading` until `reload()` finishes.
    var state: LoadState<DiveDetailPresentation> { loadState.state }
    /// Error from a reload after `.loaded`; the loaded dive stays visible.
    var reloadErrorMessage: String? { loadState.reloadErrorMessage }
    var errorMessage: String?
    var statusMessage: String?

    static let diveNotLoadedMessage = "Dive not loaded"
    static let diveNotFoundMessage = "Dive not found"

    var mergeSelectionIDs: Set<UUID> = []

    var pendingUndoConfirmation: UndoConfirmationPresentation?
    var replacementDiveID: UUID?
    /// Deletion awaiting the diver's confirmation (GLOSSARY "Dive deletion").
    var pendingDeletion: DiveDeletionPlan?
    /// Set once the dive is deleted so the screen can return to the log.
    var didDeleteDive = false
    /// Dives removed by the deletion (the whole group for merged and split dives).
    var deletedDiveIDs: Set<UUID> = []
    var isWorking = false

    init(
        store: any GoodDiveStore,
        editingService: DiveEditingService,
        diveID: UUID,
        displayUnitSystem: UnitSystem = .metric,
        defaultCylinder: DefaultCylinder = .fallback,
        hasExplicitDefaultCylinder: Bool = false,
        calendar: Calendar = .current,
        locale: Locale = .current,
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.editingService = editingService
        self.deletionService = DiveDeletionService(store: store)
        self.diveID = diveID
        self.displayUnitSystem = displayUnitSystem
        self.defaultCylinder = defaultCylinder
        self.hasExplicitDefaultCylinder = hasExplicitDefaultCylinder
        self.gasSupplyChooserSelection = Self.resolveDefaultCylinder(
            defaultCylinder: defaultCylinder,
            hasExplicitDefaultCylinder: hasExplicitDefaultCylinder
        )
        self.calendar = calendar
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

    // MARK: Live model accessors used by editor sheets and actions

    private var content: DiveDetailPresentation? {
        state.content
    }

    var dive: Dive? { content?.dive }
    /// Effective duration shown/prefilled for logbook edits: in-water duration,
    /// falling back to Device duration when samples are absent or empty.
    var derivedDuration: DeviceDuration? { content?.derivedDuration }
    /// Effective average depth shown/prefilled for logbook edits: in-water
    /// average depth, falling back to the imported summary average depth.
    var derivedAverageDepth: Depth? { content?.derivedAverageDepth }

    var allSites: [DiveSite] { content?.allSites ?? [] }
    var allPeople: [Person] { content?.allPeople ?? [] }
    var allTrips: [Trip] { content?.allTrips ?? [] }
    var allOperators: [Operator] { content?.allOperators ?? [] }
    var allLabels: [Label] { content?.allLabels ?? [] }
    var allEquipmentConfigurations: [EquipmentConfiguration] {
        content?.allEquipmentConfigurations ?? []
    }
    var allWeightChecks: [WeightCheck] { content?.allWeightChecks ?? [] }
    var activeOverrides: [Override] { content?.activeOverrides ?? [] }
    var gasSupplies: [GasSupply] { content?.gasSupplies ?? [] }
    var linkedWeightCheck: WeightCheck? { content?.linkedWeightCheck }
    /// Water type the dive computer reported; nil when absent or unmappable.
    var importedWaterType: WaterType? { content?.importedWaterType }
    /// The dive computer's original start, read-only provenance for the editor.
    var importedStart: LocalDateTime? { content?.importedStart }

    // MARK: Action availability (loaded state only)

    var canEditLogbook: Bool { content != nil }
    var canEditGasSupplies: Bool { content != nil }
    var canEditWeightCheck: Bool { content != nil }

    var canSplit: Bool {
        guard let content else { return false }
        return !content.splitCandidates.isEmpty
    }

    var canUndo: Bool {
        content?.undoKind != nil
    }

    var canMerge: Bool {
        (content?.mergeChoices.count ?? 0) >= 2
    }

    var canMergeSelection: Bool {
        content != nil && mergeSelectionIDs.count >= 2
    }

    var undoActionTitle: String? {
        guard let content, let undoKind = content.undoKind else { return nil }
        switch undoKind {
        case .split: return "Unsplit"
        case .merge: return "Unmerge"
        }
    }

    // MARK: Load

    func reload() async {
        loadState.beginLoad()
        do {
            guard let loaded = try await store.dive(id: diveID) else {
                loadState.fail(Self.diveNotFoundMessage)
                return
            }

            let sites = try await store.allDiveSites()
            let people = try await store.allPeople()
            let trips = try await store.allTrips()
            let operators = try await store.allOperators()
            let labels = try await store.allLabels()
            let sortedSites = sites.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let sortedPeople = people.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let sortedTrips = trips.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let sortedOperators = operators.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let sortedLabels = labels.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            let configurations = try await store.allEquipmentConfigurations()
            let weightChecks = try await store.allWeightChecks()

            let siteByID = Dictionary(uniqueKeysWithValues: sites.map { ($0.id, $0) })
            let personByID = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0) })
            let tripByID = Dictionary(uniqueKeysWithValues: trips.map { ($0.id, $0) })
            let operatorByID = Dictionary(uniqueKeysWithValues: operators.map { ($0.id, $0) })
            let labelByID = Dictionary(uniqueKeysWithValues: labels.map { ($0.id, $0) })
            let configurationByID = Dictionary(
                uniqueKeysWithValues: configurations.map { ($0.id, $0) }
            )
            let weightCheckByID = Dictionary(uniqueKeysWithValues: weightChecks.map { ($0.id, $0) })

            let siteName = loaded.diveSiteID.flatMap { siteByID[$0]?.name }
            let dateFormatter = MetadataDateFormatter()
            let listRow = DiveListRowResolver.resolve(
                for: loaded,
                siteName: siteName,
                dateFormatter: dateFormatter
            )
            let loadedDisplayName = listRow.displayName.value
            let loadedSiteSubtitle = listRow.siteName
            let loadedDateTimeText = loaded.startDateTime.map(DiveDisplayFormat.dateTime)

            // Source records and their Overrides.
            var sourceRecords: [SourceRecord] = []
            for recordID in loaded.sourceRecordIDs {
                if let record = try await store.sourceRecord(id: recordID) {
                    sourceRecords.append(record)
                }
            }
            let computers = try await store.allDiveComputers()
            let computerBySerial = Dictionary(
                uniqueKeysWithValues: computers.map { ($0.serial, $0) }
            )
            let sourceRecordSerials = Dictionary(
                uniqueKeysWithValues: sourceRecords.map { ($0.id, $0.computerSerial) }
            )
            let loadedComputerName: String?
            if let serial = loaded.primaryComputerSerial(
                sourceRecordSerials: sourceRecordSerials
            ) {
                loadedComputerName =
                    (computerBySerial[serial] ?? DiveComputer(serial: serial))
                    .displayName
            } else {
                loadedComputerName = nil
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
            let hasPressureSeries =
                !storedGaps.isEmpty
                || samples.contains { !$0.gasSupplyPressures.isEmpty }
            let surfaceIntervals = try await editingService.surfaceIntervals()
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
                hasGasSupplyPressures: !supplies.isEmpty && hasPressureSeries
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
            let loadedImportedWaterType = WaterTypeOverride.imported(from: sourceRecords)
            let sourceDiveNumber = sourceRecords.compactMap(\.diveNumber).first
            let diveNumberOverridden: Bool
            if let sourceDiveNumber, let diveNumber = loaded.diveNumber {
                diveNumberOverridden = sourceDiveNumber != diveNumber
            } else {
                diveNumberOverridden = false
            }
            let airTemperatureText = loaded.conditions.airTemperature.map { temperature in
                DiveDisplayFormat.temperature(temperature, in: displayUnitSystem)
            }
            let visibilityText = loaded.conditions.visibility.map { visibility in
                DiveDisplayFormat.depth(visibility, in: displayUnitSystem)
            }
            // The Effective Operator is resolved live: the Dive's own override,
            // otherwise the Operator of the Trip it is linked to (ADR-0019).
            let tripOperatorIDs: [UUID: UUID] = trips.reduce(into: [:]) { result, trip in
                if let operatorID = trip.operatorID {
                    result[trip.id] = operatorID
                }
            }
            let effectiveOperatorID = EffectiveOperator.resolve(
                for: loaded,
                tripOperatorIDs: tripOperatorIDs
            )
            let effectiveOperatorName = effectiveOperatorID.flatMap { operatorByID[$0]?.name }
            let linkedTrip = loaded.tripID.flatMap { tripByID[$0] }
            let inheritedOperatorName = linkedTrip.flatMap { trip in
                trip.operatorID.flatMap { operatorByID[$0]?.name }
            }
            let operatorSourceText: String?
            if loaded.operatorOverrideID != nil {
                operatorSourceText =
                    inheritedOperatorName.map { name in
                        "Override \u{b7} inherited \(name) suppressed"
                    } ?? "Override on this dive"
            } else if let linkedTrip, inheritedOperatorName != nil {
                operatorSourceText = "Inherited from \(linkedTrip.name)"
            } else {
                operatorSourceText = nil
            }
            let loadedLogbook = LogbookPresentation(
                name: nonBlank(loaded.name),
                diveNumberText: loaded.diveNumber.map(String.init),
                diveNumberIsOverridden: diveNumberOverridden,
                importedDiveNumberText: sourceDiveNumber.map(String.init),
                siteName: nonBlank(siteName),
                teammates: loaded.teammateIDs.compactMap { personByID[$0]?.name },
                leadershipLabel: loaded.leadership?.role.displayName ?? "Dive leader / Instructor",
                leadershipText: loaded.leadership.map { leadership in
                    guard let name = personByID[leadership.personID]?.name else {
                        return leadership.role.displayName
                    }
                    return "\(leadership.role.displayName) · \(name)"
                },
                ownRoleText: loaded.ownRole?.displayName,
                tripName: loaded.tripID.flatMap { tripByID[$0]?.name },
                operatorName: effectiveOperatorName,
                operatorIsOverridden: EffectiveOperator.isOverridden(loaded),
                operatorSourceText: operatorSourceText,
                labels: loaded.labelIDs.compactMap { labelByID[$0]?.name },
                notes: nonBlank(loaded.notes),
                weather: nonBlank(loaded.conditions.weather),
                visibilityText: visibilityText,
                airTemperatureText: airTemperatureText,
                entryText: loaded.entry.map(DiveDisplayFormat.entry),
                equipmentName: loaded.equipmentConfigurationID
                    .flatMap { configurationByID[$0]?.name },
                weightCarriedText: loaded.weightCarried.map {
                    DiveDisplayFormat.weightCarried($0.total, in: displayUnitSystem)
                },
                weightCarriedDetailText: loaded.weightCarried.flatMap {
                    DiveDisplayFormat.weightCarriedDetail($0, in: displayUnitSystem)
                },
                waterTypeText: loaded.waterType.map(DiveDisplayFormat.waterType),
                waterTypeIsOverridden: WaterTypeOverride.isOverridden(
                    current: loaded.waterType,
                    imported: loadedImportedWaterType,
                    hasSourceRecords: !sourceRecords.isEmpty
                ),
                importedWaterTypeText: loadedImportedWaterType.map(DiveDisplayFormat.waterType)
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
                let splitMilliseconds =
                    samples.indices.contains(candidate.splitPoint.sampleIndex)
                    ? samples[candidate.splitPoint.sampleIndex].timeMilliseconds
                    : 0
                let splitText = DiveDisplayFormat.duration(
                    seconds: Int(max(0, splitMilliseconds) / 1_000)
                )
                let surfaceText = DiveDisplayFormat.duration(candidate.surfaceDuration)
                return SplitCandidatePresentation(
                    candidate: candidate,
                    title: "Split at \(splitText)",
                    detailText:
                        "Surface interval \(surfaceText) · \(candidate.firstHalfSampleCount) samples before, \(candidate.secondHalfSampleCount) after"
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
                let choiceDate = choiceDive.startDateTime.map(DiveDisplayFormat.dateTime) ?? "Undated"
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
                siteSubtitle: loadedSiteSubtitle,
                dateTimeText: loadedDateTimeText,
                computerName: loadedComputerName,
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
                allPeople: sortedPeople,
                allTrips: sortedTrips,
                allOperators: sortedOperators,
                allLabels: sortedLabels,
                allEquipmentConfigurations: configurations,
                allWeightChecks: weightChecks,
                activeOverrides: overrides,
                gasSupplies: supplies,
                linkedWeightCheck: linkedCheck,
                importedWaterType: loadedImportedWaterType,
                importedStart: DiveStartCorrection.baseline(for: loaded, sourceRecords: sourceRecords)
            )
            loadState.succeed(presentation)
            errorMessage = nil
        } catch {
            loadState.fail("Could not load dive: \(error.localizedDescription)")
        }
    }
}
