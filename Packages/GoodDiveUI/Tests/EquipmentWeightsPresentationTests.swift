import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Equipment and weights presentation")
struct EquipmentWeightsPresentationTests {
    @Test("Numeric recommendation exposes basis, weight, contributing checks, deltas and distribution")
    func numericRecommendationMapping() {
        let configurationID = UUID()
        let anchorIDs = [UUID(), UUID(), UUID()]
        let weights = [Mass(grams: 13_500), Mass(grams: 14_000), Mass(grams: 14_500)]
        let anchors = zip(anchorIDs, weights).map { id, weight in
            WeightAnchor(
                checkID: id,
                equipmentConfigurationID: configurationID,
                waterType: .salt,
                originalWeight: weight,
                effectiveWeight: weight,
                checkedAt: Date(timeIntervalSince1970: 1_700_000_000),
                tankGasState: .reserve,
                isPinned: false,
                appliedOverride: false
            )
        }
        let checks = zip(anchorIDs, weights).map { id, weight in
            WeightCheck(
                id: id,
                createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                dateTime: Date(timeIntervalSince1970: 1_700_000_000),
                equipmentConfigurationID: configurationID,
                waterType: .salt,
                totalWeight: weight,
                distribution: WeightDistribution(
                    ditchable: Mass(grams: 4_000),
                    backplate: Mass(grams: 4_000),
                    trimPockets: Mass(grams: 6_000)
                ),
                tankGasState: .reserve,
                outcome: .neutral(stopDepth: nil, reserveGas: nil)
            )
        }
        let recommendation = WeightRecommendation(
            equipmentConfigurationID: configurationID,
            waterType: .salt,
            status: .available,
            recommendedWeight: Mass(grams: 14_000),
            anchorCheckIDs: anchorIDs,
            isLowConfidence: false,
            withheldReason: nil,
            deltas: [
                WeightDelta(
                    kind: .waterType,
                    label: "Water type: Fresh → Salt",
                    mass: Mass(grams: 2_000)
                ),
                WeightDelta(
                    kind: .gasState,
                    label: "Gas state: full → reserve",
                    mass: Mass(grams: -300)
                ),
            ]
        )
        let result = WeightRecommendationResult(
            recommendation: recommendation,
            lookupState: .numeric,
            basis: WeightRecommendationBasis(
                anchorCount: 3,
                contributingAnchors: anchors,
                isNearestConfiguration: false
            ),
            contributingAnchors: anchors,
            normalizedAnchorWeights: weights,
            disagreement: nil,
            warnings: [.extrapolatingWaterType, .extrapolatingGasState],
            prompts: [],
            unknownComponents: [],
            appliedRecommendationOverride: nil,
            unoverriddenWeight: nil,
            displayUnitSystem: .metric
        )

        let presentation = WeightRecommendationPresentation.make(result: result, checks: checks)

        #expect(presentation.lookupState == .numeric)
        #expect(presentation.headline == "14.0 kg")
        #expect(presentation.basisText == "based on 3 checks")
        #expect(presentation.isNumeric)
        #expect(
            presentation.contributingChecks.map(\.weightText) == [
                "13.5 kg", "14.0 kg", "14.5 kg",
            ])
        #expect(presentation.contributingChecks[0].detailText == "Salt · Reserve · 2023-11-14")
        #expect(
            presentation.deltaRows.map(\.label) == [
                "Water type: Fresh → Salt",
                "Gas state: full → reserve",
            ])
        #expect(presentation.deltaRows.map(\.valueText) == ["+2.0 kg", "−0.3 kg"])
        #expect(
            presentation.distributionSummary
                == "Ditchable 4.0 kg · Plate / P-weight 4.0 kg · Trim pockets 6.0 kg")
        #expect(
            presentation.warnings == [
                "Extrapolating across water types",
                "Extrapolating across gas states",
            ])
        #expect(presentation.disagreement == nil)
        #expect(presentation.prompts.isEmpty)
        #expect(WeightRecommendationPresentation.showsPrintOutput == false)
    }

    @Test("Withheld unknown component maps prompts and the unknown component")
    func withheldUnknownComponentMapping() {
        let configurationID = UUID()
        let result = makeResult(
            configurationID: configurationID,
            status: .withheld,
            weight: nil,
            lookupState: .withheld,
            withheldReason: .unknownComponentChange,
            prompts: [.logNewWeightCheck, .provideComponentOffset],
            unknownComponents: [.exposureSuit]
        )

        let presentation = WeightRecommendationPresentation.make(result: result, checks: [])

        #expect(presentation.lookupState == .withheld)
        #expect(presentation.statusTitle == "Withheld")
        #expect(presentation.headline == "Withheld")
        #expect(presentation.detail == "Unknown component change — log a new check or provide a component offset.")
        #expect(presentation.isNumeric == false)
        #expect(presentation.unknownComponentsText == "Exposure suit")
        #expect(
            presentation.prompts == [
                "Log a new weight check",
                "Provide a component offset",
            ])
    }

    @Test("Missing body mass and no-anchor states map prompts")
    func withheldMissingBodyMassAndNoAnchor() {
        let configurationID = UUID()
        let missingBodyMass = makeResult(
            configurationID: configurationID,
            status: .withheld,
            weight: nil,
            lookupState: .withheld,
            withheldReason: .missingBodyMass,
            prompts: [.addDiverBodyMass, .logTargetWaterTypeCheck]
        )
        let missingPresentation = WeightRecommendationPresentation.make(
            result: missingBodyMass,
            checks: []
        )
        #expect(missingPresentation.headline == "Withheld")
        #expect(
            missingPresentation.detail
                == "Missing diver body mass — add body mass or log a check in this water type.")
        #expect(
            missingPresentation.prompts == [
                "Add diver body mass in Settings",
                "Log a check in this water type",
            ])

        let noAnchor = makeResult(
            configurationID: configurationID,
            status: .noAnchor,
            weight: nil,
            lookupState: .noAnchor,
            withheldReason: .noAnchor,
            prompts: [.logNewWeightCheck]
        )
        let noAnchorPresentation = WeightRecommendationPresentation.make(
            result: noAnchor,
            checks: []
        )
        #expect(noAnchorPresentation.headline == "No anchor")
        #expect(noAnchorPresentation.statusTitle == "No anchor")
        #expect(
            noAnchorPresentation.detail
                == "No anchor check yet — log a check in this water type.")
        #expect(noAnchorPresentation.prompts == ["Log a new weight check"])
        #expect(noAnchorPresentation.isNumeric == false)
    }

    @Test("Low-confidence numeric recommendation is labelled and keeps its weight")
    func lowConfidenceMapping() {
        let configurationID = UUID()
        let result = makeResult(
            configurationID: configurationID,
            status: .available,
            weight: Mass(grams: 14_000),
            lookupState: .lowConfidence,
            warnings: [.nearestConfigurationEstimate]
        )

        let presentation = WeightRecommendationPresentation.make(result: result, checks: [])

        #expect(presentation.lookupState == .lowConfidence)
        #expect(presentation.statusTitle == "Low confidence")
        #expect(presentation.headline == "14.0 kg")
        #expect(presentation.detail == "Low confidence — nearest configuration estimate")
        #expect(presentation.warnings == ["Low confidence — nearest configuration estimate"])
        #expect(presentation.isNumeric)
    }

    @Test("Disagreement exposes formatted choices for selection or override")
    func disagreementMapping() {
        let configurationID = UUID()
        let choices = [Mass(grams: 13_500), Mass(grams: 14_000), Mass(grams: 14_500)]
        let disagreement = WeightAnchorDisagreement(
            spread: Mass(grams: 1_500),
            unitSystem: .metric,
            choices: choices,
            message: "Contributing anchors disagree beyond one metric rounding increment"
        )
        let result = makeResult(
            configurationID: configurationID,
            status: .available,
            weight: Mass(grams: 14_000),
            lookupState: .numeric,
            disagreement: disagreement
        )

        let presentation = WeightRecommendationPresentation.make(result: result, checks: [])

        #expect(
            presentation.disagreement?.message
                == "Contributing anchors disagree beyond one metric rounding increment")
        #expect(
            presentation.disagreement?.choices.map(\.weightText) == [
                "13.5 kg", "14.0 kg", "14.5 kg",
            ])
        #expect(presentation.disagreement?.choices.map(\.mass) == choices)
    }

    private func makeResult(
        configurationID: UUID,
        status: WeightRecommendationStatus,
        weight: Mass?,
        lookupState: PreDiveWeightLookupState,
        withheldReason: WeightRecommendationWithheldReason? = nil,
        disagreement: WeightAnchorDisagreement? = nil,
        warnings: [WeightRecommendationWarning] = [],
        prompts: [WeightRecommendationPrompt] = [],
        unknownComponents: [WeightingComponentKey] = []
    ) -> WeightRecommendationResult {
        let recommendation = WeightRecommendation(
            equipmentConfigurationID: configurationID,
            waterType: .salt,
            status: status,
            recommendedWeight: weight,
            anchorCheckIDs: [],
            isLowConfidence: lookupState == .lowConfidence,
            withheldReason: withheldReason,
            deltas: []
        )
        return WeightRecommendationResult(
            recommendation: recommendation,
            lookupState: lookupState,
            basis: weight == nil
                ? nil
                : WeightRecommendationBasis(
                    anchorCount: 3,
                    contributingAnchors: [],
                    isNearestConfiguration: lookupState == .lowConfidence
                ),
            contributingAnchors: [],
            normalizedAnchorWeights: [],
            disagreement: disagreement,
            warnings: warnings,
            prompts: prompts,
            unknownComponents: unknownComponents,
            appliedRecommendationOverride: nil,
            unoverriddenWeight: nil,
            displayUnitSystem: .metric
        )
    }

    @Test("Tank gas state pressure converts to the display unit system")
    func gasStatePressureHonoursDisplayUnits() {
        let pressure = Pressure(millibars: 100_000)
        #expect(WeightPresentationFormatting.gasState(.pressure(pressure), in: .metric) == "100 bar")
        #expect(WeightPresentationFormatting.gasState(.pressure(pressure), in: .imperial) == "1450 psi")
        #expect(WeightPresentationFormatting.waterType(.salt) == "Salt")
    }
}
