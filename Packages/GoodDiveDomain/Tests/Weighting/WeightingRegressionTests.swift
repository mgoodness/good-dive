import Foundation
import Testing
import GoodDiveDomain

@Suite("Weighting regressions")
struct WeightingRegressionTests {
    private let baseDate = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeConfiguration(id: UUID) -> EquipmentConfiguration {
        EquipmentConfiguration(
            id: id,
            createdAt: baseDate,
            name: "Regression config",
            cylinderSet: CylinderSet(
                label: "Catalina S80",
                cylinder: Cylinder(
                    name: "Catalina S80",
                    waterCapacity: Volume(millilitres: 11_100),
                    ratedPressure: Pressure(millibars: 207_000),
                    preset: .al80
                ),
                count: .single,
                valveConfiguration: ValveConfiguration(connection: .din)
            ),
            exposureSuit: ExposureSuit(kind: .wetsuit, thicknessMillimetres: 5),
            rig: Rig(name: "Plate and wing", backplateMaterial: .stainlessSteel, wing: "Eclipse 30"),
            accessories: []
        )
    }

    private func makeCheck(id: UUID, configID: UUID, weightGrams: Int64) -> WeightCheck {
        WeightCheck(
            id: id,
            createdAt: baseDate,
            dateTime: baseDate,
            equipmentConfigurationID: configID,
            waterType: .salt,
            totalWeight: Mass(grams: weightGrams),
            distribution: WeightDistribution(
                ditchable: Mass(grams: weightGrams),
                backplate: Mass(grams: 0),
                trimPockets: Mass(grams: 0)
            ),
            tankGasState: .reserve,
            outcome: .neutral(stopDepth: Depth(millimetres: 3_000), reserveGas: Pressure(millibars: 34_474))
        )
    }

    @Test("Overrides survive re-import, merge and split")
    func overridesPreservedAcrossStoreOperations() async throws {
        let store = InMemoryGoodDiveStore()
        let configID = UUID(uuidString: "60000000-0000-0000-0000-000000000001")!
        let checkID = UUID(uuidString: "60000000-0000-0000-0000-000000000002")!
        let config = makeConfiguration(id: configID)
        let check = makeCheck(id: checkID, configID: configID, weightGrams: 14_000)
        try await store.saveEquipmentConfiguration(config)
        try await store.saveWeightCheck(check)

        let recommendationOverride = Override(
            id: UUID(uuidString: "60000000-0000-0000-0000-000000000003")!,
            targetID: configID,
            fieldKey: WeightRecommendationEngine.recommendationOverrideFieldKey,
            value: .mass(Mass(grams: 15_000)),
            recordedAt: baseDate
        )
        let checkOverride = Override(
            id: UUID(uuidString: "60000000-0000-0000-0000-000000000004")!,
            targetID: checkID,
            fieldKey: WeightAnchorSelector.totalWeightOverrideFieldKey,
            value: .mass(Mass(grams: 14_000)),
            recordedAt: baseDate
        )
        try await store.saveOverride(recommendationOverride)
        try await store.saveOverride(checkOverride)

        let record = SourceRecord(
            computerSerial: DiveComputerSerial("00000000"),
            fingerprint: PNFFingerprint(rawValue: 0x6000_0001),
            rawPNF: Data([0x01, 0x02]),
            createdAt: baseDate,
            startDateTime: LocalDateTime(storedWallClock: baseDate),
            sampleCount: 1
        )
        let dive = Dive(
            id: record.id,
            identityKind: .computerSource,
            sourceRecordIDs: [record.id],
            createdAt: baseDate,
            startDateTime: LocalDateTime(storedWallClock: baseDate),
            waterType: .salt,
            equipmentConfigurationID: configID,
            weightCheckID: checkID
        )
        let bundle = SourceRecordBundle(
            sourceRecord: record,
            dive: dive,
            sampleChunks: [],
            gasSupplies: [],
            pressureGaps: []
        )
        #expect(try await store.upsertImportedBundle(bundle) == .inserted)
        #expect(try await store.upsertImportedBundle(bundle) == .refreshed)

        let splitDiveID = UUID(uuidString: "60000000-0000-0000-0000-000000000010")!
        let splitAlias = IdentityAlias(
            sourceIdentity: record.id,
            resolvedDiveIDs: [record.id, splitDiveID],
            kind: .split,
            createdAt: baseDate
        )
        try await store.saveAlias(splitAlias)
        #expect(try await store.resolveIdentity(record.id)?.aliasKind == .split)

        let absorbedDiveID = UUID(uuidString: "60000000-0000-0000-0000-000000000011")!
        try await store.saveDive(
            Dive(id: absorbedDiveID, createdAt: baseDate, startDateTime: LocalDateTime(storedWallClock: baseDate))
        )
        let tombstone = DiveTombstone(
            absorbedDiveID: absorbedDiveID,
            mergedIntoDiveID: record.id,
            createdAt: baseDate
        )
        try await store.saveTombstone(tombstone)
        #expect(try await store.resolveIdentity(absorbedDiveID)?.isTombstoned == true)

        // Re-importing the original identity after split/merge still preserves Overrides.
        #expect(try await store.upsertImportedBundle(bundle) == .resolvedToAlias([record.id, splitDiveID]))
        #expect(try await store.overrides(targetID: configID) == [recommendationOverride])
        #expect(try await store.overrides(targetID: checkID) == [checkOverride])

        let storedChecks = try await store.allWeightChecks()
        let overrides = try await store.overrides(targetID: configID)
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: storedChecks,
            options: WeightingOptions(overrides: overrides)
        )
        #expect(result.recommendation.recommendedWeight == Mass(grams: 15_000))
        #expect(result.appliedRecommendationOverride == Mass(grams: 15_000))
        #expect(result.unoverriddenWeight == Mass(grams: 14_000))
        #expect(storedChecks.first?.totalWeight == Mass(grams: 14_000))
    }

    @Test("weights are stored canonically in grams and survive unit switching and coding")
    func canonicalStorageAndNoDrift() async throws {
        let store = InMemoryGoodDiveStore()
        let configID = UUID(uuidString: "60000000-0000-0000-0000-000000000020")!
        let check = makeCheck(
            id: UUID(uuidString: "60000000-0000-0000-0000-000000000021")!,
            configID: configID,
            weightGrams: 14_000
        )
        try await store.saveWeightCheck(check)
        #expect(try await store.weightCheck(id: check.id) == check)
        #expect(try await store.weightCheck(id: check.id)?.totalWeight.grams == 14_000)

        let encodedCheck = try JSONEncoder().encode(check)
        let decodedCheck = try JSONDecoder().decode(WeightCheck.self, from: encodedCheck)
        #expect(decodedCheck.totalWeight == Mass(grams: 14_000))
        #expect(decodedCheck.distribution == check.distribution)

        let config = makeConfiguration(id: configID)
        let result = WeightRecommendationEngine.recommend(
            for: config,
            waterType: .salt,
            targetGasState: .reserve,
            checks: [check],
            options: WeightingOptions(displayUnitSystem: .metric)
        )
        #expect(result.recommendation.recommendedWeight == Mass(grams: 14_000))
        let encodedResult = try JSONEncoder().encode(result)
        let decodedResult = try JSONDecoder().decode(WeightRecommendationResult.self, from: encodedResult)
        #expect(decodedResult.recommendation.recommendedWeight == Mass(grams: 14_000))
        #expect(decodedResult.recommendation.status == .available)
        #expect(decodedResult.lookupState == .numeric)

        // Display preference changes show different rounded values without rewriting storage.
        #expect(WeightRounding.displayWeight(Mass(grams: 14_300), in: .metric) == Decimal(string: "14.5"))
        #expect(WeightRounding.displayWeight(Mass(grams: 14_300), in: .imperial) == Decimal(32))
        #expect(check.totalWeight.grams == 14_000)
        #expect(decodedCheck.totalWeight.grams == 14_000)
    }
}
