import Foundation
import GoodDiveDomain

struct GUEFixtureManifest: Decodable {
    let source: String
    let fixtures: [GUEFixture]
}

struct GUEFixture: Decodable {
    enum Basis: String, Decodable {
        case gueStated = "gue-stated"
        case goodDiveConvention = "good-dive-convention"
    }

    enum Kind: String, Decodable {
        case scr
        case minimumGas
        case planningTableRow
        case gasMatching
        case minimumFill
    }

    let id: String
    let source: String
    let unitSystem: UnitSystem
    let basis: Basis
    let kind: Kind
    let inputs: FixtureInputs
    let expected: FixtureExpected
}

struct FixtureCylinder: Decodable {
    let preset: CylinderPreset?
    let name: String?
    let count: Int?
    let waterCapacityLitres: Decimal?
    let ratedPressure: Decimal?
    let nominalGasVolumeCubicFeet: Decimal?
    let tankFactor: Decimal?
}

struct FixtureMember: Decodable {
    let name: String
    let cylinder: FixtureCylinder
}

struct FixtureInputs: Decodable {
    let cylinder: FixtureCylinder?
    let members: [FixtureMember]?
    let rule: GasRule?
    let planningSCR: Decimal?
    let maxDepth: Decimal?
    let startPressure: Decimal?
    let endPressure: Decimal?
    let durationSeconds: Int?
    let averageDepth: Decimal?
    let gasNeeded: Decimal?
    let minimumGas: Decimal?
}

struct FixtureExpected: Decodable {
    let scr: Decimal?
    let scrDisplay: String?
    let minimumGas: Decimal?
    let minimumGasVolume: Decimal?
    let usableGas: Decimal?
    let consumptionPer5Minutes: Decimal?
    let maxGasTimeMinutes: Int?
    let turnPressureAll: Decimal?
    let turnPressureHalf: Decimal?
    let turnPressureThirds: Decimal?
    let insufficientGas: Bool?
    let floorApplied: Bool?
    let minimumFillPressure: Decimal?
    let limitingVolume: Decimal?
    let memberSharePressures: [String: Decimal]?
    let memberTurnPressures: [String: Decimal]?
}

enum GUEFixtureLoader {
    static var fixturesRoot: URL {
        var url = URL(fileURLWithPath: #filePath)
        url.deleteLastPathComponent()  // Gas
        url.deleteLastPathComponent()  // Tests
        return url.appendingPathComponent("Fixtures")
    }

    static func loadManifest() throws -> GUEFixtureManifest {
        let url =
            fixturesRoot
            .appendingPathComponent("gue")
            .appendingPathComponent("manifest.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(GUEFixtureManifest.self, from: data)
    }

    static func cylinderSet(
        from spec: FixtureCylinder,
        unitSystem: UnitSystem
    ) -> CylinderSet {
        let base: Cylinder
        if let preset = spec.preset {
            base = CylinderPresetCatalog.cylinder(for: preset)
        } else {
            base = Cylinder(
                name: spec.name ?? "Custom",
                waterCapacity: Volume(millilitres: 12_000),
                ratedPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                preset: .custom,
                gueTankFactor: nil
            )
        }
        let waterCapacity =
            spec.waterCapacityLitres.map {
                UnitConversion.volume($0, in: .litres)
            } ?? base.waterCapacity
        let ratedPressure =
            spec.ratedPressure.map {
                UnitConversion.pressure($0, in: unitSystem.pressureUnit)
            } ?? base.ratedPressure
        let nominalGasVolume =
            spec.nominalGasVolumeCubicFeet.map {
                UnitConversion.volume($0, in: .cubicFeet)
            } ?? base.nominalGasVolume
        let tankFactor: GUETankFactor?
        if let specFactor = spec.tankFactor {
            let hundredths = NSDecimalNumber(decimal: specFactor * Decimal(100)).intValue
            tankFactor = GUETankFactor(hundredths: hundredths)
        } else {
            tankFactor = base.gueTankFactor
        }
        let cylinder = Cylinder(
            id: base.id,
            name: spec.name ?? base.name,
            waterCapacity: waterCapacity,
            ratedPressure: ratedPressure,
            nominalGasVolume: nominalGasVolume,
            preset: base.preset,
            gueTankFactor: tankFactor
        )
        let count = CylinderCount(rawValue: spec.count ?? 1) ?? .single
        return CylinderSet(
            label: spec.name ?? base.name,
            cylinder: cylinder,
            count: count,
            valveConfiguration: ValveConfiguration(connection: .din)
        )
    }
}
