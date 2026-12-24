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
        switch unitSystem {
        case .metric: "bar"
        case .imperial: "psi"
        }
    }

    static func depthSymbol(for unitSystem: UnitSystem) -> String {
        switch unitSystem {
        case .metric: "m"
        case .imperial: "ft"
        }
    }

    static func scrSymbol(for unitSystem: UnitSystem) -> String {
        switch unitSystem {
        case .metric: "L/min"
        case .imperial: "ft³/min"
        }
    }

    static func unitSystemName(_ unitSystem: UnitSystem) -> String {
        switch unitSystem {
        case .metric: "Metric"
        case .imperial: "Imperial"
        }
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

    /// Rated fill shown in the picker and print checklist, e.g. `200 bar`.
    var ratedFillText: String {
        "\(GasPlanFormatting.wholeNumberText(ratedFillNative)) \(pressureSymbol)"
    }

    /// Single-select picker label, e.g. `D12 (24 L) · 200 bar`.
    var pickerLabel: String {
        "\(name) · \(ratedFillText)"
    }
}

/// The cylinder-set library offered on the Gas plan screen (SPEC §6.3,
/// prototype variant 6). Options are derived from the domain cylinder presets
/// and use the pinned unit system's rated pressure.
enum GasPlanCylinderCatalog {
    private struct Definition {
        let preset: CylinderPreset
        let count: CylinderCount
        let name: String
    }

    private static let metricDefinitions: [Definition] = [
        Definition(preset: .elevenLitre, count: .single, name: "11 L"),
        Definition(preset: .twelveLitre, count: .single, name: "12 L"),
        Definition(preset: .twelveLitre, count: .doubles, name: "D12 (24 L)"),
        Definition(preset: .fifteenLitre, count: .single, name: "15 L"),
        Definition(preset: .fifteenLitre, count: .doubles, name: "D15 (30 L)"),
        Definition(preset: .al80, count: .single, name: "AL80 (11.1 L)"),
        Definition(preset: .al80, count: .doubles, name: "D80 (22.2 L)"),
        Definition(preset: .hp100, count: .single, name: "HP100 (12.9 L)"),
        Definition(preset: .hp100, count: .doubles, name: "DHP100 (25.8 L)"),
        Definition(preset: .lp104, count: .single, name: "LP104 (14.6 L)"),
        Definition(preset: .lp104, count: .doubles, name: "DLP104 (29.2 L)"),
    ]

    private static let imperialDefinitions: [Definition] = [
        Definition(preset: .al80, count: .single, name: "AL80"),
        Definition(preset: .al80, count: .doubles, name: "D80"),
        Definition(preset: .hp100, count: .single, name: "HP100"),
        Definition(preset: .hp100, count: .doubles, name: "DHP100"),
        Definition(preset: .lp85, count: .single, name: "LP85"),
        Definition(preset: .lp85, count: .doubles, name: "DLP85"),
        Definition(preset: .lp104, count: .single, name: "LP104"),
        Definition(preset: .lp104, count: .doubles, name: "DLP104"),
        Definition(preset: .al100, count: .single, name: "AL100"),
        Definition(preset: .al100, count: .doubles, name: "DAL100"),
    ]

    static func options(for unitSystem: UnitSystem) -> [GasPlanCylinderOption] {
        let definitions = unitSystem == .metric ? metricDefinitions : imperialDefinitions
        return definitions.map { definition in
            let id = "\(definition.preset.rawValue)-\(definition.count.rawValue)"
            let cylinderSet = CylinderPresetCatalog.cylinderSet(
                preset: definition.preset,
                count: definition.count,
                label: definition.name
            )
            let table = PlanningTableGenerator.generate(
                cylinderSet: cylinderSet,
                unitSystem: unitSystem,
                label: definition.name
            )
            return GasPlanCylinderOption(
                id: id,
                preset: definition.preset,
                count: definition.count,
                name: definition.name,
                unitSystem: unitSystem,
                ratedFillNative: table.ratedFillNative
            )
        }
    }

    static func defaultOptionID(for unitSystem: UnitSystem) -> String {
        switch unitSystem {
        case .metric: "\(CylinderPreset.twelveLitre.rawValue)-\(CylinderCount.doubles.rawValue)"
        case .imperial: "\(CylinderPreset.al80.rawValue)-\(CylinderCount.single.rawValue)"
        }
    }
}
