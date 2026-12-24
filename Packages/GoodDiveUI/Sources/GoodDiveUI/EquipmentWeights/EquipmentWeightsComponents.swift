import SwiftUI
import GoodDiveDomain

struct EquipmentCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(title: String = "", @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty {
                Text(title)
                    .font(.headline)
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.secondary.opacity(0.08))
        )
    }
}

struct EquipmentInfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .multilineTextAlignment(.trailing)
        }
        .font(.callout)
    }
}

enum EquipmentWeightsDisplay {
    static func configurationSummary(_ configuration: EquipmentConfiguration) -> String {
        var parts: [String] = []
        if let cylinderSet = configuration.cylinderSet {
            let prefix = cylinderSet.count == .doubles ? "2× " : ""
            parts.append("\(prefix)\(cylinderSet.cylinder.name)")
        }
        if let suit = configuration.exposureSuit {
            switch suit.kind {
            case .wetsuit:
                parts.append("wetsuit \(suit.thicknessMillimetres.map { "\($0) mm" } ?? "?")")
            case .drysuit:
                if let undergarment = suit.undergarment?.name, !undergarment.isEmpty {
                    parts.append("drysuit + \(undergarment)")
                } else {
                    parts.append("drysuit")
                }
            }
        }
        if let rig = configuration.rig {
            if let material = rig.backplateMaterial {
                switch material {
                case .stainlessSteel: parts.append("steel plate")
                case .aluminium: parts.append("aluminium plate")
                }
            } else if let name = rig.name, !name.isEmpty {
                parts.append(name)
            }
        }
        if !configuration.accessories.isEmpty {
            parts.append(
                "\(configuration.accessories.count) \(configuration.accessories.count == 1 ? "accessory" : "accessories")"
            )
        }
        return parts.isEmpty ? "No components" : parts.joined(separator: " · ")
    }

    static func cylinderPresetTitle(_ preset: CylinderPreset) -> String {
        switch preset {
        case .al80: return "AL80"
        case .al100: return "AL100"
        case .hp100: return "HP100"
        case .lp85: return "LP85"
        case .lp104: return "LP104"
        case .elevenLitre: return "11 L"
        case .twelveLitre: return "12 L"
        case .fifteenLitre: return "15 L"
        case .custom: return "Custom"
        }
    }

    static func outcomeText(_ outcome: WeightCheckOutcome, unitSystem: UnitSystem) -> String {
        switch outcome {
        case let .neutral(stopDepth, reserveGas):
            var text = "Neutral"
            if let stopDepth {
                let depth = UnitConversion.value(of: stopDepth, in: unitSystem.depthUnit)
                let unit = unitSystem == .metric ? "m" : "ft"
                text += " at \(WeightPresentationFormatting.valueText(depth, unitSystem: unitSystem, fractionDigits: 1)) \(unit)"
            }
            if let reserveGas {
                let pressure = UnitConversion.value(of: reserveGas, in: unitSystem.pressureUnit)
                let unit = unitSystem == .metric ? "bar" : "psi"
                text += " with \(WeightPresentationFormatting.valueText(pressure, unitSystem: unitSystem, fractionDigits: 0)) \(unit)"
            }
            return text
        case let .overweighted(amount):
            return "Overweighted by \(WeightPresentationFormatting.mass(amount, in: unitSystem, increment: 0.1))"
        case let .underweighted(amount):
            return "Underweighted by \(WeightPresentationFormatting.mass(amount, in: unitSystem, increment: 0.1))"
        }
    }

    static func diveTitle(_ dive: Dive) -> String {
        if let name = dive.name, !name.isEmpty {
            return name
        }
        if let number = dive.diveNumber {
            return "Dive #\(number)"
        }
        if let startTime = dive.startTime {
            return "Dive \(WeightPresentationFormatting.date(startTime))"
        }
        return "Dive \(dive.id.uuidString.prefix(8))"
    }
}
