import Foundation

/// The published cylinder presets (SPEC §2.2) and GUE tank-factor derivation.
public enum CylinderPresetCatalog {
    public static let presetOrder: [CylinderPreset] = [
        .al80,
        .al100,
        .hp100,
        .lp85,
        .lp104,
        .elevenLitre,
        .twelveLitre,
        .fifteenLitre,
    ]

    public static func cylinder(for preset: CylinderPreset) -> Cylinder {
        switch preset {
        case .al80:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a0")!,
                name: "AL80",
                waterCapacity: Volume(millilitres: 11_100),
                ratedPressure: UnitConversion.pressure(Decimal(3_000), in: .psi),
                nominalGasVolume: UnitConversion.volume(Decimal(80), in: .cubicFeet),
                preset: .al80,
                gueTankFactor: GUETankFactor(hundredths: 250)
            )
        case .al100:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a1")!,
                name: "AL100",
                waterCapacity: Volume(millilitres: 13_200),
                ratedPressure: UnitConversion.pressure(Decimal(3_300), in: .psi),
                nominalGasVolume: UnitConversion.volume(Decimal(100), in: .cubicFeet),
                preset: .al100,
                gueTankFactor: nil
            )
        case .hp100:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a2")!,
                name: "HP100",
                waterCapacity: Volume(millilitres: 12_900),
                ratedPressure: UnitConversion.pressure(Decimal(3_442), in: .psi),
                nominalGasVolume: UnitConversion.volume(Decimal(100), in: .cubicFeet),
                preset: .hp100,
                gueTankFactor: GUETankFactor(hundredths: 300)
            )
        case .lp85:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a3")!,
                name: "LP85",
                waterCapacity: Volume(millilitres: 13_200),
                ratedPressure: UnitConversion.pressure(Decimal(2_640), in: .psi),
                nominalGasVolume: UnitConversion.volume(Decimal(85), in: .cubicFeet),
                preset: .lp85,
                gueTankFactor: nil
            )
        case .lp104:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a4")!,
                name: "LP104",
                waterCapacity: Volume(millilitres: 14_600),
                ratedPressure: UnitConversion.pressure(Decimal(2_640), in: .psi),
                nominalGasVolume: UnitConversion.volume(Decimal(104), in: .cubicFeet),
                preset: .lp104,
                gueTankFactor: GUETankFactor(hundredths: 400)
            )
        case .elevenLitre:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a5")!,
                name: "11 L",
                waterCapacity: Volume(millilitres: 11_000),
                ratedPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                nominalGasVolume: Volume(millilitres: 2_200_000),
                preset: .elevenLitre,
                gueTankFactor: nil
            )
        case .twelveLitre:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a6")!,
                name: "12 L",
                waterCapacity: Volume(millilitres: 12_000),
                ratedPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                nominalGasVolume: Volume(millilitres: 2_400_000),
                preset: .twelveLitre,
                gueTankFactor: nil
            )
        case .fifteenLitre:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000a7")!,
                name: "15 L",
                waterCapacity: Volume(millilitres: 15_000),
                ratedPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                nominalGasVolume: Volume(millilitres: 3_000_000),
                preset: .fifteenLitre,
                gueTankFactor: nil
            )
        case .custom:
            return Cylinder(
                id: UUID(uuidString: "00000000-0000-4000-8000-0000000000ff")!,
                name: "Custom",
                waterCapacity: Volume(millilitres: 12_000),
                ratedPressure: UnitConversion.pressure(Decimal(200), in: .bar),
                nominalGasVolume: nil,
                preset: .custom,
                gueTankFactor: nil
            )
        }
    }

    /// Resolves a tank label/name (for example "AL80", "HP 100", "12 L") to a
    /// published preset when identifiable; generic computer labels like "T1"
    /// return nil.
    public static func preset(matchingName name: String?) -> CylinderPreset? {
        guard let name else { return nil }
        let normalized =
            name
            .lowercased()
            .filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
        guard !normalized.isEmpty else { return nil }
        let aliases: [CylinderPreset: Set<String>] = [
            .al80: ["al80", "80"],
            .al100: ["al100", "100"],
            .hp100: ["hp100"],
            .lp85: ["lp85", "85"],
            .lp104: ["lp104", "104"],
            .elevenLitre: ["11l", "11"],
            .twelveLitre: ["12l", "12"],
            .fifteenLitre: ["15l", "15"],
        ]
        for preset in presetOrder {
            let candidate = cylinder(for: preset)
                .name
                .lowercased()
                .filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
            if normalized == candidate || aliases[preset]?.contains(normalized) == true {
                return preset
            }
        }
        return nil
    }

    public static func cylinderSet(
        preset: CylinderPreset,
        count: CylinderCount = .single,
        label: String? = nil,
        valveConfiguration: ValveConfiguration = ValveConfiguration(connection: .din)
    ) -> CylinderSet {
        CylinderSet(
            label: label ?? cylinder(for: preset).name,
            cylinder: cylinder(for: preset),
            count: count,
            valveConfiguration: valveConfiguration
        )
    }

    /// The cylinder's nominal gas volume at rated pressure: the stored value
    /// when present, otherwise the ideal-gas volume derived from water capacity
    /// and rated pressure (water capacity × rated pressure). Nil when a
    /// custom cylinder has non-positive water capacity or rated pressure.
    public static func resolvedNominalGasVolume(for cylinder: Cylinder) -> Volume? {
        if let nominal = cylinder.nominalGasVolume {
            return nominal
        }
        guard cylinder.waterCapacity.millilitres > 0,
            cylinder.ratedPressure.millibars > 0
        else {
            return nil
        }
        let waterLitres = Decimal(cylinder.waterCapacity.millilitres) / Decimal(1_000)
        let ratedBar = Decimal(cylinder.ratedPressure.millibars) / Decimal(1_000)
        return UnitConversion.volume(waterLitres * ratedBar, in: .litres)
    }

    /// Display-rounded nominal gas volume in cubic feet for a cylinder set,
    /// doubled for doubles before rounding. Nil when no nominal gas volume can
    /// be resolved.
    public static func nominalGasVolumeCubicFeet(
        for cylinder: Cylinder,
        count: CylinderCount = .single
    ) -> Decimal? {
        guard let nominal = resolvedNominalGasVolume(for: cylinder) else { return nil }
        let total = Volume(millilitres: nominal.millilitres * Int64(count.cylinderCount))
        return UnitConversion.displayVolume(
            total,
            in: .cubicFeet,
            roundingIncrement: Decimal(1)
        )
    }

    /// Imperial tank-volume text (nominal gas volume in ft³) shared by
    /// cylinder labels and tank-volume displays; `—` when unknown.
    public static func tankGasVolumeText(
        for cylinder: Cylinder,
        count: CylinderCount = .single
    ) -> String {
        guard let value = nominalGasVolumeCubicFeet(for: cylinder, count: count) else {
            return "—"
        }
        return "\(wholeNumberText(value)) ft³"
    }

    private static func wholeNumberText(_ value: Decimal) -> String {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        let text = NSDecimalNumber(decimal: rounded).stringValue
        return text == "-0" ? "0" : text
    }

    /// The stored GUE rounded tank factor when GUE publishes one, otherwise
    /// the factor derived from rated ft³ ÷ rated psi × 100, rounded to the
    /// hundredths grid of `GUETankFactor`.
    public static func gueTankFactor(for cylinder: Cylinder) -> GUETankFactor {
        if let stored = cylinder.gueTankFactor {
            return stored
        }
        let hundredths = (exactTankFactorRational(for: cylinder) * Rational(100)).rounded()
        return GUETankFactor(hundredths: Int(hundredths))
    }

    /// The exact derived tank factor from rated ft³ ÷ rated psi × 100.
    public static func exactTankFactor(for cylinder: Cylinder) -> Decimal {
        exactTankFactorRational(for: cylinder).decimal
    }

    static func exactTankFactorRational(for cylinder: Cylinder) -> Rational {
        let nominalFt3: Rational
        if let nominal = cylinder.nominalGasVolume {
            nominalFt3 = GUENativeUnits.volumeCubicFeet(nominal)
        } else {
            let ratedBar = GUENativeUnits.pressure(cylinder.ratedPressure, unitSystem: .metric)
            let waterL = GUENativeUnits.volumeLitres(cylinder.waterCapacity)
            let litres = ratedBar * waterL
            nominalFt3 = (litres / GUENativeUnits.millilitresPerCubicFoot) * Rational(1_000)
        }
        let ratedPsi = GUENativeUnits.pressure(cylinder.ratedPressure, unitSystem: .imperial)
        return (nominalFt3 / ratedPsi) * Rational(100)
    }

    public static func tankFactor(for cylinderSet: CylinderSet) -> GUETankFactor {
        let single = gueTankFactor(for: cylinderSet.cylinder)
        return GUETankFactor(hundredths: single.hundredths * cylinderSet.count.cylinderCount)
    }

    public static func fillPressure(for cylinderSet: CylinderSet) -> Pressure {
        cylinderSet.cylinder.ratedPressure
    }

    // MARK: Display naming

    private enum VolumeSuffix {
        case none
        case unitSystemVolume
        case alwaysLitres
    }

    private struct PresetNaming {
        let singleName: String
        let doublesName: String
        let singleSuffix: VolumeSuffix
        let doublesSuffix: VolumeSuffix
    }

    /// Single source for Cylinder preset display naming across Settings, Dive
    /// detail and the Gas plan catalog. Adding a preset edits one table.
    private static func naming(for preset: CylinderPreset) -> PresetNaming {
        switch preset {
        case .al80:
            return PresetNaming(
                singleName: "AL80", doublesName: "D80",
                singleSuffix: .unitSystemVolume, doublesSuffix: .unitSystemVolume
            )
        case .al100:
            return PresetNaming(
                singleName: "AL100", doublesName: "DAL100",
                singleSuffix: .unitSystemVolume, doublesSuffix: .unitSystemVolume
            )
        case .hp100:
            return PresetNaming(
                singleName: "HP100", doublesName: "DHP100",
                singleSuffix: .unitSystemVolume, doublesSuffix: .unitSystemVolume
            )
        case .lp85:
            return PresetNaming(
                singleName: "LP85", doublesName: "DLP85",
                singleSuffix: .unitSystemVolume, doublesSuffix: .unitSystemVolume
            )
        case .lp104:
            return PresetNaming(
                singleName: "LP104", doublesName: "DLP104",
                singleSuffix: .unitSystemVolume, doublesSuffix: .unitSystemVolume
            )
        case .elevenLitre:
            return PresetNaming(
                singleName: "11 L", doublesName: "D11",
                singleSuffix: .none, doublesSuffix: .alwaysLitres
            )
        case .twelveLitre:
            return PresetNaming(
                singleName: "12 L", doublesName: "D12",
                singleSuffix: .none, doublesSuffix: .alwaysLitres
            )
        case .fifteenLitre:
            return PresetNaming(
                singleName: "15 L", doublesName: "D15",
                singleSuffix: .none, doublesSuffix: .alwaysLitres
            )
        case .custom:
            return PresetNaming(
                singleName: "Custom", doublesName: "2× Custom",
                singleSuffix: .none, doublesSuffix: .none
            )
        }
    }

    /// Picker title for a bare Cylinder preset (single, no volume suffix).
    public static func presetTitle(_ preset: CylinderPreset) -> String {
        naming(for: preset).singleName
    }

    /// Bare preset name for a single or doubles set, without any volume
    /// parenthetical. Used where the volume is shown separately (for example
    /// the Gas plan selector label).
    public static func baseName(
        preset: CylinderPreset,
        count: CylinderCount
    ) -> String {
        let naming = naming(for: preset)
        return count == .doubles ? naming.doublesName : naming.singleName
    }

    /// Consistent display label for a Cylinder preset plus single/doubles count.
    public static func label(
        preset: CylinderPreset,
        count: CylinderCount,
        unitSystem: UnitSystem
    ) -> String {
        let naming = naming(for: preset)
        let name = baseName(preset: preset, count: count)
        let suffix = count == .doubles ? naming.doublesSuffix : naming.singleSuffix
        switch suffix {
        case .none:
            return name
        case .alwaysLitres:
            return "\(name) (\(litreText(for: preset, count: count)) L)"
        case .unitSystemVolume:
            switch unitSystem {
            case .metric:
                return "\(name) (\(litreText(for: preset, count: count)) L)"
            case .imperial:
                return "\(name) (\(tankGasVolumeText(for: cylinder(for: preset), count: count)))"
            }
        }
    }

    private static func litreText(for preset: CylinderPreset, count: CylinderCount) -> String {
        let totalMillilitres =
            cylinder(for: preset).waterCapacity.millilitres
            * Int64(count.cylinderCount)
        var source = Decimal(totalMillilitres) / Decimal(1_000)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 1, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }
}
