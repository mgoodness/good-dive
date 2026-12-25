import Foundation
import GoodDiveDomain
import Observation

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
    ) -> [OverrideFieldKey: OverrideValue?]? {
        let baseline = logbookDraft

        func trimmed(_ text: String) -> String {
            text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func positiveDecimal(_ text: String) -> Decimal? {
            let value = trimmed(text).replacingOccurrences(of: ",", with: ".")
            guard let decimal = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")),
                  decimal > 0
            else { return nil }
            return decimal
        }

        // Outer `nil` means validation failed; inner `nil` means no Override.
        func resolve(
            text draftText: String,
            baseline baselineText: String,
            existing: OverrideValue?,
            derived: OverrideValue?,
            invalidMessage: String,
            parse: (String) -> OverrideValue?
        ) -> OverrideValue?? {
            let text = trimmed(draftText)
            if text == trimmed(baselineText) {
                return .some(existing)
            }
            if text.isEmpty {
                return .some(nil)
            }
            guard let value = parse(text) else {
                errorMessage = invalidMessage
                return nil
            }
            // Re-entering the derived value in another spelling (e.g. "600"
            // for "10:00", or "10.0" for "10") is not a real change.
            if existing == nil, let derived, value == derived {
                return .some(nil)
            }
            return .some(value)
        }

        func parsePressure(_ text: String) -> OverrideValue? {
            guard let decimal = positiveDecimal(text) else { return nil }
            return .pressure(
                UnitConversion.pressure(decimal, in: displayUnitSystem.pressureUnit)
            )
        }

        func parseDuration(_ text: String) -> OverrideValue? {
            guard let seconds = Self.parseDurationSeconds(text), seconds > 0 else { return nil }
            return .duration(DeviceDuration(seconds: seconds))
        }

        func parseDepth(_ text: String) -> OverrideValue? {
            guard let decimal = positiveDecimal(text) else { return nil }
            return .depth(
                UnitConversion.depth(decimal, in: displayUnitSystem.depthUnit)
            )
        }

        func parseSCR(_ text: String) -> OverrideValue? {
            guard let decimal = positiveDecimal(text) else { return nil }
            return .number(decimal)
        }

        let derivedDurationValue: OverrideValue? = derivedDuration.flatMap { duration in
            duration.seconds > 0 ? .duration(duration) : nil
        }
        let derivedAverageDepthValue: OverrideValue? = derivedAverageDepth.map {
            .depth($0)
        }

        guard let startValue = resolve(
            text: draft.startPressureText,
            baseline: baseline.startPressureText,
            existing: latestOverrideValue(.startPressure, targetID: targetID),
            derived: nil,
            invalidMessage: "Start pressure must be a positive number",
            parse: parsePressure
        ) else { return nil }

        guard let endValue = resolve(
            text: draft.endPressureText,
            baseline: baseline.endPressureText,
            existing: latestOverrideValue(.endPressure, targetID: targetID),
            derived: nil,
            invalidMessage: "End pressure must be a positive number",
            parse: parsePressure
        ) else { return nil }

        guard let durationValue = resolve(
            text: draft.durationText,
            baseline: baseline.durationText,
            existing: latestOverrideValue(.duration, targetID: targetID),
            derived: derivedDurationValue,
            invalidMessage: "Duration must be mm:ss or seconds",
            parse: parseDuration
        ) else { return nil }

        guard let depthValue = resolve(
            text: draft.averageDepthText,
            baseline: baseline.averageDepthText,
            existing: latestOverrideValue(.averageDepth, targetID: targetID),
            derived: derivedAverageDepthValue,
            invalidMessage: "Average depth must be a positive number",
            parse: parseDepth
        ) else { return nil }

        guard let scrValue = resolve(
            text: draft.scrOverrideText,
            baseline: baseline.scrOverrideText,
            existing: latestOverrideValue(.scr, targetID: targetID),
            derived: nil,
            invalidMessage: "SCR must be a positive number",
            parse: parseSCR
        ) else { return nil }

        return [
            .startPressure: startValue,
            .endPressure: endValue,
            .duration: durationValue,
            .averageDepth: depthValue,
            .scr: scrValue,
        ]
    }

    func applySCROverrides(
        _ desired: [OverrideFieldKey: OverrideValue?],
        targetID: UUID
    ) async throws {
        let existing = try await store.overrides(targetID: targetID)
        for key in OverrideFieldKey.allCases {
            guard let desiredValue = desired[key] else { continue }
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
            waterCapacityText: Self.format(
                UnitConversion.value(of: cylinder.waterCapacity, in: displayUnitSystem.volumeUnit)
            ),
            ratedPressureText: Self.format(
                UnitConversion.value(of: cylinder.ratedPressure, in: displayUnitSystem.pressureUnit)
            ),
            count: supply.cylinderSet.count
        )
    }

    /// Updates an imported/manual Gas supply's Cylinder water capacity and
    /// rated pressure (and derived tank factor/preset) so Dive SCR is usable.
    @discardableResult
    func saveGasSupply(_ draft: DiveGasSupplyDraft) async -> Bool {
        let capacityText = draft.waterCapacityText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let pressureText = draft.ratedPressureText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let capacityValue = Decimal(
            string: capacityText,
            locale: Locale(identifier: "en_US_POSIX")
        ), capacityValue > 0 else {
            errorMessage = "Cylinder water capacity must be a positive number"
            return false
        }
        guard let pressureValue = Decimal(
            string: pressureText,
            locale: Locale(identifier: "en_US_POSIX")
        ), pressureValue > 0 else {
            errorMessage = "Cylinder rated pressure must be a positive number"
            return false
        }
        do {
            guard var supply = try await store.gasSupply(id: draft.id) else {
                errorMessage = "Gas supply not found"
                return false
            }
            let waterCapacity = UnitConversion.volume(capacityValue, in: displayUnitSystem.volumeUnit)
            let ratedPressure = UnitConversion.pressure(pressureValue, in: displayUnitSystem.pressureUnit)
            let descriptor = CylinderPresetCatalog.cylinder(for: draft.preset)
            let matchesPreset = draft.preset != .custom
                && abs(waterCapacity.millilitres - descriptor.waterCapacity.millilitres)
                    <= WeightingConstants.capacityToleranceMillilitres
                && abs(ratedPressure.millibars - descriptor.ratedPressure.millibars)
                    <= WeightingConstants.pressureToleranceMillibars
            let base = matchesPreset ? descriptor : nil
            let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let cylinder = Cylinder(
                id: supply.cylinderSet.cylinder.id,
                name: trimmedName.isEmpty ? supply.cylinderSet.cylinder.name : trimmedName,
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

    /// Label for the empty Gas supply action, naming the configured default.
    var addGasSupplyTitle: String {
        let name = CylinderSetNaming.label(
            preset: defaultCylinder.preset,
            count: defaultCylinder.count,
            unitSystem: displayUnitSystem
        )
        return "Add \(name) gas supply"
    }

    /// Deletes a Gas supply from this dive, then reloads the dive and derived
    /// values. Source records, samples and Overrides stay untouched (ADR-0003,
    /// ADR-0005); the store also removes PressureGap rows that belong to it.
    @discardableResult
    func deleteGasSupply(id: UUID) async -> Bool {
        do {
            guard let supply = try await store.gasSupply(id: id) else {
                errorMessage = "Gas supply not found"
                return false
            }
            try await store.deleteGasSupply(id: id)
            let remaining = try await store.gasSupplies(diveID: supply.diveID ?? diveID)
                .filter { $0.id != id }
            if supply.role == .primary,
               !remaining.contains(where: { $0.role == .primary }),
               var promoted = remaining.first
            {
                promoted.role = .primary
                try await store.saveGasSupply(promoted)
            }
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

    /// Adds a manual primary Gas supply configured from the default Cylinder.
    @discardableResult
    func addGasSupply() async -> UUID? {
        await addGasSupply(preset: defaultCylinder.preset, count: defaultCylinder.count)
    }

    /// Adds a manual primary Gas supply (for manually created dives without a
    /// computer record) using a published cylinder preset and count.
    @discardableResult
    func addGasSupply(
        preset: CylinderPreset,
        count: CylinderCount = .single
    ) async -> UUID? {
        guard let dive else {
            errorMessage = "Dive not found"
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
                diveID: dive.id,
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
        let configurationID = linkedWeightCheck?.equipmentConfigurationID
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
