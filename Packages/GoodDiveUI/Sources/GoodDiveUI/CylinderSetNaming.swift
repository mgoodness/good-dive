import Foundation
import GoodDiveDomain

/// Consistent display labels for a Cylinder preset plus single/doubles count,
/// shared by the default-cylinder picker, Dive detail's add action and the Gas
/// plan cylinder-set catalog (SPEC §2.2, §6.3).
enum CylinderSetNaming {
    static func label(
        preset: CylinderPreset,
        count: CylinderCount,
        unitSystem: UnitSystem
    ) -> String {
        switch preset {
        case .elevenLitre:
            return count == .doubles ? "D11 (22 L)" : "11 L"
        case .twelveLitre:
            return count == .doubles ? "D12 (24 L)" : "12 L"
        case .fifteenLitre:
            return count == .doubles ? "D15 (30 L)" : "15 L"
        case .al80, .al100, .hp100, .lp85, .lp104:
            let cylinder = CylinderPresetCatalog.cylinder(for: preset)
            let name: String
            if count == .doubles {
                name = doublesName(for: preset)
            } else {
                name = cylinder.name
            }
            guard unitSystem == .metric else { return name }
            let totalMillilitres = cylinder.waterCapacity.millilitres * Int64(count.cylinderCount)
            return "\(name) (\(litreText(totalMillilitres)) L)"
        case .custom:
            let cylinder = CylinderPresetCatalog.cylinder(for: preset)
            return count == .doubles ? "2× \(cylinder.name)" : cylinder.name
        }
    }

    private static func doublesName(for preset: CylinderPreset) -> String {
        switch preset {
        case .al80: return "D80"
        case .al100: return "DAL100"
        case .hp100: return "DHP100"
        case .lp85: return "DLP85"
        case .lp104: return "DLP104"
        case .elevenLitre: return "D11"
        case .twelveLitre: return "D12"
        case .fifteenLitre: return "D15"
        case .custom: return "Custom"
        }
    }

    private static func litreText(_ millilitres: Int64) -> String {
        var source = Decimal(millilitres) / Decimal(1_000)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 1, .plain)
        return NSDecimalNumber(decimal: rounded).stringValue
    }
}
