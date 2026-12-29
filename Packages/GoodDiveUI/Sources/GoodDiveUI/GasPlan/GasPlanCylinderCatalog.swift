import Foundation
import GoodDiveDomain

/// Formatting helpers shared by the Gas plan screen, view model and notecard
/// renderer.
enum GasPlanFormatting {
    static func wholeNumberText(_ value: Decimal) -> String {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }

    static func compactDecimalText(_ value: Decimal) -> String {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 3, .plain)
        let text = NSDecimalNumber(decimal: rounded).stringValue
        if text.contains(".") {
            var trimmed = text
            while trimmed.hasSuffix("0") {
                trimmed.removeLast()
            }
            if trimmed.hasSuffix(".") {
                trimmed.removeLast()
            }
            return trimmed
        }
        return text
    }

    static func pressureSymbol(for unitSystem: UnitSystem) -> String {
        unitSystem.pressureUnit.symbol
    }

    /// Whole-number pressure text such as `200 bar` or `3000 psi`.
    static func pressureText(_ nativePressure: Decimal, unitSystem: UnitSystem) -> String {
        "\(wholeNumberText(nativePressure)) \(pressureSymbol(for: unitSystem))"
    }

    static func depthSymbol(for unitSystem: UnitSystem) -> String {
        unitSystem.depthUnit.symbol
    }

    static func scrSymbol(for unitSystem: UnitSystem) -> String {
        unitSystem.scrUnitSymbol
    }

    static func unitSystemName(_ unitSystem: UnitSystem) -> String {
        switch unitSystem {
        case .metric: "Metric"
        case .imperial: "Imperial"
        }
    }

    /// Gas plan selector label: `<Name> · <volume>@<pressure>` where the name
    /// omits any volume parenthetical and the volume follows the tank-volume
    /// display convention (metric water capacity in litres, imperial nominal
    /// gas volume in cubic feet; doubles double the volume).
    static func cylinderSetSelectorLabel(
        preset: CylinderPreset,
        count: CylinderCount,
        unitSystem: UnitSystem,
        pressureNative: Decimal
    ) -> String {
        let name = CylinderPresetCatalog.baseName(preset: preset, count: count)
        let volume = DiveDisplayFormat.tankVolume(
            CylinderPresetCatalog.cylinder(for: preset),
            count: count,
            in: unitSystem
        )
        let pressure = pressureText(pressureNative, unitSystem: unitSystem)
        if name == volume {
            return "\(name)@\(pressure)"
        }
        return "\(name) · \(volume)@\(pressure)"
    }
}

/// One selectable cylinder set on the Gas plan screen and in the print dialog.
struct GasPlanCylinderOption: Identifiable, Hashable, Sendable {
    let id: String
    let preset: CylinderPreset
    let count: CylinderCount
    let name: String
    let unitSystem: UnitSystem
    let ratedFillNative: Decimal

    var cylinderSet: CylinderSet {
        CylinderPresetCatalog.cylinderSet(
            preset: preset,
            count: count,
            label: name
        )
    }

    var pressureSymbol: String {
        GasPlanFormatting.pressureSymbol(for: unitSystem)
    }

    /// Bare Name portion of the selector label, e.g. `D12` or `AL80`.
    var selectorName: String {
        CylinderPresetCatalog.baseName(preset: preset, count: count)
    }

    /// Unit-appropriate tank volume for the selector label: metric water
    /// capacity in litres, imperial nominal gas volume in cubic feet, doubled
    /// for doubles (ADR-0009).
    var selectorVolumeText: String {
        DiveDisplayFormat.tankVolume(cylinderSet.cylinder, count: count, in: unitSystem)
    }

    /// Rated fill shown in the print checklist, e.g. `200 bar`.
    var ratedFillText: String {
        GasPlanFormatting.pressureText(ratedFillNative, unitSystem: unitSystem)
    }

    /// Single-select picker label, e.g. `D12 · 24 L@200 bar`.
    var pickerLabel: String {
        GasPlanFormatting.cylinderSetSelectorLabel(
            preset: preset,
            count: count,
            unitSystem: unitSystem,
            pressureNative: ratedFillNative
        )
    }

    /// Readable VoiceOver form of the picker label including name, volume and
    /// rated pressure, without repeating a volume that is already the name.
    var accessibilityLabel: String {
        let parts =
            selectorName == selectorVolumeText
            ? [selectorName, ratedFillText]
            : [selectorName, selectorVolumeText, ratedFillText]
        return parts.joined(separator: ", ")
    }
}

/// The cylinder-set library offered on the Gas plan screen (SPEC §6.3,
/// prototype variant 6). Options are derived from the domain cylinder presets
/// and use the pinned unit system's rated pressure.
enum GasPlanCylinderCatalog {
    private struct Definition {
        let preset: CylinderPreset
        let count: CylinderCount
    }

    private static let metricDefinitions: [Definition] = [
        Definition(preset: .elevenLitre, count: .single),
        Definition(preset: .twelveLitre, count: .single),
        Definition(preset: .twelveLitre, count: .doubles),
        Definition(preset: .fifteenLitre, count: .single),
        Definition(preset: .fifteenLitre, count: .doubles),
        Definition(preset: .al80, count: .single),
        Definition(preset: .al80, count: .doubles),
        Definition(preset: .hp100, count: .single),
        Definition(preset: .hp100, count: .doubles),
        Definition(preset: .lp104, count: .single),
        Definition(preset: .lp104, count: .doubles),
    ]

    private static let imperialDefinitions: [Definition] = [
        Definition(preset: .al80, count: .single),
        Definition(preset: .al80, count: .doubles),
        Definition(preset: .hp100, count: .single),
        Definition(preset: .hp100, count: .doubles),
        Definition(preset: .lp85, count: .single),
        Definition(preset: .lp85, count: .doubles),
        Definition(preset: .lp104, count: .single),
        Definition(preset: .lp104, count: .doubles),
        Definition(preset: .al100, count: .single),
        Definition(preset: .al100, count: .doubles),
    ]

    static func options(for unitSystem: UnitSystem) -> [GasPlanCylinderOption] {
        let definitions = unitSystem == .metric ? metricDefinitions : imperialDefinitions
        return definitions.map { definition in
            let id = optionID(
                preset: definition.preset,
                count: definition.count
            )
            let name = CylinderPresetCatalog.label(
                preset: definition.preset,
                count: definition.count,
                unitSystem: unitSystem
            )
            let cylinderSet = CylinderPresetCatalog.cylinderSet(
                preset: definition.preset,
                count: definition.count,
                label: name
            )
            let table = PlanningTableGenerator.generate(
                cylinderSet: cylinderSet,
                unitSystem: unitSystem,
                label: name
            )
            return GasPlanCylinderOption(
                id: id,
                preset: definition.preset,
                count: definition.count,
                name: name,
                unitSystem: unitSystem,
                ratedFillNative: table.ratedFillNative
            )
        }
    }

    static func optionID(preset: CylinderPreset, count: CylinderCount) -> String {
        "\(preset.rawValue)-\(count.rawValue)"
    }

    static func defaultOptionID(for unitSystem: UnitSystem) -> String {
        switch unitSystem {
        case .metric: optionID(preset: .twelveLitre, count: .doubles)
        case .imperial: optionID(preset: .al80, count: .single)
        }
    }

    /// The explicitly configured default cylinder's option ID when the unit
    /// system's already-built catalog offers it; otherwise the existing
    /// unit-based default. A nil `defaultCylinder` means the user has not made
    /// an explicit choice, so legacy installs keep the unit-based default
    /// (metric D12 (24 L), imperial AL80) until they pick one in Settings.
    static func initialOptionID(
        for unitSystem: UnitSystem,
        options: [GasPlanCylinderOption],
        defaultCylinder: DefaultCylinder?
    ) -> String {
        guard let defaultCylinder else {
            return defaultOptionID(for: unitSystem)
        }
        let candidate = optionID(
            preset: defaultCylinder.preset,
            count: defaultCylinder.count
        )
        return options.contains { $0.id == candidate }
            ? candidate
            : defaultOptionID(for: unitSystem)
    }
}
