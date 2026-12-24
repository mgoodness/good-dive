import Foundation
import Testing
import GoodDiveDomain

@Suite("Weight check validation")
struct WeightValidationTests {
    @Test("distribution buckets must sum to the recorded total weight")
    func distributionSumValidation() throws {
        let file = try WeightFixtures.load(
            "weight-checks.json",
            as: WeightFixtureFile<WeightCheckFixtureEntry>.self
        )
        let mismatchEntry = try #require(file.entries.first { $0.id == "distribution-mismatch-invalid" })
        let mismatch = mismatchEntry.weightCheck()
        #expect(WeightCheckValidator.isValid(mismatch) == false)
        let issues = WeightCheckValidator.issues(for: mismatch)
        #expect(issues == [
            .distributionMismatch(total: Mass(grams: 14_000), distributed: Mass(grams: 13_000))
        ])

        let validEntry = try #require(file.entries.first { $0.id == "neutral-standalone-salt" })
        let valid = validEntry.weightCheck()
        #expect(WeightCheckValidator.isValid(valid))
        #expect(WeightCheckValidator.issues(for: valid).isEmpty)
    }

    @Test("a dive links at most one Weight check")
    func duplicateDiveLinkValidation() {
        let diveID = UUID(uuidString: "30000000-0000-0000-0000-000000000001")!
        let configID = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        func check(id: String, linkedDiveID: UUID?) -> WeightCheck {
            WeightCheck(
                id: UUID(uuidString: id)!,
                createdAt: date,
                dateTime: date,
                linkedDiveID: linkedDiveID,
                equipmentConfigurationID: configID,
                waterType: .salt,
                totalWeight: Mass(grams: 14_000),
                distribution: WeightDistribution(
                    ditchable: Mass(grams: 14_000),
                    backplate: Mass(grams: 0),
                    trimPockets: Mass(grams: 0),
                    ankleOther: Mass(grams: 0)
                ),
                tankGasState: .reserve,
                outcome: .neutral(stopDepth: nil, reserveGas: nil)
            )
        }

        let first = check(id: "50000000-0000-0000-0000-000000000001", linkedDiveID: diveID)
        let second = check(id: "50000000-0000-0000-0000-000000000002", linkedDiveID: diveID)
        let standalone = check(id: "50000000-0000-0000-0000-000000000003", linkedDiveID: nil)
        let otherDive = check(
            id: "50000000-0000-0000-0000-000000000004",
            linkedDiveID: UUID(uuidString: "30000000-0000-0000-0000-000000000002")!
        )

        #expect(WeightCheckValidator.duplicateLinkedDiveIDs(in: [first]).isEmpty)
        #expect(WeightCheckValidator.duplicateLinkedDiveIDs(in: [first, standalone, otherDive]).isEmpty)
        #expect(WeightCheckValidator.duplicateLinkedDiveIDs(in: [first, second]) == [diveID])
        let issues = WeightCheckValidator.issues(in: [first, second, mismatchCheck(configID: configID, date: date)])
        #expect(issues.contains(.multipleChecksLinkedToDive(diveID: diveID)))
        #expect(issues.contains { issue in
            if case .distributionMismatch = issue { return true }
            return false
        })
    }

    private func mismatchCheck(configID: UUID, date: Date) -> WeightCheck {
        WeightCheck(
            id: UUID(uuidString: "50000000-0000-0000-0000-000000000005")!,
            createdAt: date,
            dateTime: date,
            equipmentConfigurationID: configID,
            waterType: .salt,
            totalWeight: Mass(grams: 14_000),
            distribution: WeightDistribution(
                ditchable: Mass(grams: 13_000),
                backplate: Mass(grams: 0),
                trimPockets: Mass(grams: 0),
                ankleOther: Mass(grams: 0)
            ),
            tankGasState: .reserve,
            outcome: .neutral(stopDepth: nil, reserveGas: nil)
        )
    }
}
