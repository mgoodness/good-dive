import Foundation
import GoodDiveDomain
import Observation

extension DiveDetailViewModel {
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
        if case let .pressure(value)? = latestOverrideValue(.startPressure, targetID: dive.id) {
            draft.startPressureText = Self.format(
                UnitConversion.value(of: value, in: displayUnitSystem.pressureUnit)
            )
        }
        if case let .pressure(value)? = latestOverrideValue(.endPressure, targetID: dive.id) {
            draft.endPressureText = Self.format(
                UnitConversion.value(of: value, in: displayUnitSystem.pressureUnit)
            )
        }
        if case let .duration(value)? = latestOverrideValue(.duration, targetID: dive.id) {
            draft.durationText = DiveDisplayFormat.duration(value)
        }
        if case let .depth(value)? = latestOverrideValue(.averageDepth, targetID: dive.id) {
            draft.averageDepthText = Self.format(
                UnitConversion.value(of: value, in: displayUnitSystem.depthUnit)
            )
        }
        if case let .number(value)? = latestOverrideValue(.scr, targetID: dive.id) {
            draft.scrOverrideText = Self.format(value)
        }
        return draft
    }

    /// Persists edited Good Dive-owned logbook fields and applies any entered
    /// start/end pressure, duration, average depth and SCR Overrides with user
    /// provenance. Bumps `logbookRevision` only when logbook fields changed.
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

    func createTeammate(name: String) async -> Teammate? {
        await createMetadataEntity(failurePrefix: "Could not create teammate") {
            try await MetadataService(store: store).createTeammate(name: name)
        }
    }

    func createLabel(name: String) async -> Label? {
        await createMetadataEntity(failurePrefix: "Could not create label") {
            try await MetadataService(store: store).createLabel(name: name)
        }
    }
}
