import Foundation
import Testing
import GoodDiveDomain

private let recDate = Date(timeIntervalSince1970: 1_800_000_000)
private let recConfigID = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!

private func recCylinderSet() -> CylinderSet {
    CylinderSet(
        label: "Catalina S80",
        cylinder: Cylinder(
            name: "Catalina S80",
            waterCapacity: Volume(millilitres: 11_100),
            ratedPressure: Pressure(millibars: 207_000),
            preset: .al80
        ),
        count: .single,
        valveConfiguration: ValveConfiguration(connection: .din)
    )
}

private func recConfig(
    id: UUID = recConfigID,
    name: String = "Single AL80 + wetsuit",
    cylinderSet: CylinderSet? = recCylinderSet(),
    accessories: [Accessory] = []
) -> EquipmentConfiguration {
    EquipmentConfiguration(
        id: id,
        createdAt: recDate,
        name: name,
        cylinderSet: cylinderSet,
        exposureSuit: ExposureSuit(kind: .wetsuit, thicknessMillimetres: 5),
        rig: Rig(name: "Plate and wing", backplateMaterial: .stainlessSteel, wing: "Eclipse 30"),
        accessories: accessories
    )
}

private func recCheck(
    id: UInt32,
    offsetSeconds: TimeInterval,
    weightGrams: Int64,
    configID: UUID = recConfigID,
    waterType: WaterType = .salt,
    gasState: TankGasState = .reserve,
    outcome: WeightCheckOutcome = .neutral(
        stopDepth: Depth(millimetres: 3_000), reserveGas: Pressure(millibars: 34_474))
) -> WeightCheck {
    WeightCheck(
        id: UUID(uuidString: String(format: "BBBBBBBB-0000-0000-0000-%012X", id))!,
        createdAt: recDate.addingTimeInterval(offsetSeconds),
        dateTime: recDate.addingTimeInterval(offsetSeconds),
        equipmentConfigurationID: configID,
        waterType: waterType,
        totalWeight: Mass(grams: weightGrams),
        distribution: WeightDistribution(
            ditchable: Mass(grams: weightGrams),
            backplate: Mass(grams: 0),
            trimPockets: Mass(grams: 0)
        ),
        tankGasState: gasState,
        outcome: outcome
    )
}

@Suite("Weighting recommendation engine")
struct RecommendationEngineTests {
    @Test("median of the most recent 3 exact-config anchors yields a numeric recommendation with basis")
    func numericRecommendationWithBasis() {
        let config = recConfig()
        let checks = [
            recCheck(id: 1, offsetSeconds: 10, weightGrams: 12_000),
            recCheck(id: 2, offsetSeconds: 20, weightGrams: 14_000),
            recCheck(id: 3, offsetSeconds: 30, weightGrams: 14_000),
            recCheck(id: 4, offsetSeconds: 40, weightGrams: 14_500),
            recCheck(id: 5, offsetSeconds: 50, weightGrams: 18_000, waterType: .fresh),
            recCheck(id: 6, offsetSeconds: 60, weightGrams: 20_000, outcome: .overweighted(amount: Mass(grams: 2_000))),
        ]
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: checks
        )
        #expect(result.recommendation.status == .available)
        #expect(result.recommendation.recommendedWeight == Mass(grams: 14_000))
        #expect(result.recommendation.anchorCheckIDs.count == 3)
        #expect(result.recommendation.isLowConfidence == false)
        #expect(result.recommendation.withheldReason == nil)
        #expect(result.lookupState == .numeric)
        #expect(result.basis?.anchorCount == 3)
        #expect(result.basis?.summary == "based on 3 checks")
        #expect(result.basis?.isNearestConfiguration == false)
        #expect(result.contributingAnchors.count == 3)
        #expect(result.contributingAnchors.map(\.originalWeight.grams) == [14_500, 14_000, 14_000])
        #expect(result.normalizedAnchorWeights.map(\.grams) == [14_500, 14_000, 14_000])
        #expect(result.disagreement == nil)
        #expect(result.warnings.isEmpty)
        #expect(result.prompts.isEmpty)
        #expect(result.recommendation.deltas.isEmpty)
        #expect(result.displayRecommendedWeight(in: .metric) == Decimal(14))

        let single = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [recCheck(id: 10, offsetSeconds: 10, weightGrams: 14_000)]
        )
        #expect(single.basis?.summary == "based on 1 check")
        #expect(single.lookupState == .numeric)
    }

    @Test("zero anchors yields no numeric recommendation and no generic chart")
    func zeroAnchorsNoNumber() {
        let config = recConfig()
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [
                recCheck(
                    id: 1, offsetSeconds: 10, weightGrams: 16_000, outcome: .overweighted(amount: Mass(grams: 2_000))),
                recCheck(
                    id: 2, offsetSeconds: 20, weightGrams: 13_000, outcome: .underweighted(amount: Mass(grams: 1_000))),
            ]
        )
        #expect(result.recommendation.status == .noAnchor)
        #expect(result.recommendation.recommendedWeight == nil)
        #expect(result.recommendation.withheldReason == .noAnchor)
        #expect(result.recommendation.anchorCheckIDs.isEmpty)
        #expect(result.lookupState == .noAnchor)
        #expect(result.basis == nil)
        #expect(result.contributingAnchors.isEmpty)
        #expect(result.disagreement == nil)
        #expect(result.prompts == [.logNewWeightCheck])
        #expect(result.displayRecommendedWeight(in: .metric) == nil)
    }

    @Test("gas-state delta normalizes each anchor to the target tank state and warns")
    func gasStateDelta() {
        let config = recConfig()
        let fullCheck = recCheck(id: 1, offsetSeconds: 10, weightGrams: 12_000, gasState: .full)
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [fullCheck]
        )
        #expect(result.recommendation.status == .available)
        #expect(result.recommendation.recommendedWeight == Mass(grams: 14_346))
        #expect(result.recommendation.deltas.count == 1)
        #expect(result.recommendation.deltas.first?.kind == .gasState)
        #expect(result.recommendation.deltas.first?.mass == Mass(grams: 2_346))
        #expect(result.warnings == [.extrapolatingGasState])
        #expect(result.lookupState == .numeric)
        #expect(result.normalizedAnchorWeights == [Mass(grams: 14_346)])

        // Mixed gas states normalize to the same target value without a false disagreement.
        let reserveCheck = recCheck(id: 2, offsetSeconds: 20, weightGrams: 14_346, gasState: .reserve)
        let mixed = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [fullCheck, reserveCheck]
        )
        #expect(mixed.recommendation.recommendedWeight == Mass(grams: 14_346))
        #expect(mixed.disagreement == nil)
        #expect(mixed.warnings == [.extrapolatingGasState])
        #expect(mixed.normalizedAnchorWeights == [Mass(grams: 14_346), Mass(grams: 14_346)])

        // Same gas state produces no gas row and no gas warning.
        let sameState = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [reserveCheck]
        )
        #expect(sameState.recommendation.deltas.isEmpty)
        #expect(sameState.warnings.isEmpty)
    }

    @Test("cross-water-type adjustment uses body mass, gear mass and the lead correction")
    func crossWaterTypeDelta() {
        let config = recConfig()
        let check = recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000, waterType: .fresh)
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [check],
            options: WeightingOptions(
                displayUnitSystem: .metric,
                bodyMass: Mass(grams: 75_000),
                dryGearMass: Mass(grams: 20_000)
            )
        )
        #expect(result.recommendation.status == .available)
        #expect(result.recommendation.recommendedWeight == Mass(grams: 17_596))
        #expect(result.recommendation.deltas.count == 1)
        #expect(result.recommendation.deltas.first?.kind == .waterType)
        #expect(result.recommendation.deltas.first?.mass == Mass(grams: 3_596))
        #expect(result.warnings == [.extrapolatingWaterType])
        #expect(result.lookupState == .numeric)
    }

    @Test("missing body mass withholds a cross-water recommendation and prompts body mass or a target check")
    func missingBodyMassWithholds() {
        let config = recConfig()
        let check = recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000, waterType: .fresh)
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [check],
            options: WeightingOptions(bodyMass: nil, dryGearMass: Mass(grams: 20_000))
        )
        #expect(result.recommendation.status == .withheld)
        #expect(result.recommendation.recommendedWeight == nil)
        #expect(result.recommendation.withheldReason == .missingBodyMass)
        #expect(result.lookupState == .withheld)
        #expect(result.prompts.contains(.addDiverBodyMass))
        #expect(result.prompts.contains(.logTargetWaterTypeCheck))
        #expect(result.displayRecommendedWeight(in: .metric) == nil)
        #expect(result.roundedRecommendedWeight(in: .metric) == nil)
        #expect(result.basis?.anchorCount == 1)
        #expect(result.contributingAnchors.count == 1)
    }

    @Test("brackish density gap withholds cross-water delta unless a documented value is supplied")
    func brackishHandling() {
        let config = recConfig()
        let freshCheck = recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000, waterType: .fresh)
        let withheld = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .brackish,
            targetGasState: .reserve,
            checks: [freshCheck],
            options: WeightingOptions(displacedVolume: Volume(millilitres: 100_000))
        )
        #expect(withheld.recommendation.status == .withheld)
        #expect(withheld.recommendation.withheldReason == .unknownWaterDensity)
        #expect(withheld.lookupState == .withheld)
        #expect(withheld.prompts.contains(.provideBrackishDensity))
        #expect(withheld.prompts.contains(.logTargetWaterTypeCheck))

        let documented = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .brackish,
            targetGasState: .reserve,
            checks: [freshCheck],
            options: WeightingOptions(
                displacedVolume: Volume(millilitres: 100_000),
                brackishDensityKilogramsPerCubicMetre: 1_004
            )
        )
        #expect(documented.recommendation.status == .available)
        #expect(documented.recommendation.recommendedWeight == Mass(grams: 14_439))
        #expect(documented.recommendation.deltas.first?.mass == Mass(grams: 439))
        #expect(documented.warnings == [.extrapolatingWaterType])

        // Exact brackish anchors need no water delta and work without a density.
        let brackishCheck = recCheck(id: 2, offsetSeconds: 20, weightGrams: 14_500, waterType: .brackish)
        let exactBrackish = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .brackish,
            targetGasState: .reserve,
            checks: [brackishCheck]
        )
        #expect(exactBrackish.recommendation.status == .available)
        #expect(exactBrackish.recommendation.recommendedWeight == Mass(grams: 14_500))
        #expect(exactBrackish.recommendation.deltas.isEmpty)
        #expect(exactBrackish.warnings.isEmpty)
    }

    @Test("nearest configuration applies known cylinder delta and is clearly low-confidence")
    func nearestConfigurationKnownCylinder() {
        let source = recConfig()
        let hp100 = CylinderSet(
            label: "PST E7-100",
            cylinder: Cylinder(
                name: "PST E7-100",
                waterCapacity: Volume(millilitres: 12_730),
                ratedPressure: Pressure(millibars: 237_000),
                preset: .hp100
            ),
            count: .single,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
        let target = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000002")!,
            name: "Single HP100 + wetsuit",
            cylinderSet: hp100
        )
        let checks = [recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000)]
        let result = WeightRecommendationEngine.recommend(
            for: target,
            waterType: .salt,
            targetGasState: .reserve,
            checks: checks,
            options: WeightingOptions(configurations: [source])
        )
        #expect(result.recommendation.status == .available)
        #expect(result.recommendation.recommendedWeight == Mass(grams: 11_481))
        #expect(result.recommendation.isLowConfidence)
        #expect(result.lookupState == .lowConfidence)
        #expect(result.basis?.isNearestConfiguration == true)
        #expect(result.warnings == [.extrapolatingGear, .nearestConfigurationEstimate])
        #expect(result.recommendation.deltas.contains { $0.kind == .componentChange && $0.mass == Mass(grams: -2_450) })
        #expect(result.recommendation.deltas.contains { $0.kind == .gasState && $0.mass == Mass(grams: -69) })
    }

    @Test("nearest configuration adds a manufacturer light delta; unknown camera withholds unless offset")
    func nearestConfigurationAccessoryAndUnknown() {
        let source = recConfig()
        let targetID = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000003")!
        let light = Accessory(name: "Halcyon Explorer 9", category: .canisterLight)
        let targetWithLight = recConfig(
            id: targetID,
            name: "Single AL80 + wetsuit + light",
            accessories: [light]
        )
        let checks = [recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000)]
        let withLight = WeightRecommendationEngine.recommend(
            for: targetWithLight,
            waterType: .salt,
            targetGasState: .reserve,
            checks: checks,
            options: WeightingOptions(configurations: [source])
        )
        #expect(withLight.recommendation.recommendedWeight == Mass(grams: 12_700))
        #expect(withLight.lookupState == .lowConfidence)
        #expect(withLight.warnings == [.extrapolatingGear, .nearestConfigurationEstimate])
        #expect(withLight.recommendation.deltas.first?.kind == .componentChange)
        #expect(withLight.recommendation.deltas.first?.mass == Mass(grams: -1_300))

        let camera = Accessory(name: "Nauticam NA-A7CII", category: .camera)
        let targetWithCamera = recConfig(
            id: targetID,
            name: "Single AL80 + wetsuit + camera",
            accessories: [camera]
        )
        let withheld = WeightRecommendationEngine.recommend(
            for: targetWithCamera,
            waterType: .salt,
            targetGasState: .reserve,
            checks: checks,
            options: WeightingOptions(configurations: [source])
        )
        #expect(withheld.recommendation.status == .withheld)
        #expect(withheld.recommendation.recommendedWeight == nil)
        #expect(withheld.recommendation.withheldReason == .unknownComponentChange)
        #expect(withheld.lookupState == .withheld)
        #expect(withheld.unknownComponents == [.camera])
        #expect(withheld.prompts == [.logNewWeightCheck, .provideComponentOffset])
        #expect(withheld.basis == nil)
        #expect(withheld.contributingAnchors.isEmpty)

        let offset = WeightRecommendationEngine.recommend(
            for: targetWithCamera,
            waterType: .salt,
            targetGasState: .reserve,
            checks: checks,
            options: WeightingOptions(
                componentOffsets: [.camera: Mass(grams: -300)],
                configurations: [source]
            )
        )
        #expect(offset.recommendation.status == .available)
        #expect(offset.recommendation.recommendedWeight == Mass(grams: 13_700))
        #expect(offset.lookupState == .lowConfidence)
        #expect(offset.recommendation.deltas.first?.kind == .userOffset)
        #expect(offset.recommendation.deltas.first?.mass == Mass(grams: -300))
        #expect(offset.unknownComponents.isEmpty)
    }

    @Test("changing an unknown exposure suit withholds even when a nearest configuration exists")
    func nearestConfigurationUnknownSuitWithholds() {
        let source = recConfig()
        var target = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000004")!,
            name: "Single AL80 + 7 mm wetsuit"
        )
        target.exposureSuit = ExposureSuit(kind: .wetsuit, thicknessMillimetres: 7)
        let result = WeightRecommendationEngine.recommend(
            for: target,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000)],
            options: WeightingOptions(configurations: [source])
        )
        #expect(result.recommendation.status == .withheld)
        #expect(result.recommendation.withheldReason == .unknownComponentChange)
        #expect(result.unknownComponents.contains(.exposureSuit))
        #expect(result.prompts == [.logNewWeightCheck, .provideComponentOffset])
    }

    @Test("duplicate equivalent configuration is a low-confidence nearest estimate")
    func equivalentDuplicateConfiguration() {
        let source = recConfig()
        let duplicate = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000005")!,
            name: "Same gear, renamed"
        )
        let result = WeightRecommendationEngine.recommend(
            for: duplicate,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000)],
            options: WeightingOptions(configurations: [source])
        )
        #expect(result.recommendation.status == .available)
        #expect(result.recommendation.recommendedWeight == Mass(grams: 14_000))
        #expect(result.lookupState == .lowConfidence)
        #expect(result.basis?.isNearestConfiguration == true)
        #expect(result.warnings == [.nearestConfigurationEstimate])
        #expect(result.recommendation.deltas.isEmpty)
    }

    @Test("nearest candidate picks fewest known changes before recency")
    func nearestCandidatePriority() {
        let base = recConfig()
        let light = Accessory(name: "Halcyon Explorer 9", category: .canisterLight)
        let changedLight = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000010")!,
            name: "With light",
            accessories: [light]
        )
        let identical = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000011")!,
            name: "Identical copy"
        )
        let target = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000012")!,
            name: "Target"
        )
        // The identical configuration has older anchors but needs zero component changes.
        let checks = [
            recCheck(id: 1, offsetSeconds: 10, weightGrams: 15_000, configID: identical.id),
            recCheck(id: 2, offsetSeconds: 100, weightGrams: 13_000, configID: changedLight.id),
            recCheck(id: 3, offsetSeconds: 110, weightGrams: 13_000, configID: changedLight.id),
        ]
        let result = WeightRecommendationEngine.recommend(
            for: target,
            waterType: .salt,
            targetGasState: .reserve,
            checks: checks,
            options: WeightingOptions(configurations: [base, changedLight, identical])
        )
        #expect(result.recommendation.recommendedWeight == Mass(grams: 15_000))
        #expect(result.basis?.contributingAnchors.first?.equipmentConfigurationID == identical.id)
        #expect(result.recommendation.deltas.isEmpty)
    }

    @Test("disagreement beyond one rounding increment is surfaced as choices in the active unit system")
    func disagreementSurfacing() {
        let config = recConfig()
        let wide = [
            recCheck(id: 1, offsetSeconds: 10, weightGrams: 13_000),
            recCheck(id: 2, offsetSeconds: 20, weightGrams: 14_000),
            recCheck(id: 3, offsetSeconds: 30, weightGrams: 15_000),
        ]
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: wide
        )
        #expect(result.recommendation.recommendedWeight == Mass(grams: 14_000))
        #expect(result.lookupState == .numeric)
        #expect(result.disagreement?.spread == Mass(grams: 2_000))
        #expect(
            result.disagreement?.choices == [
                Mass(grams: 13_000),
                Mass(grams: 14_000),
                Mass(grams: 15_000),
            ])
        #expect(result.disagreement?.unitSystem == .metric)
        #expect(result.disagreement?.message.isEmpty == false)

        // Exactly one metric increment (500 g) is not beyond the threshold.
        let boundary = [
            recCheck(id: 4, offsetSeconds: 10, weightGrams: 14_000),
            recCheck(id: 5, offsetSeconds: 20, weightGrams: 14_000),
            recCheck(id: 6, offsetSeconds: 30, weightGrams: 14_500),
        ]
        let atBoundary = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: boundary
        )
        #expect(atBoundary.disagreement == nil)

        // The same 500 g spread exceeds one 1 lb increment in imperial display.
        let imperial = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: boundary,
            options: WeightingOptions(displayUnitSystem: .imperial)
        )
        #expect(imperial.disagreement?.spread == Mass(grams: 500))
        #expect(imperial.disagreement?.unitSystem == .imperial)
    }

    @Test("recommendation Override takes precedence while the original computed value is preserved")
    func recommendationOverride() {
        let config = recConfig()
        let checks = [recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000)]
        let unrelated = Override(
            targetID: UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000001")!,
            fieldKey: WeightRecommendationEngine.recommendationOverrideFieldKey,
            value: .mass(Mass(grams: 16_000)),
            recordedAt: recDate
        )
        let wrongType = Override(
            targetID: config.id,
            fieldKey: WeightRecommendationEngine.recommendationOverrideFieldKey,
            value: .number(Decimal(15)),
            recordedAt: recDate.addingTimeInterval(3)
        )
        let early = Override(
            targetID: config.id,
            fieldKey: WeightRecommendationEngine.recommendationOverrideFieldKey,
            value: .mass(Mass(grams: 15_000)),
            recordedAt: recDate.addingTimeInterval(1)
        )
        let late = Override(
            targetID: config.id,
            fieldKey: WeightRecommendationEngine.recommendationOverrideFieldKey,
            value: .mass(Mass(grams: 15_500)),
            recordedAt: recDate.addingTimeInterval(2)
        )
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: checks,
            options: WeightingOptions(overrides: [unrelated, wrongType, early, late])
        )
        #expect(result.recommendation.status == .available)
        #expect(result.recommendation.recommendedWeight == Mass(grams: 15_500))
        #expect(result.appliedRecommendationOverride == Mass(grams: 15_500))
        #expect(result.unoverriddenWeight == Mass(grams: 14_000))
        #expect(result.lookupState == .numeric)
        #expect(checks[0].totalWeight == Mass(grams: 14_000))
    }

    @Test("check-level Override feeds the recommendation while keeping the original check")
    func checkOverrideFeedsRecommendation() {
        let config = recConfig()
        let check = recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000)
        let override = Override(
            targetID: check.id,
            fieldKey: WeightAnchorSelector.totalWeightOverrideFieldKey,
            value: .mass(Mass(grams: 13_500)),
            recordedAt: recDate
        )
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [check],
            options: WeightingOptions(overrides: [override])
        )
        #expect(result.recommendation.recommendedWeight == Mass(grams: 13_500))
        #expect(result.contributingAnchors.first?.originalWeight == Mass(grams: 14_000))
        #expect(result.contributingAnchors.first?.effectiveWeight == Mass(grams: 13_500))
        #expect(result.contributingAnchors.first?.appliedOverride == true)
    }

    @Test("unconfirmed legacy imported weight is never an anchor and prompts confirmation")
    func legacyImportedNeverAnchor() {
        let config = recConfig()
        var legacy = recCheck(id: 1, offsetSeconds: 10, weightGrams: 13_500)
        legacy.provenance = .legacyImported
        legacy.isConfirmed = false
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [legacy]
        )
        #expect(result.recommendation.status == .noAnchor)
        #expect(result.recommendation.recommendedWeight == nil)
        #expect(result.prompts.contains(.logNewWeightCheck))
        #expect(result.prompts.contains(.confirmLegacyWeightCheck))
    }

    @Test("pressure and empty gas states label gas deltas and combine with gear and water warnings")
    func pressureGasStateAndCombinedWarnings() {
        let source = recConfig()
        let light = Accessory(name: "Halcyon Explorer 9", category: .canisterLight)
        let target = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000020")!,
            name: "Nearest with light",
            accessories: [light]
        )
        let pressureCheck = recCheck(
            id: 1,
            offsetSeconds: 10,
            weightGrams: 14_000,
            waterType: .fresh,
            gasState: .pressure(Pressure(millibars: 100_000))
        )
        let result = WeightRecommendationEngine.recommend(
            for: target,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [pressureCheck],
            options: WeightingOptions(
                bodyMass: Mass(grams: 75_000),
                configurations: [source]
            )
        )
        // Gear + water + gas state + nearest, in deterministic order.
        #expect(
            result.warnings == [
                .extrapolatingWaterType,
                .extrapolatingGear,
                .extrapolatingGasState,
                .nearestConfigurationEstimate,
            ])
        #expect(result.recommendation.deltas.map(\.kind) == [.componentChange, .waterType, .gasState])
        #expect(result.recommendation.deltas.last?.label.contains("bar") == true)
        #expect(result.lookupState == .lowConfidence)

        let emptyCheck = recCheck(
            id: 2,
            offsetSeconds: 20,
            weightGrams: 14_000,
            gasState: .empty
        )
        let emptyResult = WeightRecommendationEngine.recommend(
            for: source,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [emptyCheck]
        )
        #expect(emptyResult.recommendation.deltas.first?.label.contains("empty") == true)
    }

    @Test("display rounding with unit switching does not drift the canonical recommendation")
    func roundingIntegration() {
        let config = recConfig()
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_300)]
        )
        #expect(result.recommendation.recommendedWeight == Mass(grams: 14_300))
        #expect(result.displayRecommendedWeight() == Decimal(string: "14.5"))
        #expect(result.displayRecommendedWeight(in: .imperial) == Decimal(32))
        #expect(result.roundedRecommendedWeight(in: .metric) == Mass(grams: 14_500))
        #expect(result.roundedRecommendedWeight(in: .imperial) == Mass(grams: 14_515))
        #expect(result.recommendation.recommendedWeight == Mass(grams: 14_300))
    }

    @Test("nearest compatible and blocked candidate comparisons use recency then configuration UUID")
    func nearestCandidateTieBreaks() {
        let target = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000030")!,
            name: "Target"
        )
        let oldCandidate = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000010")!,
            name: "Old copy"
        )
        let newerHighID = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000012")!,
            name: "Newer high id"
        )
        let newerLowID = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000011")!,
            name: "Newer low id"
        )
        let compatibleChecks = [
            recCheck(id: 1, offsetSeconds: 10, weightGrams: 13_000, configID: oldCandidate.id),
            recCheck(id: 2, offsetSeconds: 30, weightGrams: 14_000, configID: newerHighID.id),
            recCheck(id: 3, offsetSeconds: 30, weightGrams: 15_000, configID: newerLowID.id),
        ]
        let compatible = WeightRecommendationEngine.recommend(
            for: target,
            waterType: .salt,
            targetGasState: .reserve,
            checks: compatibleChecks,
            options: WeightingOptions(
                configurations: [oldCandidate, newerHighID, newerLowID]
            )
        )
        #expect(compatible.recommendation.recommendedWeight == Mass(grams: 15_000))
        #expect(compatible.contributingAnchors.first?.equipmentConfigurationID == newerLowID.id)
        #expect(compatible.warnings == [.nearestConfigurationEstimate])

        // Blocked candidates sort the same way; the chosen unknown list surfaces the most recent one.
        var blockedTarget = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000031")!,
            name: "Blocked target"
        )
        blockedTarget.exposureSuit = ExposureSuit(kind: .wetsuit, thicknessMillimetres: 7)
        blockedTarget.accessories = [Accessory(name: "Nauticam NA-A7CII", category: .camera)]
        let blockedOld = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000010")!,
            name: "Blocked old"
        )
        let blockedHigh = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000012")!,
            name: "Blocked high"
        )
        let blockedLow = recConfig(
            id: UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000011")!,
            name: "Blocked low"
        )
        let blockedChecks = [
            recCheck(id: 4, offsetSeconds: 10, weightGrams: 13_000, configID: blockedOld.id),
            recCheck(id: 5, offsetSeconds: 30, weightGrams: 14_000, configID: blockedHigh.id),
            recCheck(id: 6, offsetSeconds: 30, weightGrams: 15_000, configID: blockedLow.id),
        ]
        let blocked = WeightRecommendationEngine.recommend(
            for: blockedTarget,
            waterType: .salt,
            targetGasState: .reserve,
            checks: blockedChecks,
            options: WeightingOptions(
                configurations: [blockedOld, blockedHigh, blockedLow]
            )
        )
        #expect(blocked.recommendation.status == .withheld)
        #expect(blocked.recommendation.withheldReason == .unknownComponentChange)
        #expect(blocked.unknownComponents.contains(.exposureSuit))
        #expect(blocked.unknownComponents.contains(.camera))
    }

    @Test("water-type fallback picks the most recent source water, then water-type order")
    func waterFallbackSelection() {
        let targetID = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000040")!
        let target = recConfig(id: targetID, name: "Fallback target")
        let freshCheck = recCheck(
            id: 1,
            offsetSeconds: 10,
            weightGrams: 14_000,
            configID: targetID,
            waterType: .fresh
        )
        let saltCheck = recCheck(
            id: 2,
            offsetSeconds: 20,
            weightGrams: 15_000,
            configID: targetID,
            waterType: .salt
        )
        let recent = WeightRecommendationEngine.recommend(
            for: target,
            waterType: .en13319,
            targetGasState: .reserve,
            checks: [freshCheck, saltCheck],
            options: WeightingOptions(displacedVolume: Volume(millilitres: 100_000))
        )
        #expect(recent.recommendation.status == .available)
        #expect(recent.contributingAnchors.first?.waterType == .salt)
        #expect(recent.warnings.contains(.extrapolatingWaterType))
        #expect(recent.recommendation.deltas.first?.mass.grams ?? 0 < 0)

        let tieFresh = recCheck(
            id: 3,
            offsetSeconds: 30,
            weightGrams: 14_000,
            configID: targetID,
            waterType: .fresh
        )
        let tieSalt = recCheck(
            id: 4,
            offsetSeconds: 30,
            weightGrams: 15_000,
            configID: targetID,
            waterType: .salt
        )
        let tie = WeightRecommendationEngine.recommend(
            for: target,
            waterType: .en13319,
            targetGasState: .reserve,
            checks: [tieSalt, tieFresh],
            options: WeightingOptions(displacedVolume: Volume(millilitres: 100_000))
        )
        #expect(tie.contributingAnchors.first?.waterType == .fresh)
        #expect(tie.contributingAnchors.first?.originalWeight == Mass(grams: 14_000))
    }

    @Test("recommendation Override ties break by UUID")
    func recommendationOverrideTie() {
        let config = recConfig()
        let first = Override(
            id: UUID(uuidString: "80000000-0000-0000-0000-000000000001")!,
            targetID: config.id,
            fieldKey: WeightRecommendationEngine.recommendationOverrideFieldKey,
            value: .mass(Mass(grams: 16_000)),
            recordedAt: recDate
        )
        let second = Override(
            id: UUID(uuidString: "80000000-0000-0000-0000-000000000002")!,
            targetID: config.id,
            fieldKey: WeightRecommendationEngine.recommendationOverrideFieldKey,
            value: .mass(Mass(grams: 15_500)),
            recordedAt: recDate
        )
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [recCheck(id: 1, offsetSeconds: 10, weightGrams: 14_000)],
            options: WeightingOptions(overrides: [first, second])
        )
        #expect(result.recommendation.recommendedWeight == Mass(grams: 15_500))
        #expect(result.unoverriddenWeight == Mass(grams: 14_000))
    }
}
