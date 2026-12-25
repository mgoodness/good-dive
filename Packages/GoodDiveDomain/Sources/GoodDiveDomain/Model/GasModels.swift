import Foundation

/// Named gas-mix presets from SPEC §2.2 / §5.3. Arbitrary mixes use `preset ==
/// nil` or `.custom`; EAN36 is deliberately not a GUE standard preset.
public enum GasMixPreset: String, Codable, Sendable, CaseIterable {
    case air
    case nx32
    case triox30_30
    /// GUE's normoxic Triox standard bottom gas (21/35).
    case normoxicTriox21_35
    case mix18_45
    case mix15_55
    case mix12_65
    case deco50
    case oxygen
    case custom
}

/// A breathing-gas composition given as O₂/He percentages, optionally carrying
/// a named preset (GLOSSARY: Gas mix).
public struct GasMix: Hashable, Sendable, Codable {
    public var oxygenPercent: Decimal
    public var heliumPercent: Decimal
    public var preset: GasMixPreset?

    public init(oxygenPercent: Decimal, heliumPercent: Decimal, preset: GasMixPreset? = nil) {
        self.oxygenPercent = oxygenPercent
        self.heliumPercent = heliumPercent
        self.preset = preset
    }
}

/// GUE's Imperial conversion of cylinder pressure to gas volume, in ft³ per
/// 100 psi (GLOSSARY: GUE tank factor). Stored as hundredths of a ft³/100 psi
/// (250 = 2.50) for exact fixed-point comparison.
public struct GUETankFactor: Hashable, Sendable, Codable {
    public let hundredths: Int

    public init(hundredths: Int) {
        self.hundredths = hundredths
    }

    /// The factor as a decimal number of ft³ per 100 psi.
    public var value: Decimal {
        Decimal(hundredths) / Decimal(100)
    }
}

/// Valve connection style on a cylinder or cylinder set.
public enum ValveConnection: String, Codable, Sendable, CaseIterable {
    case din
    case yoke
}

/// Valve and manifold configuration belonging to a Cylinder set (not the Rig):
/// e.g. DIN/yoke valves and whether doubles have an isolation manifold.
public struct ValveConfiguration: Hashable, Sendable, Codable {
    public var connection: ValveConnection
    public var hasIsolationManifold: Bool

    public init(connection: ValveConnection, hasIsolationManifold: Bool = false) {
        self.connection = connection
        self.hasIsolationManifold = hasIsolationManifold
    }
}

/// Published cylinder presets (SPEC §2.2); custom cylinders use `.custom`.
public enum CylinderPreset: String, Codable, Sendable, CaseIterable {
    case al80
    case al100
    case hp100
    case lp85
    case lp104
    case elevenLitre
    case twelveLitre
    case fifteenLitre
    case custom
}

/// A physical gas cylinder with canonical water capacity and rated pressure
/// (GLOSSARY: Cylinder).
///
/// `nominalGasVolume` is the nominal gas volume in canonical volume units
/// (ft³); `gueTankFactor` is present only where GUE publishes a rounded factor
/// — otherwise #35 derives it from rated ft³ ÷ rated psi × 100.
public struct Cylinder: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var name: String
    public var waterCapacity: Volume
    public var ratedPressure: Pressure
    public var nominalGasVolume: Volume?
    public var preset: CylinderPreset
    public var gueTankFactor: GUETankFactor?

    public init(
        id: UUID = UUID(),
        name: String,
        waterCapacity: Volume,
        ratedPressure: Pressure,
        nominalGasVolume: Volume? = nil,
        preset: CylinderPreset = .custom,
        gueTankFactor: GUETankFactor? = nil
    ) {
        self.id = id
        self.name = name
        self.waterCapacity = waterCapacity
        self.ratedPressure = ratedPressure
        self.nominalGasVolume = nominalGasVolume
        self.preset = preset
        self.gueTankFactor = gueTankFactor
    }
}

/// Number of cylinders in a Cylinder set: single or doubles.
public enum CylinderCount: Int, Codable, Sendable, CaseIterable {
    case single = 1
    case doubles = 2

    /// The cylinder count as an integer (1 or 2).
    public var cylinderCount: Int { rawValue }
}

/// User-selected default Cylinder for new Gas supplies, Gas plan picks and
/// Equipment configurations: a published preset plus a single/doubles count
/// (SPEC §2.2); defaults to a 12 L single so existing installs are unchanged.
public struct DefaultCylinder: Hashable, Sendable, Codable {
    public var preset: CylinderPreset
    public var count: CylinderCount

    /// Current behaviour: a 12 L single cylinder.
    public static let fallback = DefaultCylinder(preset: .twelveLitre, count: .single)

    /// Every published Cylinder preset as Single and Doubles (excluding
    /// `.custom`), in the catalog's display order. Shared by Settings and the
    /// Dive detail Gas-supply chooser (SPEC §2.2).
    public static var publishedOptions: [DefaultCylinder] {
        CylinderPresetCatalog.presetOrder.flatMap { preset in
            CylinderCount.allCases.map { count in
                DefaultCylinder(preset: preset, count: count)
            }
        }
    }

    public init(preset: CylinderPreset = .twelveLitre, count: CylinderCount = .single) {
        self.preset = preset
        self.count = count
    }
}

/// A Cylinder and its count (single/doubles) together with valve/manifold
/// configuration — the unit of gas capacity and cylinder-assembly
/// buoyancy/weight (GLOSSARY: Cylinder set).
public struct CylinderSet: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var label: String?
    public var cylinder: Cylinder
    public var count: CylinderCount
    public var valveConfiguration: ValveConfiguration

    public init(
        id: UUID = UUID(),
        label: String? = nil,
        cylinder: Cylinder,
        count: CylinderCount,
        valveConfiguration: ValveConfiguration
    ) {
        self.id = id
        self.label = label
        self.cylinder = cylinder
        self.count = count
        self.valveConfiguration = valveConfiguration
    }
}

/// A physical Shearwater Swift air-integration sender, identified by its
/// six-digit serial and paired to a computer tank slot T1–T4 (GLOSSARY:
/// Transmitter).
public struct Transmitter: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var serialNumber: String
    public var tankSlot: TankSlot
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        serialNumber: String,
        tankSlot: TankSlot,
        createdAt: Date
    ) {
        self.id = id
        self.serialNumber = serialNumber
        self.tankSlot = tankSlot
        self.createdAt = createdAt
    }
}

/// The role a Gas supply plays on a dive.
public enum GasSupplyRole: String, Codable, Sendable, CaseIterable {
    case primary
    case stage
    case decompression
}

/// A breathing-gas source used on a dive — a single cylinder, a doubles set or
/// a stage — carrying its own Cylinder set and pressure series (GLOSSARY: Gas
/// supply).
public struct GasSupply: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var diveID: UUID?
    public var sourceRecordID: UUID?
    public var role: GasSupplyRole
    public var gasMix: GasMix
    public var cylinderSet: CylinderSet
    public var transmitterID: UUID?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        diveID: UUID? = nil,
        sourceRecordID: UUID? = nil,
        role: GasSupplyRole = .primary,
        gasMix: GasMix,
        cylinderSet: CylinderSet,
        transmitterID: UUID? = nil,
        createdAt: Date
    ) {
        self.id = id
        self.diveID = diveID
        self.sourceRecordID = sourceRecordID
        self.role = role
        self.gasMix = gasMix
        self.cylinderSet = cylinderSet
        self.transmitterID = transmitterID
        self.createdAt = createdAt
    }
}

/// A break in a tank's pressure series where a Transmitter sent no reading —
/// preserved with its reason and never interpolated (GLOSSARY: Pressure gap;
/// ADR-0003).
public struct PressureGap: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var gasSupplyID: UUID
    public var sourceRecordID: UUID?
    /// Inclusive 0-based sample index of the first missing reading.
    public var startSampleIndex: Int
    /// Inclusive 0-based sample index of the last missing reading.
    public var endSampleIndex: Int
    public var reason: PressureGapReason

    public init(
        id: UUID = UUID(),
        gasSupplyID: UUID,
        sourceRecordID: UUID? = nil,
        startSampleIndex: Int,
        endSampleIndex: Int,
        reason: PressureGapReason
    ) {
        self.id = id
        self.gasSupplyID = gasSupplyID
        self.sourceRecordID = sourceRecordID
        self.startSampleIndex = startSampleIndex
        self.endSampleIndex = endSampleIndex
        self.reason = reason
    }
}

/// Surface consumption rate — gas volume per minute at the surface, evaluated
/// in a pinned unit system (GLOSSARY: SCR; ADR-0004).
///
/// `value` is full-precision in the pinned system's display unit (L/min for
/// metric, ft³/min for imperial); display rounding is owned by #35.
public struct SCR: Hashable, Sendable, Codable {
    public let value: Decimal
    public let unitSystem: UnitSystem

    public init(value: Decimal, unitSystem: UnitSystem) {
        self.value = value
        self.unitSystem = unitSystem
    }
}

/// Where a Planning SCR value came from (SPEC §5.2).
public enum PlanningSCROrigin: String, Codable, Sendable, CaseIterable {
    case gueDefault
    case recentDiveAggregate
    case override
}

/// The per-diver SCR a Gas plan is calculated with: a GUE default, an
/// aggregate of recent dives, or an Override (GLOSSARY: Planning SCR).
public struct PlanningSCR: Hashable, Sendable, Codable {
    public let scr: SCR
    public let origin: PlanningSCROrigin

    public init(scr: SCR, origin: PlanningSCROrigin) {
        self.scr = scr
        self.origin = origin
    }
}

/// Minimum Gas — the reserve required for two divers sharing gas to ascend
/// from a dive's max depth to the next gas source (GLOSSARY: Minimum Gas).
/// Values are canonical fixed-point quantities plus the pinned unit system
/// used for GUE rounding ceilings (#35).
public struct MinimumGas: Hashable, Sendable, Codable {
    public let pressure: Pressure
    public let volume: Volume?
    public let unitSystem: UnitSystem

    public init(pressure: Pressure, volume: Volume? = nil, unitSystem: UnitSystem) {
        self.pressure = pressure
        self.volume = volume
        self.unitSystem = unitSystem
    }
}

/// The share of Usable gas a plan may consume (GLOSSARY: Gas rule).
public enum GasRule: String, Codable, Sendable, CaseIterable {
    case allUsable
    case halfUsable
    case thirds
}

/// Starting fill minus Minimum Gas, of which all, half or one third may be
/// used according to the Gas rule (GLOSSARY: Usable gas).
public struct UsableGas: Hashable, Sendable, Codable {
    public let pressure: Pressure
    public let gasRule: GasRule
    public let unitSystem: UnitSystem

    public init(pressure: Pressure, gasRule: GasRule, unitSystem: UnitSystem) {
        self.pressure = pressure
        self.gasRule = gasRule
        self.unitSystem = unitSystem
    }
}

/// The mean depth of a dive or plan segment over its exposure window
/// (GLOSSARY: Average depth).
public struct AverageDepth: Hashable, Sendable, Codable {
    public let depth: Depth

    public init(depth: Depth) {
        self.depth = depth
    }
}

/// The Minimum Gas term `A`: the arithmetic mean of max depth and the next gas
/// source in ATA — not a dive's Average depth (GLOSSARY: Ascent average depth).
public struct AscentAverageDepth: Hashable, Sendable, Codable {
    public let depth: Depth

    public init(depth: Depth) {
        self.depth = depth
    }
}

/// A turn pressure paired with the Gas rule it applies to.
public struct GasRuleTurnPressure: Hashable, Sendable, Codable {
    public let gasRule: GasRule
    public let pressure: Pressure

    public init(gasRule: GasRule, pressure: Pressure) {
        self.gasRule = gasRule
        self.pressure = pressure
    }
}

/// One segment of a Gas plan.
public struct GasPlanSegment: Hashable, Sendable, Codable {
    public var maxDepth: Depth
    public var duration: DeviceDuration?
    public var averageDepth: AverageDepth?

    public init(
        maxDepth: Depth,
        duration: DeviceDuration? = nil,
        averageDepth: AverageDepth? = nil
    ) {
        self.maxDepth = maxDepth
        self.duration = duration
        self.averageDepth = averageDepth
    }
}

/// A pre-dive plan of segments, depths, times, Planning SCR, Gas rule,
/// Minimum Gas and turn pressures (GLOSSARY: Gas plan).
///
/// No Gas plans are saved in v1 (SPEC §1); this value type is the input/output
/// surface for the GUE rules (#35) and notecard table rendering.
public struct GasPlan: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public var createdAt: Date
    /// Unit system the plan is evaluated in; constants are never converted.
    public var unitSystem: UnitSystem
    public var cylinderSet: CylinderSet
    public var planningSCR: PlanningSCR
    public var gasRule: GasRule
    public var teamSize: Int
    public var minimumGas: MinimumGas?
    public var usableGas: UsableGas?
    public var turnPressures: [GasRuleTurnPressure]
    public var segments: [GasPlanSegment]

    public init(
        id: UUID = UUID(),
        createdAt: Date,
        unitSystem: UnitSystem,
        cylinderSet: CylinderSet,
        planningSCR: PlanningSCR,
        gasRule: GasRule,
        teamSize: Int = 2,
        minimumGas: MinimumGas? = nil,
        usableGas: UsableGas? = nil,
        turnPressures: [GasRuleTurnPressure] = [],
        segments: [GasPlanSegment] = []
    ) {
        self.id = id
        self.createdAt = createdAt
        self.unitSystem = unitSystem
        self.cylinderSet = cylinderSet
        self.planningSCR = planningSCR
        self.gasRule = gasRule
        self.teamSize = teamSize
        self.minimumGas = minimumGas
        self.usableGas = usableGas
        self.turnPressures = turnPressures
        self.segments = segments
    }
}
