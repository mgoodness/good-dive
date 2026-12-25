import Foundation
import GoodDiveDomain

enum WeightFixtures {
    static var rootURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/weighting")
    }

    static func load<T: Decodable>(_ file: String, as type: T.Type) throws -> T {
        let url = rootURL.appendingPathComponent(file)
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(type, from: data)
    }

    static var jsonFileNames: [String] {
        get throws {
            try FileManager.default.contentsOfDirectory(atPath: rootURL.path)
                .filter { $0.hasSuffix(".json") }
                .sorted()
        }
    }

    struct RawEntry {
        let file: String
        let id: String
        let source: String
        let basis: String
    }

    static func rawEntries() throws -> [RawEntry] {
        var result: [RawEntry] = []
        for file in try jsonFileNames {
            let data = try Data(contentsOf: rootURL.appendingPathComponent(file))
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let entries = object["entries"] as? [[String: Any]]
            else {
                continue
            }
            for entry in entries {
                result.append(
                    RawEntry(
                        file: file,
                        id: entry["id"] as? String ?? "",
                        source: entry["source"] as? String ?? "",
                        basis: entry["basis"] as? String ?? ""
                    )
                )
            }
        }
        return result
    }
}

struct WeightFixtureFile<Entry: Decodable>: Decodable {
    let set: String
    let description: String?
    let entries: [Entry]
}

struct WeightFixtureProvenance: Decodable {
    let id: String
    let source: String
    let basis: String
}

// MARK: - Gas fixtures

struct GasDensityFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let oxygenPercent: Int
        let heliumPercent: Int
        let preset: String?
    }

    struct Expected: Decodable {
        let densityKilogramsPerCubicMetre: String
    }

    func gasMix() -> GasMix {
        GasMix(
            oxygenPercent: Decimal(inputs.oxygenPercent),
            heliumPercent: Decimal(inputs.heliumPercent),
            preset: inputs.preset.flatMap(GasMixPreset.init(rawValue:))
        )
    }
}

struct GasMassFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let oxygenPercent: Int
        let heliumPercent: Int
        let preset: String?
        let waterCapacityMillilitres: Int64
        let cylinderCount: Int
        let pressureMillibars: Int64
    }

    struct Expected: Decodable {
        let massGrams: Int64
    }

    func gasMix() -> GasMix {
        GasMix(
            oxygenPercent: Decimal(inputs.oxygenPercent),
            heliumPercent: Decimal(inputs.heliumPercent),
            preset: inputs.preset.flatMap(GasMixPreset.init(rawValue:))
        )
    }
}

// MARK: - Water fixtures

struct WaterTypeFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let sourceWaterType: String
        let targetWaterType: String
        let bodyMassGrams: Int64?
        let dryGearMassGrams: Int64?
        let anchorWeightGrams: Int64
        let displacedVolumeMillilitres: Int64?
        let brackishDensityKilogramsPerCubicMetre: Int?
    }

    struct Expected: Decodable {
        let deltaGrams: Int64?
        let withheldReason: String?
    }
}

// MARK: - Manufacturer spec fixtures

struct CylinderSpecFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let modelName: String
        let waterCapacityMillilitres: Int64
        let servicePressureMillibars: Int64
        let includedConfiguration: String
    }

    struct Expected: Decodable {
        let emptyBuoyancyGrams: Int64?
        let fullBuoyancyGrams: Int64?
        let reserve500PsiBuoyancyGrams: Int64?
    }

    func cylinder() -> Cylinder {
        Cylinder(
            name: inputs.modelName,
            waterCapacity: Volume(millilitres: inputs.waterCapacityMillilitres),
            ratedPressure: Pressure(millibars: inputs.servicePressureMillibars),
            preset: .custom
        )
    }
}

struct BackplateSpecFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let material: String
        let size: String
    }

    struct Expected: Decodable {
        let buoyancyGrams: Int64
    }
}

struct CanisterLightSpecFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let name: String
        let category: String
    }

    struct Expected: Decodable {
        let weightGrams: Int64
        let buoyancyGrams: Int64
    }
}

// MARK: - Configuration fixture

struct ConfigurationFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let uuid: String
        let name: String
        let cylinder: CylinderInput
        let exposureSuit: ExposureSuitInput?
        let rig: RigInput?
        let accessories: [AccessoryInput]
        let transmitters: [TransmitterInput]?
    }

    struct CylinderInput: Decodable {
        let name: String
        let waterCapacityMillilitres: Int64
        let ratedPressureMillibars: Int64
        let preset: String
        let count: Int
        let valveConnection: String
        let hasIsolationManifold: Bool
    }

    struct ExposureSuitInput: Decodable {
        let kind: String
        let thicknessMillimetres: Int?
        let undergarment: UndergarmentInput?
    }

    struct UndergarmentInput: Decodable {
        let name: String?
        let thicknessMillimetres: Int?
    }

    struct RigInput: Decodable {
        let name: String?
        let backplateMaterial: String?
        let wing: String?
        let harness: String?
    }

    struct AccessoryInput: Decodable {
        let name: String
        let category: String
    }

    struct TransmitterInput: Decodable {
        let serialNumber: String
        let tankSlot: Int
    }

    struct Expected: Decodable {
        let resolvedCylinderSpecID: String?
        let backplateBuoyancyGrams: Int64?
        let accessoryCount: Int
        let transmitterCount: Int
    }

    func configuration() -> EquipmentConfiguration {
        let cylinder = Cylinder(
            name: inputs.cylinder.name,
            waterCapacity: Volume(millilitres: inputs.cylinder.waterCapacityMillilitres),
            ratedPressure: Pressure(millibars: inputs.cylinder.ratedPressureMillibars),
            preset: CylinderPreset(rawValue: inputs.cylinder.preset) ?? .custom
        )
        let cylinderSet = CylinderSet(
            label: inputs.cylinder.name,
            cylinder: cylinder,
            count: CylinderCount(rawValue: inputs.cylinder.count) ?? .single,
            valveConfiguration: ValveConfiguration(
                connection: ValveConnection(rawValue: inputs.cylinder.valveConnection) ?? .din,
                hasIsolationManifold: inputs.cylinder.hasIsolationManifold
            )
        )
        let suit = inputs.exposureSuit.map { suit in
            ExposureSuit(
                kind: ExposureSuitKind(rawValue: suit.kind) ?? .wetsuit,
                thicknessMillimetres: suit.thicknessMillimetres,
                undergarment: suit.undergarment.map {
                    Undergarment(name: $0.name, thicknessMillimetres: $0.thicknessMillimetres)
                }
            )
        }
        let rig = inputs.rig.map { rig in
            Rig(
                name: rig.name,
                backplateMaterial: rig.backplateMaterial.flatMap(BackplateMaterial.init(rawValue:)),
                wing: rig.wing,
                harness: rig.harness
            )
        }
        let accessories = inputs.accessories.map { accessory in
            Accessory(
                name: accessory.name,
                category: AccessoryCategory(rawValue: accessory.category) ?? .other
            )
        }
        return EquipmentConfiguration(
            id: UUID(uuidString: inputs.uuid)!,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            name: inputs.name,
            cylinderSet: cylinderSet,
            exposureSuit: suit,
            rig: rig,
            accessories: accessories
        )
    }

    func transmitters() -> [Transmitter] {
        (inputs.transmitters ?? []).map { transmitter in
            Transmitter(
                serialNumber: transmitter.serialNumber,
                tankSlot: TankSlot(rawValue: transmitter.tankSlot) ?? .t1,
                createdAt: Date(timeIntervalSince1970: 1_800_000_000)
            )
        }
    }
}

// MARK: - Weight check fixtures

struct GasStateFixture: Decodable {
    let kind: String
    let millibars: Int64?

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
            let value = try? single.decode(String.self)
        {
            kind = value
            millibars = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(String.self, forKey: .kind)
        millibars = try container.decodeIfPresent(Int64.self, forKey: .millibars)
    }

    enum CodingKeys: String, CodingKey {
        case kind
        case millibars
    }

    func tankGasState() -> TankGasState {
        switch kind {
        case "full": return .full
        case "reserve": return .reserve
        case "empty": return .empty
        case "pressure": return .pressure(Pressure(millibars: millibars ?? 0))
        default: return .reserve
        }
    }
}

struct WeightCheckFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let uuid: String
        let equipmentConfigurationUUID: String
        let linkedDiveUUID: String?
        let notes: String?
        let dateTimeEpochSeconds: Int
        let waterType: String
        let gasState: GasStateFixture
        let totalWeightGrams: Int64
        let distribution: DistributionInput
        let outcome: OutcomeInput
        let provenance: String
        let isConfirmed: Bool
        let isPinned: Bool
        let isExcluded: Bool
    }

    struct DistributionInput: Decodable {
        let ditchable: Int64
        let backplate: Int64
        let trimPockets: Int64
        let ankleOther: Int64
    }

    struct OutcomeInput: Decodable {
        let kind: String
        let stopDepthMillimetres: Int64?
        let reserveGasMillibars: Int64?
        let amountGrams: Int64?
    }

    struct Expected: Decodable {
        let distributionTotalGrams: Int64
        let distributionMatchesTotal: Bool
    }

    func weightCheck() -> WeightCheck {
        let outcome: WeightCheckOutcome
        switch inputs.outcome.kind {
        case "overweighted":
            outcome = .overweighted(amount: Mass(grams: inputs.outcome.amountGrams ?? 0))
        case "underweighted":
            outcome = .underweighted(amount: Mass(grams: inputs.outcome.amountGrams ?? 0))
        default:
            outcome = .neutral(
                stopDepth: inputs.outcome.stopDepthMillimetres.map { Depth(millimetres: $0) },
                reserveGas: inputs.outcome.reserveGasMillibars.map { Pressure(millibars: $0) }
            )
        }
        let date = Date(timeIntervalSince1970: TimeInterval(inputs.dateTimeEpochSeconds))
        return WeightCheck(
            id: UUID(uuidString: inputs.uuid)!,
            createdAt: date,
            dateTime: date,
            linkedDiveID: inputs.linkedDiveUUID.flatMap(UUID.init(uuidString:)),
            notes: inputs.notes,
            equipmentConfigurationID: UUID(uuidString: inputs.equipmentConfigurationUUID)!,
            waterType: WaterType(rawValue: inputs.waterType) ?? .salt,
            totalWeight: Mass(grams: inputs.totalWeightGrams),
            distribution: WeightDistribution(
                ditchable: Mass(grams: inputs.distribution.ditchable),
                backplate: Mass(grams: inputs.distribution.backplate),
                trimPockets: Mass(grams: inputs.distribution.trimPockets),
                ankleOther: Mass(grams: inputs.distribution.ankleOther)
            ),
            tankGasState: inputs.gasState.tankGasState(),
            outcome: outcome,
            provenance: WeightCheckProvenance(rawValue: inputs.provenance) ?? .userEntered,
            isConfirmed: inputs.isConfirmed,
            isPinned: inputs.isPinned,
            isExcluded: inputs.isExcluded
        )
    }
}

// MARK: - Anchor set fixtures

struct AnchorSetFixtureEntry: Decodable {
    let id: String
    let source: String
    let basis: String
    let inputs: Inputs
    let expected: Expected

    struct Inputs: Decodable {
        let configurationUUID: String
        let waterType: String
        let displayUnitSystem: String
        let overrides: [OverrideInput]
        let checks: [AnchorCheckInput]
    }

    struct OverrideInput: Decodable {
        let targetUUID: String
        let fieldKey: String
        let massGrams: Int64
        let recordedAtEpochSeconds: Int
        let id: String?
    }

    struct AnchorCheckInput: Decodable {
        let id: String
        let dateTimeEpochSeconds: Int
        let weightGrams: Int64
        let waterType: String
        let gasState: GasStateFixture
        let outcome: String
        let provenance: String
        let isConfirmed: Bool
        let isPinned: Bool
        let isExcluded: Bool
    }

    struct Expected: Decodable {
        let selectedIDs: [String]
        let medianGrams: Int64?
        let disagreement: Bool
        let disagreementSpreadGrams: Int64?
        let eligibleCount: Int
        let excludedCount: Int
        let ineligibleOutcomeCount: Int
        let unconfirmedCount: Int
    }

    func configurationID() -> UUID {
        UUID(uuidString: inputs.configurationUUID)!
    }

    func waterType() -> WaterType {
        WaterType(rawValue: inputs.waterType) ?? .salt
    }

    func displayUnitSystem() -> UnitSystem {
        UnitSystem(rawValue: inputs.displayUnitSystem) ?? .metric
    }

    func overrides() -> [Override] {
        inputs.overrides.map { item in
            Override(
                id: item.id.flatMap(UUID.init(uuidString:)) ?? UUID(),
                targetID: UUID(uuidString: item.targetUUID)!,
                fieldKey: item.fieldKey,
                value: .mass(Mass(grams: item.massGrams)),
                recordedAt: Date(timeIntervalSince1970: TimeInterval(item.recordedAtEpochSeconds))
            )
        }
    }

    func checks() -> [WeightCheck] {
        inputs.checks.map { check in
            let date = Date(timeIntervalSince1970: TimeInterval(check.dateTimeEpochSeconds))
            let outcome: WeightCheckOutcome
            switch check.outcome {
            case "overweighted": outcome = .overweighted(amount: Mass(grams: 2_000))
            case "underweighted": outcome = .underweighted(amount: Mass(grams: 1_000))
            default: outcome = .neutral(stopDepth: nil, reserveGas: nil)
            }
            return WeightCheck(
                id: UUID(uuidString: check.id)!,
                createdAt: date,
                dateTime: date,
                equipmentConfigurationID: configurationID(),
                waterType: WaterType(rawValue: check.waterType) ?? .salt,
                totalWeight: Mass(grams: check.weightGrams),
                distribution: WeightDistribution(
                    ditchable: Mass(grams: check.weightGrams),
                    backplate: Mass(grams: 0),
                    trimPockets: Mass(grams: 0),
                    ankleOther: Mass(grams: 0)
                ),
                tankGasState: check.gasState.tankGasState(),
                outcome: outcome,
                provenance: WeightCheckProvenance(rawValue: check.provenance) ?? .userEntered,
                isConfirmed: check.isConfirmed,
                isPinned: check.isPinned,
                isExcluded: check.isExcluded
            )
        }
    }
}
