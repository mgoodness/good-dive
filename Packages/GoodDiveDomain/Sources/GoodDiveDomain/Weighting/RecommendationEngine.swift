import Foundation

/// Evaluates a Weight recommendation from the diver's own neutral anchor
/// checks plus sourced deltas (SPEC §2.3, §7.2; ADR-0006).
public enum WeightRecommendationEngine {
    public static let recommendationOverrideFieldKey = OverrideFieldKey.weightRecommendation.rawValue

    private struct NormalizedAnchor {
        let anchor: WeightAnchor
        let normalizedWeight: Mass
        let waterDelta: Mass
        let gasDelta: Mass
    }

    private struct AnchorSource {
        let configuration: EquipmentConfiguration
        let selection: WeightAnchorSelection
        let analysis: ComponentChangeAnalysis
        let isNearest: Bool
    }

    private struct BlockedCandidate {
        let configuration: EquipmentConfiguration
        let selection: WeightAnchorSelection
        let analysis: ComponentChangeAnalysis
    }

    public static func recommend(
        for configuration: EquipmentConfiguration,
        waterType: WaterType,
        targetGasState: TankGasState,
        checks: [WeightCheck],
        options: WeightingOptions = WeightingOptions()
    ) -> WeightRecommendationResult {
        let sourceResult = resolveAnchorSource(
            for: configuration,
            waterType: waterType,
            checks: checks,
            options: options
        )
        let source: AnchorSource
        switch sourceResult {
        case .source(let resolved):
            source = resolved
        case .blocked(let unknownComponents):
            return withheldResult(
                configuration: configuration,
                waterType: waterType,
                reason: .unknownComponentChange,
                prompts: prompts(for: .unknownComponentChange),
                anchors: [],
                basis: nil,
                options: options,
                unknownComponents: unknownComponents
            )
        case .none:
            var prompts = self.prompts(for: .noAnchor)
            if checks.contains(where: {
                $0.equipmentConfigurationID == configuration.id
                    && $0.waterType == waterType
                    && $0.provenance == .legacyImported
                    && !$0.isConfirmed
            }) {
                prompts.append(.confirmLegacyWeightCheck)
            }
            return noAnchorResult(
                configuration: configuration,
                waterType: waterType,
                options: options,
                prompts: prompts
            )
        }

        let anchors = source.selection.anchors
        let analysis = source.analysis
        let basis = WeightRecommendationBasis(
            anchorCount: anchors.count,
            contributingAnchors: anchors,
            isNearestConfiguration: source.isNearest
        )

        var normalized: [NormalizedAnchor] = []
        for anchor in anchors {
            let waterResult = WeightingDeltas.waterTypeDelta(
                from: anchor.waterType,
                to: waterType,
                bodyMass: options.bodyMass,
                dryGearMass: options.dryGearMass,
                anchorWeight: anchor.effectiveWeight,
                displacedVolume: options.displacedVolume,
                brackishDensityKilogramsPerCubicMetre: options.brackishDensityKilogramsPerCubicMetre
            )
            if let reason = waterResult.withheldReason {
                return withheldResult(
                    configuration: configuration,
                    waterType: waterType,
                    reason: reason,
                    prompts: prompts(for: reason),
                    anchors: anchors,
                    basis: basis,
                    options: options
                )
            }
            let waterDelta = waterResult.delta ?? Mass(grams: 0)
            let gasDelta = WeightingDeltas.gasStateDelta(
                gasMix: options.gasMix,
                anchorGasState: anchor.tankGasState,
                targetGasState: targetGasState,
                anchorCylinderSet: source.configuration.cylinderSet,
                targetCylinderSet: configuration.cylinderSet,
                reservePressure: options.reservePressure
            )
            let normalizedGrams =
                anchor.effectiveWeight.grams
                + analysis.totalDelta.grams
                + gasDelta.grams
                + waterDelta.grams
            normalized.append(
                NormalizedAnchor(
                    anchor: anchor,
                    normalizedWeight: Mass(grams: normalizedGrams),
                    waterDelta: waterDelta,
                    gasDelta: gasDelta
                )
            )
        }

        let weights = normalized.map(\.normalizedWeight)
        let median = WeightMath.median(of: weights) ?? Mass(grams: 0)
        let representative = normalized[(normalized.count - 1) / 2]
        let sourceWaterType = anchorWaterType(anchors)

        var deltas: [WeightDelta] = []
        for componentDelta in analysis.deltas {
            deltas.append(
                WeightDelta(
                    kind: componentDelta.source == .userOffset ? .userOffset : .componentChange,
                    label: componentDelta.label,
                    mass: componentDelta.mass
                )
            )
        }
        if sourceWaterType != waterType {
            deltas.append(
                WeightDelta(
                    kind: .waterType,
                    label: "Water type: \(sourceWaterType.rawValue) → \(waterType.rawValue)",
                    mass: representative.waterDelta
                )
            )
        }
        if representative.gasDelta != Mass(grams: 0)
            || anchors.contains(where: { $0.tankGasState != targetGasState })
        {
            deltas.append(
                WeightDelta(
                    kind: .gasState,
                    label:
                        "Gas state: \(gasStateLabel(representative.anchor.tankGasState)) → \(gasStateLabel(targetGasState))",
                    mass: representative.gasDelta
                )
            )
        }

        var warnings: [WeightRecommendationWarning] = []
        if sourceWaterType != waterType {
            warnings.append(.extrapolatingWaterType)
        }
        if !analysis.changedComponents.isEmpty {
            warnings.append(.extrapolatingGear)
        }
        if anchors.contains(where: { $0.tankGasState != targetGasState }) {
            warnings.append(.extrapolatingGasState)
        }
        if source.isNearest {
            warnings.append(.nearestConfigurationEstimate)
        }

        let spread = Mass(grams: (weights.map(\.grams).max() ?? 0) - (weights.map(\.grams).min() ?? 0))
        let disagreement: WeightAnchorDisagreement?
        if WeightRounding.exceedsOneIncrement(spread: spread, unitSystem: options.displayUnitSystem) {
            disagreement = WeightAnchorDisagreement(
                spread: spread,
                unitSystem: options.displayUnitSystem,
                choices: weights.sorted { $0.grams < $1.grams },
                message:
                    "Contributing anchors disagree beyond one \(options.displayUnitSystem.rawValue) rounding increment"
            )
        } else {
            disagreement = nil
        }

        let recommendationOverride = latestRecommendationOverride(
            for: configuration.id,
            in: options.overrides
        )
        let finalWeight = recommendationOverride ?? median
        let recommendation = WeightRecommendation(
            equipmentConfigurationID: configuration.id,
            waterType: waterType,
            status: .available,
            recommendedWeight: finalWeight,
            anchorCheckIDs: anchors.map(\.checkID),
            isLowConfidence: source.isNearest,
            withheldReason: nil,
            deltas: deltas
        )
        return WeightRecommendationResult(
            recommendation: recommendation,
            lookupState: source.isNearest ? .lowConfidence : .numeric,
            basis: basis,
            contributingAnchors: anchors,
            normalizedAnchorWeights: weights,
            disagreement: disagreement,
            warnings: warnings,
            prompts: [],
            unknownComponents: [],
            appliedRecommendationOverride: recommendationOverride,
            unoverriddenWeight: recommendationOverride == nil ? nil : median,
            displayUnitSystem: options.displayUnitSystem
        )
    }

    // MARK: - Anchor source resolution

    private enum SourceResolution {
        case source(AnchorSource)
        case blocked([WeightingComponentKey])
        case none
    }

    private static func resolveAnchorSource(
        for configuration: EquipmentConfiguration,
        waterType: WaterType,
        checks: [WeightCheck],
        options: WeightingOptions
    ) -> SourceResolution {
        let exact = selectForConfiguration(
            from: checks,
            configurationID: configuration.id,
            targetWaterType: waterType,
            overrides: options.overrides
        )
        if !exact.anchors.isEmpty {
            return .source(
                AnchorSource(
                    configuration: configuration,
                    selection: exact,
                    analysis: ComponentChangeAnalysis(deltas: [], changedComponents: [], unknownComponents: []),
                    isNearest: false
                )
            )
        }

        let configurationIDs = Set(checks.map(\.equipmentConfigurationID))
            .subtracting([configuration.id])
        var configurationsByID: [UUID: EquipmentConfiguration] = [:]
        for candidate in options.configurations {
            configurationsByID[candidate.id] = candidate
        }

        var compatible: [AnchorSource] = []
        var blocked: [BlockedCandidate] = []

        for configID in configurationIDs.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let candidateConfig = configurationsByID[configID] else { continue }
            let selection = selectForConfiguration(
                from: checks,
                configurationID: candidateConfig.id,
                targetWaterType: waterType,
                overrides: options.overrides
            )
            guard !selection.anchors.isEmpty else { continue }
            let analysis = ComponentChangeAnalyzer.analyze(
                from: candidateConfig,
                to: configuration,
                offsets: options.componentOffsets
            )
            if analysis.isWithheld {
                blocked.append(
                    BlockedCandidate(configuration: candidateConfig, selection: selection, analysis: analysis)
                )
            } else {
                compatible.append(
                    AnchorSource(
                        configuration: candidateConfig,
                        selection: selection,
                        analysis: analysis,
                        isNearest: true
                    )
                )
            }
        }

        if !compatible.isEmpty {
            let sorted = compatible.sorted { lhs, rhs in
                let leftChanges = lhs.analysis.changedComponents.count
                let rightChanges = rhs.analysis.changedComponents.count
                if leftChanges != rightChanges {
                    return leftChanges < rightChanges
                }
                let leftDate = lhs.selection.anchors.map(\.checkedAt).max() ?? .distantPast
                let rightDate = rhs.selection.anchors.map(\.checkedAt).max() ?? .distantPast
                if leftDate != rightDate {
                    return leftDate > rightDate
                }
                return lhs.configuration.id.uuidString < rhs.configuration.id.uuidString
            }
            if let best = sorted.first {
                return .source(best)
            }
        }

        if !blocked.isEmpty {
            let sorted = blocked.sorted { lhs, rhs in
                let leftDate = lhs.selection.anchors.map(\.checkedAt).max() ?? .distantPast
                let rightDate = rhs.selection.anchors.map(\.checkedAt).max() ?? .distantPast
                if leftDate != rightDate {
                    return leftDate > rightDate
                }
                return lhs.configuration.id.uuidString < rhs.configuration.id.uuidString
            }
            if let chosen = sorted.first {
                return .blocked(chosen.analysis.unknownComponents)
            }
        }

        return .none
    }

    private static func selectForConfiguration(
        from checks: [WeightCheck],
        configurationID: UUID,
        targetWaterType: WaterType,
        overrides: [Override]
    ) -> WeightAnchorSelection {
        let targetSelection = WeightAnchorSelector.select(
            from: checks,
            configurationID: configurationID,
            waterType: targetWaterType,
            overrides: overrides
        )
        if !targetSelection.anchors.isEmpty {
            return targetSelection
        }
        var candidates: [(waterType: WaterType, selection: WeightAnchorSelection)] = []
        for waterType in WaterType.allCases where waterType != targetWaterType {
            let selection = WeightAnchorSelector.select(
                from: checks,
                configurationID: configurationID,
                waterType: waterType,
                overrides: overrides
            )
            if !selection.anchors.isEmpty {
                candidates.append((waterType, selection))
            }
        }
        return candidates.sorted { lhs, rhs in
            let leftDate = lhs.selection.anchors.map(\.checkedAt).max() ?? .distantPast
            let rightDate = rhs.selection.anchors.map(\.checkedAt).max() ?? .distantPast
            if leftDate != rightDate {
                return leftDate > rightDate
            }
            return lhs.waterType.rawValue < rhs.waterType.rawValue
        }.first?.selection ?? targetSelection
    }

    private static func anchorWaterType(_ anchors: [WeightAnchor]) -> WaterType {
        anchors.first?.waterType ?? .fresh
    }

    private static func latestRecommendationOverride(
        for configurationID: UUID,
        in overrides: [Override]
    ) -> Mass? {
        let matching =
            overrides
            .filter {
                $0.targetID == configurationID
                    && $0.fieldKey == recommendationOverrideFieldKey
            }
            .sorted { lhs, rhs in
                if lhs.recordedAt != rhs.recordedAt {
                    return lhs.recordedAt < rhs.recordedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        for override in matching.reversed() {
            if case .mass(let mass) = override.value {
                return mass
            }
        }
        return nil
    }

    private static func prompts(for reason: WeightRecommendationWithheldReason) -> [WeightRecommendationPrompt] {
        switch reason {
        case .missingBodyMass:
            return [.addDiverBodyMass, .logTargetWaterTypeCheck]
        case .unknownWaterDensity:
            return [.provideBrackishDensity, .logTargetWaterTypeCheck]
        case .unknownComponentChange:
            return [.logNewWeightCheck, .provideComponentOffset]
        case .noAnchor:
            return [.logNewWeightCheck]
        }
    }

    private static func gasStateLabel(_ state: TankGasState) -> String {
        switch state {
        case .full:
            return "full"
        case .reserve:
            return "reserve"
        case .empty:
            return "empty"
        case .pressure(let pressure):
            let bars = UnitConversion.value(of: pressure, in: .bar)
            return "\(bars) bar"
        }
    }

    private static func withheldResult(
        configuration: EquipmentConfiguration,
        waterType: WaterType,
        reason: WeightRecommendationWithheldReason,
        prompts: [WeightRecommendationPrompt],
        anchors: [WeightAnchor],
        basis: WeightRecommendationBasis?,
        options: WeightingOptions,
        unknownComponents: [WeightingComponentKey] = []
    ) -> WeightRecommendationResult {
        let recommendation = WeightRecommendation(
            equipmentConfigurationID: configuration.id,
            waterType: waterType,
            status: .withheld,
            recommendedWeight: nil,
            anchorCheckIDs: anchors.map(\.checkID),
            isLowConfidence: false,
            withheldReason: reason,
            deltas: []
        )
        return WeightRecommendationResult(
            recommendation: recommendation,
            lookupState: .withheld,
            basis: basis,
            contributingAnchors: anchors,
            normalizedAnchorWeights: [],
            disagreement: nil,
            warnings: [],
            prompts: prompts,
            unknownComponents: unknownComponents,
            appliedRecommendationOverride: nil,
            unoverriddenWeight: nil,
            displayUnitSystem: options.displayUnitSystem
        )
    }

    private static func noAnchorResult(
        configuration: EquipmentConfiguration,
        waterType: WaterType,
        options: WeightingOptions,
        prompts: [WeightRecommendationPrompt] = [.logNewWeightCheck]
    ) -> WeightRecommendationResult {
        let recommendation = WeightRecommendation(
            equipmentConfigurationID: configuration.id,
            waterType: waterType,
            status: .noAnchor,
            recommendedWeight: nil,
            anchorCheckIDs: [],
            isLowConfidence: false,
            withheldReason: .noAnchor,
            deltas: []
        )
        return WeightRecommendationResult(
            recommendation: recommendation,
            lookupState: .noAnchor,
            basis: nil,
            contributingAnchors: [],
            normalizedAnchorWeights: [],
            disagreement: nil,
            warnings: [],
            prompts: prompts,
            unknownComponents: [],
            appliedRecommendationOverride: nil,
            unoverriddenWeight: nil,
            displayUnitSystem: options.displayUnitSystem
        )
    }
}
