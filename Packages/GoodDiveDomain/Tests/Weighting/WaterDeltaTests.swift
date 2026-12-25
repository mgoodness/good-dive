import Foundation
import Testing
import GoodDiveDomain

@Suite("Weighting water-type deltas")
struct WaterDeltaTests {
    @Test("same water type has zero delta and needs no body mass")
    func sameWaterTypeIsZero() {
        let result = WeightingDeltas.waterTypeDelta(
            from: .salt,
            to: .salt,
            bodyMass: nil,
            dryGearMass: nil,
            anchorWeight: Mass(grams: 14_000)
        )
        #expect(result.delta == Mass(grams: 0))
        #expect(result.withheldReason == nil)
    }

    @Test("displaced volume times density difference with lead self-displacement correction")
    func displacedVolumeDelta() {
        let freshToSalt = WeightingDeltas.waterTypeDelta(
            from: .fresh,
            to: .salt,
            bodyMass: nil,
            dryGearMass: nil,
            anchorWeight: Mass(grams: 14_000),
            displacedVolume: Volume(millilitres: 100_000)
        )
        #expect(freshToSalt.delta == Mass(grams: 3_299))
        #expect(freshToSalt.withheldReason == nil)

        let freshToEn = WeightingDeltas.waterTypeDelta(
            from: .fresh,
            to: .en13319,
            bodyMass: nil,
            dryGearMass: nil,
            anchorWeight: Mass(grams: 14_000),
            displacedVolume: Volume(millilitres: 100_000)
        )
        #expect(freshToEn.delta == Mass(grams: 2_197))

        let saltToFresh = WeightingDeltas.waterTypeDelta(
            from: .salt,
            to: .fresh,
            bodyMass: nil,
            dryGearMass: nil,
            anchorWeight: Mass(grams: 14_000),
            displacedVolume: Volume(millilitres: 80_000)
        )
        #expect(saltToFresh.delta == Mass(grams: -2_632))
    }

    @Test("body mass, dry gear mass and anchor weight give total displaced volume")
    func bodyMassAndGearDelta() {
        let common = (
            bodyMass: Mass(grams: 75_000),
            dryGearMass: Mass(grams: 20_000),
            anchorWeight: Mass(grams: 14_000)
        )
        let freshToSalt = WeightingDeltas.waterTypeDelta(
            from: .fresh,
            to: .salt,
            bodyMass: common.bodyMass,
            dryGearMass: common.dryGearMass,
            anchorWeight: common.anchorWeight
        )
        #expect(freshToSalt.delta == Mass(grams: 3_596))

        let freshToEn = WeightingDeltas.waterTypeDelta(
            from: .fresh,
            to: .en13319,
            bodyMass: common.bodyMass,
            dryGearMass: common.dryGearMass,
            anchorWeight: common.anchorWeight
        )
        #expect(freshToEn.delta == Mass(grams: 2_395))

        let enToSalt = WeightingDeltas.waterTypeDelta(
            from: .en13319,
            to: .salt,
            bodyMass: common.bodyMass,
            dryGearMass: common.dryGearMass,
            anchorWeight: common.anchorWeight
        )
        #expect(enToSalt.delta == Mass(grams: 1_175))

        // Dry gear mass is optional (defaults to zero) but body mass is required.
        let noDryGear = WeightingDeltas.waterTypeDelta(
            from: .fresh,
            to: .salt,
            bodyMass: common.bodyMass,
            dryGearMass: nil,
            anchorWeight: common.anchorWeight
        )
        #expect(noDryGear.delta == Mass(grams: 2_936))
    }

    @Test("missing body mass withholds a cross-water-type adjustment")
    func missingBodyMassWithholds() {
        let result = WeightingDeltas.waterTypeDelta(
            from: .salt,
            to: .fresh,
            bodyMass: nil,
            dryGearMass: Mass(grams: 20_000),
            anchorWeight: Mass(grams: 14_000)
        )
        #expect(result.delta == nil)
        #expect(result.withheldReason == .missingBodyMass)
    }

    @Test("brackish density is not silently invented; a documented value can be supplied")
    func brackishGapAndDocumentedDensity() {
        let unresolved = WeightingDeltas.waterTypeDelta(
            from: .fresh,
            to: .brackish,
            bodyMass: nil,
            dryGearMass: nil,
            anchorWeight: Mass(grams: 14_000),
            displacedVolume: Volume(millilitres: 100_000)
        )
        #expect(unresolved.delta == nil)
        #expect(unresolved.withheldReason == .unknownWaterDensity)

        let documented = WeightingDeltas.waterTypeDelta(
            from: .fresh,
            to: .brackish,
            bodyMass: nil,
            dryGearMass: nil,
            anchorWeight: Mass(grams: 14_000),
            displacedVolume: Volume(millilitres: 100_000),
            brackishDensityKilogramsPerCubicMetre: 1_004
        )
        #expect(documented.delta == Mass(grams: 439))

        let sameBrackish = WeightingDeltas.waterTypeDelta(
            from: .brackish,
            to: .brackish,
            bodyMass: nil,
            dryGearMass: nil,
            anchorWeight: Mass(grams: 14_000)
        )
        #expect(sameBrackish.delta == Mass(grams: 0))
    }
}
