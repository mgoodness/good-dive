import Foundation

/// Named gas-mix presets and the GUE 2021 standard-gas reference.
public enum GasMixCategory: String, Codable, Sendable, CaseIterable {
    case recreational
    case decompression
    case triox
    case trimix
    case custom
}

public extension GasMix {
    /// Triox is GUE's term for a helium-based gas with at least 21% O₂ and
    /// some helium.
    var isTriox: Bool {
        oxygenPercent >= 21 && heliumPercent > 0
    }
}

public struct GasMixDefinition: Hashable, Sendable, Codable {
    public let preset: GasMixPreset
    public let name: String
    public let mix: GasMix
    public let category: GasMixCategory
    public let isGUEStandard: Bool

    public init(
        preset: GasMixPreset,
        name: String,
        mix: GasMix,
        category: GasMixCategory,
        isGUEStandard: Bool
    ) {
        self.preset = preset
        self.name = name
        self.mix = mix
        self.category = category
        self.isGUEStandard = isGUEStandard
    }
}

/// The GUE gas-mix presets from SPEC §2.2 / §5.3.
public enum GasMixCatalog {
    public static let definitions: [GasMixDefinition] = [
        GasMixDefinition(
            preset: .air,
            name: "Air",
            mix: GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air),
            category: .recreational,
            isGUEStandard: false
        ),
        GasMixDefinition(
            preset: .nx32,
            name: "NX32",
            mix: GasMix(oxygenPercent: 32, heliumPercent: 0, preset: .nx32),
            category: .recreational,
            isGUEStandard: true
        ),
        GasMixDefinition(
            preset: .triox30_30,
            name: "Triox 30/30",
            mix: GasMix(oxygenPercent: 30, heliumPercent: 30, preset: .triox30_30),
            category: .triox,
            isGUEStandard: true
        ),
        GasMixDefinition(
            preset: .normoxicTriox21_35,
            name: "21/35 (Triox)",
            mix: GasMix(oxygenPercent: 21, heliumPercent: 35, preset: .normoxicTriox21_35),
            category: .triox,
            isGUEStandard: true
        ),
        GasMixDefinition(
            preset: .mix18_45,
            name: "18/45",
            mix: GasMix(oxygenPercent: 18, heliumPercent: 45, preset: .mix18_45),
            category: .trimix,
            isGUEStandard: true
        ),
        GasMixDefinition(
            preset: .mix15_55,
            name: "15/55",
            mix: GasMix(oxygenPercent: 15, heliumPercent: 55, preset: .mix15_55),
            category: .trimix,
            isGUEStandard: true
        ),
        GasMixDefinition(
            preset: .mix12_65,
            name: "12/65",
            mix: GasMix(oxygenPercent: 12, heliumPercent: 65, preset: .mix12_65),
            category: .trimix,
            isGUEStandard: true
        ),
        GasMixDefinition(
            preset: .deco50,
            name: "50%",
            mix: GasMix(oxygenPercent: 50, heliumPercent: 0, preset: .deco50),
            category: .decompression,
            isGUEStandard: true
        ),
        GasMixDefinition(
            preset: .oxygen,
            name: "O₂",
            mix: GasMix(oxygenPercent: 100, heliumPercent: 0, preset: .oxygen),
            category: .decompression,
            isGUEStandard: true
        ),
    ]

    public static let defaultRecreationalPreset: GasMixPreset = .nx32

    public static func definition(for preset: GasMixPreset) -> GasMixDefinition? {
        definitions.first { $0.preset == preset }
    }

    public static func mix(for preset: GasMixPreset) -> GasMix? {
        definition(for: preset)?.mix
    }

    /// Returns the matching preset for a composition, or `.custom` for
    /// arbitrary mixes. EAN36 deliberately has no standard GUE preset.
    public static func preset(matching mix: GasMix) -> GasMixPreset {
        if let match = definitions.first(where: {
            $0.mix.oxygenPercent == mix.oxygenPercent && $0.mix.heliumPercent == mix.heliumPercent
        }) {
            return match.preset
        }
        return .custom
    }
}

/// One row of the GUE 2021 standard-gas reference table (SPEC §5.3).
public struct GUEStandardGas: Hashable, Sendable, Codable {
    public let minimumDepthMetres: Int
    public let maximumDepthMetres: Int
    public let minimumDepthFeet: Int
    public let maximumDepthFeet: Int
    public let mix: GasMix
    public let maximumPO2Bar: Decimal
    public let endMetres: Int
    public let endFeet: Int
    public let category: GasMixCategory

    public init(
        minimumDepthMetres: Int,
        maximumDepthMetres: Int,
        minimumDepthFeet: Int,
        maximumDepthFeet: Int,
        mix: GasMix,
        maximumPO2Bar: Decimal,
        endMetres: Int,
        endFeet: Int,
        category: GasMixCategory
    ) {
        self.minimumDepthMetres = minimumDepthMetres
        self.maximumDepthMetres = maximumDepthMetres
        self.minimumDepthFeet = minimumDepthFeet
        self.maximumDepthFeet = maximumDepthFeet
        self.mix = mix
        self.maximumPO2Bar = maximumPO2Bar
        self.endMetres = endMetres
        self.endFeet = endFeet
        self.category = category
    }
}

public enum GUEStandardGases {
    /// GUE's 2021 standard bottom-gas table.
    public static let table2021: [GUEStandardGas] = [
        GUEStandardGas(
            minimumDepthMetres: 0,
            maximumDepthMetres: 30,
            minimumDepthFeet: 0,
            maximumDepthFeet: 100,
            mix: GasMix(oxygenPercent: 32, heliumPercent: 0, preset: .nx32),
            maximumPO2Bar: Decimal(string: "1.28")!,
            endMetres: 30,
            endFeet: 100,
            category: .recreational
        ),
        GUEStandardGas(
            minimumDepthMetres: 30,
            maximumDepthMetres: 45,
            minimumDepthFeet: 100,
            maximumDepthFeet: 150,
            mix: GasMix(oxygenPercent: 21, heliumPercent: 35, preset: .normoxicTriox21_35),
            maximumPO2Bar: Decimal(string: "1.15")!,
            endMetres: 27,
            endFeet: 90,
            category: .triox
        ),
        GUEStandardGas(
            minimumDepthMetres: 45,
            maximumDepthMetres: 60,
            minimumDepthFeet: 150,
            maximumDepthFeet: 200,
            mix: GasMix(oxygenPercent: 18, heliumPercent: 45, preset: .mix18_45),
            maximumPO2Bar: Decimal(string: "1.26")!,
            endMetres: 28,
            endFeet: 85,
            category: .trimix
        ),
        GUEStandardGas(
            minimumDepthMetres: 60,
            maximumDepthMetres: 75,
            minimumDepthFeet: 200,
            maximumDepthFeet: 250,
            mix: GasMix(oxygenPercent: 15, heliumPercent: 55, preset: .mix15_55),
            maximumPO2Bar: Decimal(string: "1.27")!,
            endMetres: 22,
            endFeet: 73,
            category: .trimix
        ),
        GUEStandardGas(
            minimumDepthMetres: 75,
            maximumDepthMetres: 92,
            minimumDepthFeet: 250,
            maximumDepthFeet: 300,
            mix: GasMix(oxygenPercent: 12, heliumPercent: 65, preset: .mix12_65),
            maximumPO2Bar: Decimal(string: "1.22")!,
            endMetres: 20,
            endFeet: 64,
            category: .trimix
        ),
    ]
}
