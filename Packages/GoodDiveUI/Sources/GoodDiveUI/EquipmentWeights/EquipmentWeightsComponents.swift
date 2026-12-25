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

    static func outcomeText(_ outcome: WeightCheckOutcome, unitSystem: UnitSystem) -> String {
        switch outcome {
        case let .neutral(stopDepth, reserveGas):
            var text = "Neutral"
            if let stopDepth {
                text += " at \(DiveDisplayFormat.depth(stopDepth, in: unitSystem))"
            }
            if let reserveGas {
                text += " with \(DiveDisplayFormat.pressure(reserveGas, in: unitSystem))"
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
