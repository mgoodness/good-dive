import Foundation
import GoodDiveDomain
import Observation

extension DiveDetailViewModel {
    // MARK: Logbook editing

    /// Current editable logbook draft for the loaded dive.
    ///
    /// Prefilled-derived-vs-Override UX: duration and average depth show an
    /// existing Override when present, otherwise the dive's current derived
    /// value (duration falls back to Device duration when samples are absent or
    /// empty; average depth falls back to the imported summary average). Saving
    /// only creates an Override for a field the user actually changed; clearing
    /// a field removes its Override and reverts to the derived value. Pressure
    /// and SCR fields stay blank unless an Override exists. Numeric pressure
    /// and depth values use the app's display rounding (0.1 bar/m, whole
    /// psi/ft), and unchanged text preserves the Override's canonical value.
    var logbookDraft: DiveLogbookDraft {
        guard let dive else { return DiveLogbookDraft() }
        var draft = DiveLogbookDraft()
        draft.name = dive.name ?? ""
        draft.diveNumber = dive.diveNumber.map(String.init) ?? ""
        draft.diveSiteID = dive.diveSiteID
        draft.teammateIDs = Set(dive.teammateIDs)
        draft.leadershipRole = dive.leadership?.role
        draft.leadershipPersonID = dive.leadership?.personID
        draft.ownRole = dive.ownRole
        draft.tripID = dive.tripID
        draft.operatorOverrideID = dive.operatorOverrideID
        draft.labelIDs = Set(dive.labelIDs)
        draft.notes = dive.notes ?? ""
        draft.weather = dive.conditions.weather ?? ""
        draft.visibility =
            dive.conditions.visibility.map {
                DiveDisplayFormat.depthValue($0, in: displayUnitSystem)
            } ?? ""
        draft.airTemperature =
            dive.conditions.airTemperature.map {
                DiveDisplayFormat.formatted(
                    UnitConversion.displayTemperature(
                        $0,
                        in: displayUnitSystem.temperatureUnit,
                        roundingIncrement: Decimal(string: "0.01")!
                    ),
                    maxFractionDigits: 2
                )
            } ?? ""
        draft.startDateTime = dive.startDateTime
        draft.entry = dive.entry
        draft.equipmentConfigurationID = dive.equipmentConfigurationID
        draft.weightCheckID = dive.weightCheckID
        draft.inputUnitSystem = displayUnitSystem
        draft.weightCarried = WeightCarriedDraft(prefilling: dive.weightCarried, in: displayUnitSystem)
        draft.waterTypeOverride = WaterTypeOverride.draftOverride(current: dive.waterType, imported: importedWaterType)
        if case let .pressure(value)? = latestOverrideValue(.startPressure, targetID: dive.id) {
            draft.startPressureText = DiveDisplayFormat.pressureValue(value, in: displayUnitSystem)
        }
        if case let .pressure(value)? = latestOverrideValue(.endPressure, targetID: dive.id) {
            draft.endPressureText = DiveDisplayFormat.pressureValue(value, in: displayUnitSystem)
        }
        if case let .duration(value)? = latestOverrideValue(.duration, targetID: dive.id) {
            draft.durationText = DiveDisplayFormat.duration(value)
        } else if let derivedDuration, derivedDuration.seconds > 0 {
            draft.durationText = DiveDisplayFormat.duration(derivedDuration)
        }
        if case let .depth(value)? = latestOverrideValue(.averageDepth, targetID: dive.id) {
            draft.averageDepthText = DiveDisplayFormat.depthValue(value, in: displayUnitSystem)
        } else if let derivedAverageDepth {
            draft.averageDepthText = DiveDisplayFormat.depthValue(
                derivedAverageDepth,
                in: displayUnitSystem
            )
        }
        if case let .number(value)? = latestOverrideValue(.scr, targetID: dive.id) {
            draft.scrOverrideText = Self.format(value)
        }
        return draft
    }

    /// The start offered when the diver sets one on a dive with none: the
    /// current wall-clock reading in the model's calendar zone.
    func defaultDiveStart() -> LocalDateTime {
        LocalDateTime(instant: now(), in: calendar.timeZone)
    }

    /// Persists edited Good Dive-owned logbook fields and applies any entered
    /// start/end pressure, duration, average depth and SCR Overrides with user
    /// provenance. Bumps `logbookRevision` only when logbook fields changed.
    @discardableResult
    func saveLogbook(_ draft: DiveLogbookDraft) async -> Bool {
        guard canEditLogbook, let current = dive else {
            errorMessage = canEditLogbook ? Self.diveNotFoundMessage : Self.diveNotLoadedMessage
            return false
        }
        if let issue = DiveLogbookValidation.diveNumberIssue(draft.diveNumber) {
            errorMessage = issue.message
            return false
        }
        let parsedNumber = DiveLogbookValidation.parseDiveNumber(draft.diveNumber)
        if let message = DiveLogbookValidation.leadershipPersonMessage(
            role: draft.leadershipRole,
            personID: draft.leadershipPersonID
        ) {
            errorMessage = message
            return false
        }
        if let issue = DiveLogbookValidation.airTemperatureIssue(draft.airTemperature) {
            errorMessage = issue.message
            return false
        }
        if let issue = DiveLogbookValidation.visibilityIssue(draft.visibility) {
            errorMessage = issue.message
            return false
        }
        let parsedVisibility = DiveLogbookValidation.parsePositiveDecimal(draft.visibility).map {
            UnitConversion.depth($0, in: draft.inputUnitSystem.depthUnit)
        }
        let parsedTemperature = DiveLogbookValidation.parseAirTemperature(draft.airTemperature).map {
            UnitConversion.temperature($0, in: draft.inputUnitSystem.temperatureUnit)
        }

        let parsedWeightCarried: WeightCarried?
        switch DiveLogbookValidation.weightCarried(from: draft) {
        case .none:
            parsedWeightCarried = nil
        case let .value(carried):
            parsedWeightCarried = carried
        case let .invalid(issue):
            errorMessage = issue.message
            return false
        }

        guard let desiredOverrides = desiredSCROverrides(from: draft, targetID: current.id) else {
            return false
        }

        var updated = current
        updated.name = nonBlank(draft.name)
        updated.diveNumber = parsedNumber
        updated.diveSiteID = draft.diveSiteID
        updated.teammateIDs = draft.teammateIDs.sorted {
            $0.uuidString < $1.uuidString
        }
        updated.leadership = DiveLogbookValidation.leadership(
            role: draft.leadershipRole,
            personID: draft.leadershipPersonID
        )
        updated.ownRole = draft.ownRole
        updated.tripID = draft.tripID
        updated.operatorOverrideID = draft.operatorOverrideID
        updated.labelIDs = draft.labelIDs.sorted {
            $0.uuidString < $1.uuidString
        }
        updated.notes = nonBlank(draft.notes)
        updated.conditions = DiveConditions(
            weather: nonBlank(draft.weather),
            visibility: parsedVisibility,
            airTemperature: parsedTemperature
        )
        updated.startDateTime = DiveStartCorrection.resolved(draft: draft.startDateTime, baseline: importedStart)
        updated.entry = draft.entry
        updated.equipmentConfigurationID = draft.equipmentConfigurationID
        updated.weightCheckID = draft.weightCheckID
        updated.weightCarried = parsedWeightCarried
        updated.waterType = WaterTypeOverride.resolved(override: draft.waterTypeOverride, imported: importedWaterType)

        do {
            if updated != current {
                updated.logbookRevision += 1
                try await store.saveDive(updated)
            }
            try await applySCROverrides(desiredOverrides, targetID: current.id)
            errorMessage = nil
            statusMessage = "Logbook updated"
            await reload()
            return true
        } catch {
            errorMessage = "Could not save logbook: \(error.localizedDescription)"
            return false
        }
    }

    // MARK: Metadata creation helpers

    func createMetadataEntity<T>(
        failurePrefix: String,
        operation: () async throws -> T
    ) async -> T? {
        do {
            let value = try await operation()
            errorMessage = nil
            await reload()
            return value
        } catch {
            errorMessage = "\(failurePrefix): \(error.localizedDescription)"
            return nil
        }
    }

    func createSite(name: String) async -> DiveSite? {
        await createMetadataEntity(failurePrefix: "Could not create dive site") {
            try await MetadataService(store: store).createDiveSite(name: name)
        }
    }

    func createPerson(name: String) async -> Person? {
        await createMetadataEntity(failurePrefix: "Could not create teammate") {
            try await MetadataService(store: store).createPerson(name: name)
        }
    }

    func createLabel(name: String) async -> Label? {
        await createMetadataEntity(failurePrefix: "Could not create label") {
            try await MetadataService(store: store).createLabel(name: name)
        }
    }

    func createTrip(name: String) async -> Trip? {
        await createMetadataEntity(failurePrefix: "Could not create trip") {
            try await MetadataService(store: store).createTrip(name: name)
        }
    }

    func createOperator(name: String) async -> Operator? {
        await createMetadataEntity(failurePrefix: "Could not create operator") {
            try await MetadataService(store: store).createOperator(name: name)
        }
    }

    /// Clears a Dive's Operator override so it inherits its Trip's Operator
    /// again. Returns false when nothing was cleared or the save failed.
    @discardableResult
    func clearOperatorOverride() async -> Bool {
        guard let current = dive, current.operatorOverrideID != nil else { return false }
        var draft = logbookDraft
        draft.operatorOverrideID = nil
        return await saveLogbook(draft)
    }
}
