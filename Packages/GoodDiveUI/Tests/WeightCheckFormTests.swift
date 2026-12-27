import Foundation
import Testing
import GoodDiveDomain
@testable import GoodDiveUI

@Suite("Weight-check entry form")
@MainActor
struct WeightCheckFormTests {
    @Test("Valid neutral check saves all fields and links the dive")
    func savesNeutralCheck() async throws {
        let store = InMemoryGoodDiveStore()
        let configuration = makeConfiguration()
        try await store.saveEquipmentConfiguration(configuration)
        let dive = Dive(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 100),
            startTime: Date(timeIntervalSince1970: 200),
            waterType: .salt,
            equipmentConfigurationID: configuration.id
        )
        try await store.saveDive(dive)

        let form = WeightCheckFormModel(
            configurationID: configuration.id,
            waterType: .salt,
            unitSystem: .metric,
            existingChecks: [],
            linkedDiveID: dive.id,
            now: Date(timeIntervalSince1970: 500)
        )
        form.totalWeightText = "14.0"
        form.bucketTexts[.ditchable] = "4"
        form.bucketTexts[.backplate] = "4"
        form.bucketTexts[.trimPockets] = "6"
        form.bucketTexts[.ankleOther] = "0"
        form.gasStateChoice = .reserve
        form.outcomeChoice = .neutral
        form.notes = "Neutral at 5 m with 50 bar"

        #expect(form.validationIssues.isEmpty)
        let saved = try await form.save(using: store)

        #expect(saved.equipmentConfigurationID == configuration.id)
        #expect(saved.waterType == .salt)
        #expect(saved.totalWeight == Mass(grams: 14_000))
        #expect(saved.distribution == WeightDistribution(
            ditchable: Mass(grams: 4_000),
            backplate: Mass(grams: 4_000),
            trimPockets: Mass(grams: 6_000),
            ankleOther: Mass(grams: 0)
        ))
        #expect(saved.tankGasState == .reserve)
        #expect(saved.outcome == .neutral(stopDepth: nil, reserveGas: nil))
        #expect(saved.notes == "Neutral at 5 m with 50 bar")
        #expect(saved.linkedDiveID == dive.id)
        #expect(saved.dateTime == Date(timeIntervalSince1970: 500))
        #expect(try await store.weightCheck(id: saved.id) == saved)
        #expect(try await store.dive(id: dive.id)?.weightCheckID == saved.id)
    }

    @Test("Distribution buckets must sum to the total weight")
    func distributionMismatchValidation() async {
        let configuration = makeConfiguration()
        let form = WeightCheckFormModel(
            configurationID: configuration.id,
            waterType: .salt,
            unitSystem: .metric,
            existingChecks: []
        )
        form.totalWeightText = "14"
        form.bucketTexts[.ditchable] = "4"
        form.bucketTexts[.backplate] = "4"
        form.bucketTexts[.trimPockets] = "2"
        form.bucketTexts[.ankleOther] = "0"

        let issues = form.validationIssues
        #expect(issues.contains(.distributionMismatch(
            total: Mass(grams: 14_000),
            distributed: Mass(grams: 10_000)
        )))
        #expect(form.makeCheck() == nil)
    }

    @Test("Requires configuration, valid total and valid gas pressure")
    func requiredFieldsAndParseErrors() {
        let form = WeightCheckFormModel(
            configurationID: nil,
            waterType: .salt,
            unitSystem: .metric,
            existingChecks: []
        )
        form.totalWeightText = ""
        form.gasStateChoice = .pressure
        form.pressureText = "abc"

        #expect(form.validationIssues.contains(.missingConfiguration))
        #expect(form.validationIssues.contains(.missingTotalWeight))
        #expect(form.validationIssues.contains(.invalidGasPressure))

        form.configurationID = UUID()
        form.totalWeightText = "14"
        form.bucketTexts[.ditchable] = "oops"
        #expect(form.validationIssues.contains(.invalidMass(field: .ditchable)))
    }

    @Test("Overweighted and underweighted outcomes require an amount")
    func outcomeAmounts() {
        let configuration = makeConfiguration()
        let form = WeightCheckFormModel(
            configurationID: configuration.id,
            waterType: .salt,
            unitSystem: .metric,
            existingChecks: []
        )
        form.totalWeightText = "14"
        form.bucketTexts[.ditchable] = "14"
        form.outcomeChoice = .overweighted
        form.outcomeAmountText = ""

        #expect(form.validationIssues.contains(.missingOutcomeAmount))

        form.outcomeAmountText = "0"
        #expect(form.validationIssues.contains(.invalidOutcomeAmount))

        form.outcomeAmountText = "1.5"
        #expect(form.validationIssues.isEmpty)
        let check = form.makeCheck()
        #expect(check?.outcome == .overweighted(amount: Mass(grams: 1_500)))

        form.outcomeChoice = .underweighted
        form.outcomeAmountText = "0.5"
        #expect(form.makeCheck()?.outcome == .underweighted(amount: Mass(grams: 500)))
    }

    @Test("A dive may link at most one weight check")
    func rejectsSecondCheckForSameDive() async throws {
        let store = InMemoryGoodDiveStore()
        let configuration = makeConfiguration()
        try await store.saveEquipmentConfiguration(configuration)
        let diveID = UUID()
        let existing = WeightCheck(
            createdAt: Date(timeIntervalSince1970: 100),
            dateTime: Date(timeIntervalSince1970: 100),
            linkedDiveID: diveID,
            equipmentConfigurationID: configuration.id,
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
        try await store.saveWeightCheck(existing)

        let form = WeightCheckFormModel(
            configurationID: configuration.id,
            waterType: .salt,
            unitSystem: .metric,
            existingChecks: [existing],
            linkedDiveID: diveID,
            now: Date(timeIntervalSince1970: 500)
        )
        form.totalWeightText = "14"
        form.bucketTexts[.ditchable] = "14"
        form.outcomeChoice = .neutral

        #expect(form.validationIssues.contains(.linkedDiveAlreadyHasWeightCheck(diveID: diveID)))
        await #expect(throws: WeightCheckFormError.self) {
            try await form.save(using: store)
        }
    }

    @Test("Gas state pressure and imperial display units convert to canonical values")
    func pressureAndImperialUnits() {
        let configuration = makeConfiguration()
        let form = WeightCheckFormModel(
            configurationID: configuration.id,
            waterType: .fresh,
            unitSystem: .imperial,
            existingChecks: []
        )
        form.totalWeightText = "30"
        form.bucketTexts[.ditchable] = "10"
        form.bucketTexts[.backplate] = "10"
        form.bucketTexts[.trimPockets] = "10"
        form.bucketTexts[.ankleOther] = "0"
        form.gasStateChoice = .pressure
        form.pressureText = "500"
        form.outcomeChoice = .neutral

        let check = form.makeCheck()
        #expect(check?.totalWeight == UnitConversion.mass(Decimal(30), in: .pounds))
        #expect(check?.tankGasState == .pressure(UnitConversion.pressure(Decimal(500), in: .psi)))
    }

    private func makeConfiguration() -> EquipmentConfiguration {
        EquipmentConfiguration(
            createdAt: Date(timeIntervalSince1970: 0),
            name: "D12 · Drysuit",
            cylinderSet: CylinderSet(
                cylinder: Cylinder(
                    name: "12 L",
                    waterCapacity: Volume(millilitres: 12_000),
                    ratedPressure: Pressure(millibars: 200_000),
                    preset: .twelveLitre
                ),
                count: .doubles,
                valveConfiguration: ValveConfiguration(connection: .din, hasIsolationManifold: true)
            )
        )
    }

    @Test("Weight-check form records an explicit date/time and reserve gas for a neutral check")
    func dateTimeAndReserveGas() {
        let configuration = makeConfiguration()
        let explicitDate = Date(timeIntervalSince1970: 1_234_567)
        let form = WeightCheckFormModel(
            configurationID: configuration.id,
            waterType: .salt,
            unitSystem: .metric,
            existingChecks: [],
            now: Date(timeIntervalSince1970: 100)
        )
        form.dateTime = explicitDate
        form.totalWeightText = "14"
        form.bucketTexts[.ditchable] = "14"
        form.gasStateChoice = .reserve
        form.outcomeChoice = .neutral
        form.stopDepthText = "3"
        form.reserveGasText = "50"

        #expect(form.validationIssues.isEmpty)
        let check = try! #require(form.makeCheck())
        #expect(check.dateTime == explicitDate)
        #expect(check.outcome == .neutral(
            stopDepth: UnitConversion.depth(3, in: .metres),
            reserveGas: UnitConversion.pressure(50, in: .bar)
        ))

        form.reserveGasText = "not a pressure"
        #expect(form.validationIssues.contains(.invalidReserveGas))
        #expect(form.makeCheck() == nil)

        let editing = WeightCheckFormModel(
            check: check,
            unitSystem: .metric,
            existingChecks: []
        )
        #expect(editing.dateTime == explicitDate)
        #expect(editing.reserveGasText == "50")
        #expect(editing.stopDepthText == "3")
    }
}
