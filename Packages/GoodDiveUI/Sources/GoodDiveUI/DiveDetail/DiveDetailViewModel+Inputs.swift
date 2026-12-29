import Foundation
import GoodDiveDomain
import Observation

/// Outcome of comparing one logbook Override input with its draft baseline.
enum OverrideResolution {
    /// The entered value failed strict parsing/validation.
    case invalid
    /// The text matches the baseline; keep the stored Override unchanged.
    case unchanged
    /// Apply this value; `nil` removes the Override and reverts to derived.
    case set(OverrideValue?)
}

extension DiveDetailViewModel {
    // MARK: SCR / pressure Overrides (SPEC §4.3, §5.2)

    func latestOverrideValue(
        _ key: OverrideFieldKey,
        targetID: UUID
    ) -> OverrideValue? {
        activeOverrides
            .filter { $0.targetID == targetID && key.aliases.contains($0.fieldKey) }
            .sorted { lhs, rhs in
                if lhs.recordedAt != rhs.recordedAt { return lhs.recordedAt < rhs.recordedAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .last?
            .value
    }

    /// Resolves the Override fields from a logbook draft against the draft's
    /// baseline (what `logbookDraft` would show for the current dive).
    ///
    /// Prefilled-derived-vs-Override UX: the duration and average depth fields
    /// show an existing Override if one exists, otherwise the dive's current
    /// derived value. Saving compares the submitted text with that baseline:
    /// unchanged text keeps an existing Override's canonical value exactly
    /// (display rounding never rewrites canonical fixed-point storage), clearing
    /// a field removes its Override and reverts to the derived value, and a
    /// changed non-empty value creates or updates a user-entered Override.
    /// Pressure and SCR fields are blank unless an Override exists and follow
    /// the same unchanged/cleared/changed rules.
    func desiredSCROverrides(
        from draft: DiveLogbookDraft,
        targetID: UUID
    ) -> [OverrideFieldKey: OverrideResolution]? {
        let baseline = logbookDraft

        func trimmed(_ text: String) -> String {
            DiveLogbookValidation.trimmed(text)
        }

        func resolve(
            text draftText: String,
            baseline baselineText: String,
            existing: OverrideValue?,
            derived: OverrideValue?,
            invalidMessage: String,
            parse: (String) -> OverrideValue?
        ) -> OverrideResolution {
            let text = trimmed(draftText)
            if text == trimmed(baselineText) {
                return .unchanged
            }
            if text.isEmpty {
                return .set(nil)
            }
            guard let value = parse(text) else {
                errorMessage = invalidMessage
                return .invalid
            }
            // Re-entering the derived value in another spelling (e.g. "600"
            // for "10:00", or "10.0" for "10") is not a real change.
            if existing == nil, let derived, value == derived {
                return .set(nil)
            }
            return .set(value)
        }

        func parsePressure(_ text: String) -> OverrideValue? {
            guard let decimal = DiveLogbookValidation.parsePositiveDecimal(text) else {
                return nil
            }
            return .pressure(
                UnitConversion.pressure(decimal, in: displayUnitSystem.pressureUnit)
            )
        }

        func parseDuration(_ text: String) -> OverrideValue? {
            guard let seconds = DiveLogbookValidation.parseDurationSeconds(text), seconds > 0
            else { return nil }
            return .duration(DeviceDuration(seconds: seconds))
        }

        func parseDepth(_ text: String) -> OverrideValue? {
            guard let decimal = DiveLogbookValidation.parsePositiveDecimal(text) else {
                return nil
            }
            return .depth(
                UnitConversion.depth(decimal, in: displayUnitSystem.depthUnit)
            )
        }

        func parseSCR(_ text: String) -> OverrideValue? {
            guard let decimal = DiveLogbookValidation.parsePositiveDecimal(text) else {
                return nil
            }
            return .number(decimal)
        }

        func isInvalid(_ resolution: OverrideResolution) -> Bool {
            if case .invalid = resolution { return true }
            return false
        }

        let derivedDurationValue: OverrideValue? = derivedDuration.flatMap { duration in
            duration.seconds > 0 ? .duration(duration) : nil
        }
        let derivedAverageDepthValue: OverrideValue? = derivedAverageDepth.map {
            .depth($0)
        }

        let startValue = resolve(
            text: draft.startPressureText,
            baseline: baseline.startPressureText,
            existing: latestOverrideValue(.startPressure, targetID: targetID),
            derived: nil,
            invalidMessage: DiveLogbookEditorValidationIssue.invalidStartPressure.message,
            parse: parsePressure
        )
        guard !isInvalid(startValue) else { return nil }

        let endValue = resolve(
            text: draft.endPressureText,
            baseline: baseline.endPressureText,
            existing: latestOverrideValue(.endPressure, targetID: targetID),
            derived: nil,
            invalidMessage: DiveLogbookEditorValidationIssue.invalidEndPressure.message,
            parse: parsePressure
        )
        guard !isInvalid(endValue) else { return nil }

        let durationValue = resolve(
            text: draft.durationText,
            baseline: baseline.durationText,
            existing: latestOverrideValue(.duration, targetID: targetID),
            derived: derivedDurationValue,
            invalidMessage: DiveLogbookEditorValidationIssue.invalidDuration.message,
            parse: parseDuration
        )
        guard !isInvalid(durationValue) else { return nil }

        let depthValue = resolve(
            text: draft.averageDepthText,
            baseline: baseline.averageDepthText,
            existing: latestOverrideValue(.averageDepth, targetID: targetID),
            derived: derivedAverageDepthValue,
            invalidMessage: DiveLogbookEditorValidationIssue.invalidAverageDepth.message,
            parse: parseDepth
        )
        guard !isInvalid(depthValue) else { return nil }

        let scrValue = resolve(
            text: draft.scrOverrideText,
            baseline: baseline.scrOverrideText,
            existing: latestOverrideValue(.scr, targetID: targetID),
            derived: nil,
            invalidMessage: DiveLogbookEditorValidationIssue.invalidSCR.message,
            parse: parseSCR
        )
        guard !isInvalid(scrValue) else { return nil }

        return [
            .startPressure: startValue,
            .endPressure: endValue,
            .duration: durationValue,
            .averageDepth: depthValue,
            .scr: scrValue,
        ]
    }

    func applySCROverrides(
        _ desired: [OverrideFieldKey: OverrideResolution],
        targetID: UUID
    ) async throws {
        let existing = try await store.overrides(targetID: targetID)
        for key in OverrideFieldKey.allCases {
            guard let resolution = desired[key] else { continue }
            let desiredValue: OverrideValue?
            switch resolution {
            case .invalid, .unchanged:
                continue
            case .set(let value):
                desiredValue = value
            }
            let matching = existing.filter { key.aliases.contains($0.fieldKey) }
            let currentValue = matching.last?.value
            if let desiredValue {
                if currentValue == desiredValue { continue }
                for override in matching {
                    try await store.deleteOverride(id: override.id)
                }
                try await store.saveOverride(
                    Override(
                        targetID: targetID,
                        fieldKey: key.rawValue,
                        value: desiredValue,
                        source: .userEntered,
                        recordedAt: now()
                    )
                )
            } else if !matching.isEmpty {
                for override in matching {
                    try await store.deleteOverride(id: override.id)
                }
            }
        }
    }

    // MARK: Gas supply cylinder capacity (SPEC §2.2, §5.2)

    var primaryGasSupply: GasSupply? {
        gasSupplies.first { $0.role == .primary } ?? gasSupplies.first
    }

    func gasSupplyDraft(for supply: GasSupply) -> DiveGasSupplyDraft {
        let cylinder = supply.cylinderSet.cylinder
        return DiveGasSupplyDraft(
            id: supply.id,
            name: cylinder.name,
            preset: cylinder.preset,
            waterCapacityText: EditableWaterCapacity.displayText(for: cylinder.waterCapacity),
            ratedPressureText: DiveDisplayFormat.pressureValue(
                cylinder.ratedPressure,
                in: displayUnitSystem
            ),
            count: supply.cylinderSet.count
        )
    }

    /// Updates an imported/manual Gas supply's Cylinder water capacity and
    /// rated pressure (and derived tank factor/preset) so Dive SCR is usable.
    ///
    /// Prefilled-display-vs-canonical UX: the draft shows display-rounded
    /// volume/pressure values. Saving compares each submitted text with the
    /// baseline draft; unchanged text preserves the stored canonical
    /// capacity/pressure exactly so display rounding never drifts storage or
    /// flips a published preset to `.custom`. Changed text parses strictly and
    /// converts to canonical. This mirrors the logbook Override baseline rules.
    @discardableResult
    func saveGasSupply(_ draft: DiveGasSupplyDraft) async -> Bool {
        guard canEditGasSupplies else {
            errorMessage = Self.diveNotLoadedMessage
            return false
        }
        guard let parsedWaterCapacity = EditableWaterCapacity.parsePositiveVolume(draft.waterCapacityText)
        else {
            errorMessage = "Cylinder water capacity must be a positive number"
            return false
        }
        guard let pressureValue = StrictDecimal.parsePositiveInput(draft.ratedPressureText) else {
            errorMessage = "Cylinder rated pressure must be a positive number"
            return false
        }
        do {
            guard var supply = try await store.gasSupply(id: draft.id) else {
                errorMessage = "Gas supply not found"
                return false
            }
            let baseline = gasSupplyDraft(for: supply)
            let capacityUnchanged =
                DiveLogbookValidation.trimmed(draft.waterCapacityText)
                == DiveLogbookValidation.trimmed(baseline.waterCapacityText)
            let pressureUnchanged =
                DiveLogbookValidation.trimmed(draft.ratedPressureText)
                == DiveLogbookValidation.trimmed(baseline.ratedPressureText)
            let existingCylinder = supply.cylinderSet.cylinder
            let waterCapacity =
                capacityUnchanged
                ? existingCylinder.waterCapacity
                : parsedWaterCapacity
            let ratedPressure =
                pressureUnchanged
                ? existingCylinder.ratedPressure
                : UnitConversion.pressure(pressureValue, in: displayUnitSystem.pressureUnit)
            let descriptor = CylinderPresetCatalog.cylinder(for: draft.preset)
            let matchesPreset =
                draft.preset != .custom
                && abs(waterCapacity.millilitres - descriptor.waterCapacity.millilitres)
                    <= WeightingConstants.capacityToleranceMillilitres
                && abs(ratedPressure.millibars - descriptor.ratedPressure.millibars)
                    <= WeightingConstants.pressureToleranceMillibars
            let base = matchesPreset ? descriptor : nil
            let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let cylinder = Cylinder(
                id: existingCylinder.id,
                name: trimmedName.isEmpty ? existingCylinder.name : trimmedName,
                waterCapacity: waterCapacity,
                ratedPressure: ratedPressure,
                nominalGasVolume: base?.nominalGasVolume,
                preset: matchesPreset ? draft.preset : .custom,
                gueTankFactor: base?.gueTankFactor
            )
            supply.cylinderSet.cylinder = cylinder
            supply.cylinderSet.count = draft.count
            try await store.saveGasSupply(supply)
            errorMessage = nil
            statusMessage = "Gas supply updated"
            await reload()
            return true
        } catch {
            errorMessage = "Could not save gas supply: \(error.localizedDescription)"
            return false
        }
    }

    /// Generic label for the empty Gas supply action; the chooser names every
    /// available Cylinder set and preselects the configured default.
    var addGasSupplyTitle: String {
        "Add gas supply"
    }

    /// Deletes a Gas supply from this dive, then reloads the dive and derived
    /// values. Source records, samples and Overrides stay untouched (ADR-0003,
    /// ADR-0005); the store removes PressureGap rows that belong to it and
    /// promotes the earliest remaining supply when a primary was deleted.
    @discardableResult
    func deleteGasSupply(id: UUID) async -> Bool {
        guard canEditGasSupplies else {
            errorMessage = Self.diveNotLoadedMessage
            return false
        }
        do {
            guard try await store.gasSupply(id: id) != nil else {
                errorMessage = "Gas supply not found"
                return false
            }
            try await store.deleteGasSupply(id: id)
            errorMessage = nil
            statusMessage = "Gas supply deleted"
            await reload()
            return true
        } catch {
            await reload()
            errorMessage = "Could not delete gas supply: \(error.localizedDescription)"
            return false
        }
    }

    /// All Cylinder-set choices offered when adding a Gas supply.
    var gasSupplyChooserOptions: [DefaultCylinder] {
        DefaultCylinder.publishedOptions
    }

    /// The default Cylinder that applies to new Gas supplies: the explicit
    /// Settings choice when one exists, otherwise the legacy 12 L single.
    var resolvedDefaultCylinder: DefaultCylinder {
        Self.resolveDefaultCylinder(
            defaultCylinder: defaultCylinder,
            hasExplicitDefaultCylinder: hasExplicitDefaultCylinder
        )
    }

    /// Clamps a candidate to an option the chooser actually offers, falling
    /// back to the 12 L single when it is not in the list (for example Custom).
    private func offeredGasSupplyChooserSelection(
        _ candidate: DefaultCylinder
    ) -> DefaultCylinder {
        gasSupplyChooserOptions.contains(candidate) ? candidate : .fallback
    }

    /// Opens the Gas-supply chooser with the configured default preselected
    /// when it appears in the offered options.
    func presentGasSupplyChooser() {
        guard canEditGasSupplies else { return }
        gasSupplyChooserSelection = offeredGasSupplyChooserSelection(
            resolvedDefaultCylinder
        )
        errorMessage = nil
        isGasSupplyChooserPresented = true
    }

    /// Dismisses the chooser without adding a Gas supply.
    func cancelGasSupplyChooser() {
        isGasSupplyChooserPresented = false
    }

    /// Confirms the open chooser and adds the selected Cylinder set. Returns
    /// nil without touching the dive when no chooser is open or saving fails;
    /// a failure keeps the chooser open with its error message visible.
    @discardableResult
    func confirmGasSupplyChooser() async -> UUID? {
        guard canEditGasSupplies, isGasSupplyChooserPresented else { return nil }
        let selection = offeredGasSupplyChooserSelection(gasSupplyChooserSelection)
        gasSupplyChooserSelection = selection
        guard
            let supplyID = await addGasSupply(
                preset: selection.preset,
                count: selection.count
            )
        else {
            return nil
        }
        isGasSupplyChooserPresented = false
        return supplyID
    }

    /// Adds a manual primary Gas supply configured from the resolved default
    /// Cylinder (explicit Settings choice, otherwise the 12 L single fallback).
    @discardableResult
    func addGasSupply() async -> UUID? {
        let resolved = resolvedDefaultCylinder
        return await addGasSupply(preset: resolved.preset, count: resolved.count)
    }

    /// Adds a manual primary Gas supply (for manually created dives without a
    /// computer record) using a published cylinder preset and count.
    @discardableResult
    func addGasSupply(
        preset: CylinderPreset,
        count: CylinderCount = .single
    ) async -> UUID? {
        guard canEditGasSupplies else {
            errorMessage = Self.diveNotLoadedMessage
            return nil
        }
        guard let loadedDive = dive else {
            errorMessage = Self.diveNotFoundMessage
            return nil
        }
        do {
            let timestamp = now()
            let supplyID = UUID()
            let cylinderSet = CylinderPresetCatalog.cylinderSet(
                preset: preset,
                count: count,
                label: nil
            )
            let supply = GasSupply(
                id: supplyID,
                diveID: loadedDive.id,
                sourceRecordID: nil,
                role: .primary,
                gasMix: GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air),
                cylinderSet: cylinderSet,
                createdAt: timestamp
            )
            try await store.saveGasSupply(supply)
            errorMessage = nil
            statusMessage = "Gas supply added"
            await reload()
            return supplyID
        } catch {
            errorMessage = "Could not add gas supply: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Weight check entry & pre-dive lookup (SPEC §6.2, §6.4)

    var preDiveLookupPrefill: PreDiveLookupPrefill {
        guard let dive else { return PreDiveLookupPrefill() }
        return PreDiveLookupPrefill.from(dive: dive, check: linkedWeightCheck)
    }

    func makeWeightCheckForm() -> WeightCheckFormModel {
        let configurationID =
            linkedWeightCheck?.equipmentConfigurationID
            ?? dive?.equipmentConfigurationID
            ?? allEquipmentConfigurations.first?.id
        let waterType = linkedWeightCheck?.waterType ?? dive?.waterType ?? .fresh
        return WeightCheckFormModel(
            configurationID: configurationID,
            waterType: waterType,
            unitSystem: displayUnitSystem,
            existingChecks: allWeightChecks,
            linkedDiveID: dive?.id,
            now: now()
        )
    }

    @discardableResult
    func saveWeightCheck(_ form: WeightCheckFormModel) async -> Bool {
        guard canEditWeightCheck else {
            errorMessage = Self.diveNotLoadedMessage
            return false
        }
        do {
            _ = try await form.save(using: store)
            errorMessage = nil
            statusMessage = "Weight check saved"
            await reload()
            return true
        } catch {
            errorMessage = "Could not save weight check: \(error.localizedDescription)"
            return false
        }
    }
}
