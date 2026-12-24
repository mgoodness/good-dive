import Foundation
import GoodDiveDomain
import Observation

/// Provenance row for an Override applied to a dive, source record or supply.
struct OverrideProvenancePresentation: Identifiable, Hashable, Sendable {
    let id: UUID
    let fieldLabel: String
    let valueText: String
    let sourceText: String
    let recordedAtText: String
}

/// SCR eligibility and display state (SPEC §5.2).
struct SCRPresentation: Hashable, Sendable {
    let isAvailable: Bool
    let valueText: String?
    let unavailableReasons: [String]
    let isOverridden: Bool

    static let unavailable = SCRPresentation(
        isAvailable: false,
        valueText: nil,
        unavailableReasons: ["Derived values unavailable"],
        isOverridden: false
    )
}

/// Derived values over the in-water window (SPEC §2.1, §5.2).
struct DerivedValuesPresentation: Hashable, Sendable {
    let inWaterDurationText: String?
    /// Shown only when the device duration differs from in-water duration.
    let deviceDurationText: String?
    let deviceDurationDiffers: Bool
    let averageDepthText: String?
    let meanTemperatureText: String?
    let temperatureRangeText: String?
    let surfaceIntervalText: String?
    let tankStartPressureText: String?
    let tankEndPressureText: String?
    let scr: SCRPresentation
    let overrideProvenance: [OverrideProvenancePresentation]

    static let empty = DerivedValuesPresentation(
        inWaterDurationText: nil,
        deviceDurationText: nil,
        deviceDurationDiffers: false,
        averageDepthText: nil,
        meanTemperatureText: nil,
        temperatureRangeText: nil,
        surfaceIntervalText: nil,
        tankStartPressureText: nil,
        tankEndPressureText: nil,
        scr: .unavailable,
        overrideProvenance: []
    )
}

/// Good Dive-owned metadata/logbook fields shown on the detail screen.
struct LogbookPresentation: Hashable, Sendable {
    let name: String?
    let diveNumberText: String?
    let diveNumberIsOverridden: Bool
    /// Original imported dive number, preserved on the Source record.
    let importedDiveNumberText: String?
    let siteName: String?
    let teammates: [String]
    let labels: [String]
    let notes: String?
    let weather: String?
    let visibility: String?
    let airTemperatureText: String?
    let entryText: String?
    let equipmentName: String?

    static let empty = LogbookPresentation(
        name: nil,
        diveNumberText: nil,
        diveNumberIsOverridden: false,
        importedDiveNumberText: nil,
        siteName: nil,
        teammates: [],
        labels: [],
        notes: nil,
        weather: nil,
        visibility: nil,
        airTemperatureText: nil,
        entryText: nil,
        equipmentName: nil
    )
}

struct EquipmentSummaryPresentation: Hashable, Sendable {
    let id: UUID
    let name: String
    let components: [String]
}

/// Linked Weight check summary shown on dive detail (SPEC §2.3).
struct WeightCheckSummaryPresentation: Hashable, Sendable {
    let id: UUID
    let configurationName: String
    let dateTimeText: String
    let waterTypeText: String
    let totalWeightText: String
    let distributionText: String
    let tankGasStateText: String
    let outcomeText: String
    let provenanceText: String?
    let notes: String?
}

/// One imported Source record rendered read-only with its provenance.
struct ImportedRecordPresentation: Identifiable, Hashable, Sendable {
    let id: UUID
    let modelText: String
    let serialText: String
    let firmwareText: String?
    let logversionText: String?
    let deviceDurationText: String?
    let deviceMaxDepthText: String?
    let readOnlyNote: String
}

/// Imported data section: immutable source records plus applied Overrides.
struct ImportedDataPresentation: Hashable, Sendable {
    let isReadOnly: Bool
    let records: [ImportedRecordPresentation]
    let overrides: [OverrideProvenancePresentation]
}

/// One valid detected split point offered on dive detail.
struct SplitCandidatePresentation: Identifiable, Hashable, Sendable {
    let candidate: DiveSplitCandidate
    let title: String
    let detailText: String

    var id: DiveSplitPoint { candidate.splitPoint }
}

/// A dive that can be selected into a merge operation.
struct MergeDiveChoice: Identifiable, Hashable, Sendable {
    let id: UUID
    let displayName: String
    let dateTimeText: String
    let isCurrentDive: Bool
}

/// Undo confirmation request shown when logbook edits would be discarded.
struct UndoConfirmationPresentation: Identifiable, Hashable, Sendable {
    let id = UUID()
    let kind: DiveUndoKind
    let message: String
}

/// Editable Good Dive-owned logbook fields (SPEC §2.4; ADR-0007).
struct DiveLogbookDraft: Hashable, Sendable {
    var name: String = ""
    var diveNumber: String = ""
    var diveSiteID: UUID?
    var teammateIDs: Set<UUID> = []
    var labelIDs: Set<UUID> = []
    var notes: String = ""
    var weather: String = ""
    var visibility: String = ""
    var airTemperature: String = ""
    var airTemperatureUnit: TemperatureUnit = .celsius
    var entry: Entry?
    var equipmentConfigurationID: UUID?
    var weightCheckID: UUID?

    init() {}
}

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

    var displayUnitSystem: UnitSystem

    private(set) var dive: Dive?
    private(set) var isNotFound = false
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var statusMessage: String?

    private(set) var displayName = ""
    private(set) var displayNameSource: DiveDisplayNameSource = .placeholder
    private(set) var siteSubtitle: String?
    private(set) var dateTimeText: String?
    private(set) var durationText = "—"
    private(set) var maxDepthText = "—"

    private(set) var logbook = LogbookPresentation.empty
    private(set) var equipment: EquipmentSummaryPresentation?
    private(set) var weightCheckSummary: WeightCheckSummaryPresentation?
    private(set) var derived = DerivedValuesPresentation.empty
    private(set) var importedData: ImportedDataPresentation?
    private(set) var profile = DiveProfilePresentation.build(samples: [], storedGaps: [])

    private(set) var splitCandidates: [SplitCandidatePresentation] = []
    private(set) var undoKind: DiveUndoKind?
    private(set) var mergeChoices: [MergeDiveChoice] = []
    var mergeSelectionIDs: Set<UUID> = []

    private(set) var allSites: [DiveSite] = []
    private(set) var allTeammates: [Teammate] = []
    private(set) var allLabels: [Label] = []
    private(set) var allEquipmentConfigurations: [EquipmentConfiguration] = []
    private(set) var allWeightChecks: [WeightCheck] = []

    private(set) var pendingUndoConfirmation: UndoConfirmationPresentation?
    private(set) var replacementDiveID: UUID?
    private(set) var isWorking = false

    init(
        store: any GoodDiveStore,
        editingService: DiveEditingService,
        diveID: UUID,
        displayUnitSystem: UnitSystem = .metric,
        calendar: Calendar = .current,
        timeZone: TimeZone = .current,
        locale: Locale = .current
    ) {
        self.store = store
        self.editingService = editingService
        self.diveID = diveID
        self.displayUnitSystem = displayUnitSystem
        self.calendar = calendar
        self.timeZone = timeZone
        self.locale = locale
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

    // MARK: Split / merge / undo actions (SPEC §2.1)

    /// Splits at a validated detected surface interval and reloads the detail.
    func split(at candidate: DiveSplitCandidate) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            _ = try await editingService.split(diveID: diveID, at: candidate)
            errorMessage = nil
            statusMessage = "Dive split into 2 dives"
            await reload()
        } catch {
            errorMessage = "Could not split dive: \(error.localizedDescription)"
        }
    }

    /// Requests Unsplit or Unmerge, surfacing the edit-discard confirmation
    /// warning when logbook edits were made since the derived operation.
    func requestUndo() async {
        guard !isWorking, let kind = undoKind else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch kind {
            case .split:
                let outcome = try await editingService.unsplit(
                    diveID: diveID,
                    confirmDiscardEdits: false
                )
                switch outcome {
                case .unsplit:
                    pendingUndoConfirmation = nil
                    errorMessage = nil
                    statusMessage = "Split undone"
                    await reload()
                case let .requiresConfirmation(message):
                    pendingUndoConfirmation = UndoConfirmationPresentation(
                        kind: .split,
                        message: message
                    )
                }
            case .merge:
                let outcome = try await editingService.unmerge(
                    mergedDiveID: diveID,
                    confirmDiscardEdits: false
                )
                switch outcome {
                case .unmerged(let restored):
                    pendingUndoConfirmation = nil
                    errorMessage = nil
                    statusMessage = "Merge undone"
                    replacementDiveID = restored.first?.id
                    await reload()
                case let .requiresConfirmation(message):
                    pendingUndoConfirmation = UndoConfirmationPresentation(
                        kind: .merge,
                        message: message
                    )
                }
            }
        } catch {
            errorMessage = "Could not undo operation: \(error.localizedDescription)"
        }
    }

    /// Retries the pending undo with edit-discard confirmation.
    func confirmPendingUndo() async {
        guard let pending = pendingUndoConfirmation, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            switch pending.kind {
            case .split:
                let outcome = try await editingService.unsplit(
                    diveID: diveID,
                    confirmDiscardEdits: true
                )
                switch outcome {
                case .unsplit:
                    pendingUndoConfirmation = nil
                    errorMessage = nil
                    statusMessage = "Split undone"
                    await reload()
                case let .requiresConfirmation(message):
                    pendingUndoConfirmation = UndoConfirmationPresentation(
                        kind: .split,
                        message: message
                    )
                }
            case .merge:
                let outcome = try await editingService.unmerge(
                    mergedDiveID: diveID,
                    confirmDiscardEdits: true
                )
                switch outcome {
                case .unmerged(let restored):
                    pendingUndoConfirmation = nil
                    errorMessage = nil
                    statusMessage = "Merge undone"
                    replacementDiveID = restored.first?.id
                    await reload()
                case let .requiresConfirmation(message):
                    pendingUndoConfirmation = UndoConfirmationPresentation(
                        kind: .merge,
                        message: message
                    )
                }
            }
        } catch {
            errorMessage = "Could not undo operation: \(error.localizedDescription)"
            pendingUndoConfirmation = nil
        }
    }

    func cancelUndoConfirmation() {
        pendingUndoConfirmation = nil
    }

    // MARK: Logbook editing

    /// Current editable logbook draft for the loaded dive.
    var logbookDraft: DiveLogbookDraft {
        guard let dive else { return DiveLogbookDraft() }
        var draft = DiveLogbookDraft()
        draft.name = dive.name ?? ""
        draft.diveNumber = dive.diveNumber.map(String.init) ?? ""
        draft.diveSiteID = dive.diveSiteID
        draft.teammateIDs = Set(dive.teammateIDs)
        draft.labelIDs = Set(dive.labelIDs)
        draft.notes = dive.notes ?? ""
        draft.weather = dive.conditions.weather ?? ""
        draft.visibility = dive.conditions.visibility ?? ""
        draft.airTemperature = dive.conditions.airTemperature.map {
            DiveDisplayFormat.formatted($0.value, maxFractionDigits: 2)
        } ?? ""
        draft.airTemperatureUnit = dive.conditions.airTemperature?.unit
            ?? displayUnitSystem.temperatureUnit
        draft.entry = dive.entry
        draft.equipmentConfigurationID = dive.equipmentConfigurationID
        draft.weightCheckID = dive.weightCheckID
        return draft
    }

    /// Persists edited Good Dive-owned logbook fields. Bumps `logbookRevision`
    /// only when a field actually changed so Unsplit/Unmerge can warn on edits.
    @discardableResult
    func saveLogbook(_ draft: DiveLogbookDraft) async -> Bool {
        guard let current = dive else {
            errorMessage = "Dive not found"
            return false
        }
        let numberText = draft.diveNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        var parsedNumber: Int?
        if !numberText.isEmpty {
            guard let number = Int(numberText) else {
                errorMessage = "Dive number must be a whole number"
                return false
            }
            parsedNumber = number
        }
        let temperatureText = draft.airTemperature.trimmingCharacters(in: .whitespacesAndNewlines)
        var parsedTemperature: EnteredTemperature?
        if !temperatureText.isEmpty {
            guard let value = Decimal(
                string: temperatureText,
                locale: Locale(identifier: "en_US_POSIX")
            ) else {
                errorMessage = "Air temperature must be a number"
                return false
            }
            parsedTemperature = EnteredTemperature(
                value: value,
                unit: draft.airTemperatureUnit
            )
        }

        var updated = current
        updated.name = nonBlank(draft.name)
        updated.diveNumber = parsedNumber
        updated.diveSiteID = draft.diveSiteID
        updated.teammateIDs = draft.teammateIDs.sorted {
            $0.uuidString < $1.uuidString
        }
        updated.labelIDs = draft.labelIDs.sorted {
            $0.uuidString < $1.uuidString
        }
        updated.notes = nonBlank(draft.notes)
        updated.conditions = DiveConditions(
            weather: nonBlank(draft.weather),
            visibility: nonBlank(draft.visibility),
            airTemperature: parsedTemperature
        )
        updated.entry = draft.entry
        updated.equipmentConfigurationID = draft.equipmentConfigurationID
        updated.weightCheckID = draft.weightCheckID

        guard updated != current else {
            errorMessage = nil
            return true
        }
        updated.logbookRevision += 1
        do {
            try await store.saveDive(updated)
            errorMessage = nil
            statusMessage = "Logbook updated"
            await reload()
            return true
        } catch {
            errorMessage = "Could not save logbook: \(error.localizedDescription)"
            return false
        }
    }

    func createSite(name: String) async -> DiveSite? {
        do {
            let site = try await MetadataService(store: store).createDiveSite(name: name)
            errorMessage = nil
            await reload()
            return site
        } catch {
            errorMessage = "Could not create dive site: \(error.localizedDescription)"
            return nil
        }
    }

    func createTeammate(name: String) async -> Teammate? {
        do {
            let teammate = try await MetadataService(store: store).createTeammate(name: name)
            errorMessage = nil
            await reload()
            return teammate
        } catch {
            errorMessage = "Could not create teammate: \(error.localizedDescription)"
            return nil
        }
    }

    func createLabel(name: String) async -> Label? {
        do {
            let label = try await MetadataService(store: store).createLabel(name: name)
            errorMessage = nil
            await reload()
            return label
        } catch {
            errorMessage = "Could not create label: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Merge selection

    func toggleMergeSelection(_ id: UUID) {
        guard id != diveID else { return }
        if mergeSelectionIDs.contains(id) {
            mergeSelectionIDs.remove(id)
        } else {
            mergeSelectionIDs.insert(id)
        }
    }

    /// Merges the current dive plus selected other dives (2+ total).
    func mergeSelected() async {
        guard !isWorking else { return }
        guard mergeSelectionIDs.count >= 2 else {
            errorMessage = "Select at least two dives to merge"
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            let plan = try await editingService.merge(diveIDs: Array(mergeSelectionIDs))
            errorMessage = nil
            statusMessage = "Merged \(plan.orderedDives.count) dives"
            if plan.mergedDive.id != diveID {
                replacementDiveID = plan.mergedDive.id
            }
            await reload()
        } catch {
            errorMessage = "Could not merge dives: \(error.localizedDescription)"
        }
    }

    // MARK: Presentation helpers

    private func collectOverrides(
        dive: Dive,
        sourceRecordIDs: [UUID],
        supplyIDs: [UUID]
    ) async throws -> [Override] {
        var targets = Set(sourceRecordIDs)
        targets.insert(dive.id)
        targets.formUnion(supplyIDs)
        var collected: [Override] = []
        for target in targets {
            collected.append(contentsOf: try await store.overrides(targetID: target))
        }
        return collected.sorted { lhs, rhs in
            if lhs.recordedAt != rhs.recordedAt {
                return lhs.recordedAt < rhs.recordedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private func presentOverride(_ override: Override) -> OverrideProvenancePresentation {
        OverrideProvenancePresentation(
            id: override.id,
            fieldLabel: DiveDisplayFormat.overrideField(override.fieldKey),
            valueText: DiveDisplayFormat.overrideValue(override.value, in: displayUnitSystem),
            sourceText: DiveDisplayFormat.overrideSource(override.source),
            recordedAtText: DiveDisplayFormat.dateTime(
                override.recordedAt,
                calendar: calendar,
                locale: locale
            )
        )
    }

    private func presentDerived(
        summary: DerivedDiveSummary?,
        surfaceInterval: DiveSurfaceInterval?,
        overrides: [OverrideProvenancePresentation]
    ) -> DerivedValuesPresentation {
        guard let summary else {
            return DerivedValuesPresentation(
                inWaterDurationText: nil,
                deviceDurationText: nil,
                deviceDurationDiffers: false,
                averageDepthText: nil,
                meanTemperatureText: nil,
                temperatureRangeText: nil,
                surfaceIntervalText: surfaceInterval.map { DiveDisplayFormat.duration($0.duration) },
                tankStartPressureText: nil,
                tankEndPressureText: nil,
                scr: .unavailable,
                overrideProvenance: overrides
            )
        }
        let deviceDiffers = summary.deviceDurationDiffers
        let deviceDurationText: String?
        if deviceDiffers, let deviceDuration = summary.deviceDuration {
            deviceDurationText = DiveDisplayFormat.duration(deviceDuration)
        } else {
            deviceDurationText = nil
        }
        var temperatureRangeText: String?
        if let minimum = summary.minimumTemperature,
           let maximum = summary.maximumTemperature,
           minimum != maximum
        {
            let minText = DiveDisplayFormat.temperature(minimum, in: displayUnitSystem)
            let maxText = DiveDisplayFormat.temperature(maximum, in: displayUnitSystem)
            temperatureRangeText = "\(minText) – \(maxText)"
        }
        let scrResult = summary.scrResult
        let scrPresentation: SCRPresentation
        if let scr = scrResult.scr {
            scrPresentation = SCRPresentation(
                isAvailable: true,
                valueText: DiveDisplayFormat.scr(scr),
                unavailableReasons: [],
                isOverridden: !scrResult.appliedOverrides.isEmpty
            )
        } else {
            scrPresentation = SCRPresentation(
                isAvailable: false,
                valueText: nil,
                unavailableReasons: scrResult.unavailableReasons.map(
                    DiveDisplayFormat.scrUnavailableReason
                ),
                isOverridden: !scrResult.appliedOverrides.isEmpty
            )
        }
        return DerivedValuesPresentation(
            inWaterDurationText: DiveDisplayFormat.duration(summary.duration),
            deviceDurationText: deviceDurationText,
            deviceDurationDiffers: deviceDiffers,
            averageDepthText: summary.averageDepth.map {
                DiveDisplayFormat.depth($0, in: displayUnitSystem)
            },
            meanTemperatureText: summary.meanTemperature.map {
                DiveDisplayFormat.temperature($0, in: displayUnitSystem)
            },
            temperatureRangeText: temperatureRangeText,
            surfaceIntervalText: surfaceInterval.map { DiveDisplayFormat.duration($0.duration) },
            tankStartPressureText: summary.tankStartPressure.map {
                DiveDisplayFormat.pressure($0, in: displayUnitSystem)
            },
            tankEndPressureText: summary.tankEndPressure.map {
                DiveDisplayFormat.pressure($0, in: displayUnitSystem)
            },
            scr: scrPresentation,
            overrideProvenance: overrides
        )
    }

    private func presentWeightCheck(
        _ check: WeightCheck,
        configurationName: String
    ) -> WeightCheckSummaryPresentation {
        let distribution = check.distribution
        let distributionText = [
            "Ditchable \(DiveDisplayFormat.weight(distribution.ditchable, in: displayUnitSystem))",
            "Backplate \(DiveDisplayFormat.weight(distribution.backplate, in: displayUnitSystem))",
            "Trim \(DiveDisplayFormat.weight(distribution.trimPockets, in: displayUnitSystem))",
            "Ankle/other \(DiveDisplayFormat.weight(distribution.ankleOther, in: displayUnitSystem))",
        ].joined(separator: " · ")
        let provenanceText: String?
        if check.provenance == .legacyImported, !check.isConfirmed {
            provenanceText = "Legacy imported (unconfirmed)"
        } else {
            provenanceText = nil
        }
        return WeightCheckSummaryPresentation(
            id: check.id,
            configurationName: configurationName,
            dateTimeText: DiveDisplayFormat.dateTime(
                check.dateTime,
                calendar: calendar,
                locale: locale
            ),
            waterTypeText: DiveDisplayFormat.waterType(check.waterType),
            totalWeightText: DiveDisplayFormat.weight(check.totalWeight, in: displayUnitSystem),
            distributionText: distributionText,
            tankGasStateText: DiveDisplayFormat.tankGasState(
                check.tankGasState,
                in: displayUnitSystem
            ),
            outcomeText: DiveDisplayFormat.weightOutcome(
                check.outcome,
                in: displayUnitSystem
            ),
            provenanceText: provenanceText,
            notes: nonBlank(check.notes)
        )
    }

    private func presentEquipment(
        _ configuration: EquipmentConfiguration
    ) -> EquipmentSummaryPresentation {
        var components: [String] = []
        if let cylinderSet = configuration.cylinderSet {
            let count = cylinderSet.count == .doubles ? "doubles" : "single"
            components.append("\(cylinderSet.cylinder.name) \(count)")
        }
        if let suit = configuration.exposureSuit {
            switch suit.kind {
            case .drysuit:
                if let undergarment = suit.undergarment?.name, !undergarment.isEmpty {
                    components.append("Drysuit (\(undergarment))")
                } else {
                    components.append("Drysuit")
                }
            case .wetsuit:
                if let thickness = suit.thicknessMillimetres {
                    components.append("\(thickness) mm wetsuit")
                } else {
                    components.append("Wetsuit")
                }
            }
        }
        if let rig = configuration.rig {
            if let name = nonBlank(rig.name) {
                components.append(name)
            } else if let material = rig.backplateMaterial {
                components.append(material == .stainlessSteel ? "Stainless plate" : "Aluminium plate")
            }
        }
        for accessory in configuration.accessories {
            components.append(accessory.name)
        }
        return EquipmentSummaryPresentation(
            id: configuration.id,
            name: configuration.name,
            components: components
        )
    }

    private func presentSourceRecord(_ record: SourceRecord) -> ImportedRecordPresentation {
        let modelText: String
        if record.modelCode == 13 {
            modelText = "Peregrine TX"
        } else if let code = record.modelCode {
            modelText = "Model \(code)"
        } else {
            modelText = "Dive computer"
        }
        return ImportedRecordPresentation(
            id: record.id,
            modelText: modelText,
            serialText: record.computerSerial.rawValue,
            firmwareText: nonBlank(record.firmwareVersion),
            logversionText: record.logversion.map(String.init),
            deviceDurationText: record.deviceDuration.map(DiveDisplayFormat.duration),
            deviceMaxDepthText: record.deviceMaxDepth.map {
                DiveDisplayFormat.depth($0, in: displayUnitSystem)
            },
            readOnlyNote: "Imported data is read-only"
        )
    }

    private func nonBlank(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
