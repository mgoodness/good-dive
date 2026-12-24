import SwiftUI
import GoodDiveDomain

/// Reusable rendering of a `WeightRecommendationPresentation` for both the
/// recommendation card and the offline pre-dive lookup panel.
///
/// Recommendations are in-app only; there is deliberately no print or share
/// control (SPEC §2.3; issue #21 §3).
struct WeightRecommendationBodyView: View {
    let presentation: WeightRecommendationPresentation
    let onChooseDisagreement: ((Mass) -> Void)?
    let onApplyOverride: ((Mass) -> Void)?
    let onClearOverride: (() -> Void)?

    @State private var overrideInput: String = ""

    init(
        presentation: WeightRecommendationPresentation,
        onChooseDisagreement: ((Mass) -> Void)? = nil,
        onApplyOverride: ((Mass) -> Void)? = nil,
        onClearOverride: (() -> Void)? = nil
    ) {
        self.presentation = presentation
        self.onChooseDisagreement = onChooseDisagreement
        self.onApplyOverride = onApplyOverride
        self.onClearOverride = onClearOverride
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(presentation.headline)
                    .font(.largeTitle.bold())
                if let statusTitle = presentation.statusTitle {
                    Text(statusTitle)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.18)))
                        .foregroundStyle(.orange)
                }
            }

            if let detail = presentation.detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            if let overrideText = presentation.overrideText {
                Text(overrideText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let basisText = presentation.basisText {
                Text(basisText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let distributionSummary = presentation.distributionSummary {
                EquipmentInfoRow(label: "Distribution", value: distributionSummary)
            }

            if !presentation.contributingChecks.isEmpty {
                Text("Contributing checks")
                    .font(.subheadline.weight(.semibold))
                ForEach(presentation.contributingChecks) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(row.weightText)
                                .font(.callout.weight(.semibold))
                            if let statusText = row.statusText {
                                Text(statusText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(row.detailText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !presentation.deltaRows.isEmpty {
                Text("Deltas")
                    .font(.subheadline.weight(.semibold))
                ForEach(presentation.deltaRows) { row in
                    EquipmentInfoRow(label: row.label, value: row.valueText)
                }
            }

            if let unknownComponentsText = presentation.unknownComponentsText {
                Text("Unknown components: \(unknownComponentsText)")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            if !presentation.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(presentation.warnings, id: \.self) { warning in
                        Text(warning)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }

            if !presentation.prompts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Next steps")
                        .font(.subheadline.weight(.semibold))
                    ForEach(presentation.prompts, id: \.self) { prompt in
                        Text("• \(prompt)")
                            .font(.callout)
                    }
                }
            }

            if let disagreement = presentation.disagreement {
                VStack(alignment: .leading, spacing: 6) {
                    Text(disagreement.message)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.orange)
                    if let onChooseDisagreement {
                        HStack(spacing: 8) {
                            ForEach(disagreement.choices) { choice in
                                Button(choice.weightText) {
                                    onChooseDisagreement(choice.mass)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    } else {
                        Text(disagreement.choices.map(\.weightText).joined(separator: " · "))
                            .font(.callout)
                    }
                }
            }

            if let onApplyOverride {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Override recommendation")
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 8) {
                        TextField("Weight", text: $overrideInput)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 160)
                        Text(WeightPresentationFormatting.massUnit(presentation.unitSystem))
                            .foregroundStyle(.secondary)
                        Button("Apply override") {
                            if let mass = parsedOverrideMass() {
                                onApplyOverride(mass)
                                overrideInput = ""
                            }
                        }
                        .disabled(parsedOverrideMass() == nil)
                        if presentation.overrideText != nil, let onClearOverride {
                            Button("Clear override") {
                                onClearOverride()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }

            Text("In-app only — no print output.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func parsedOverrideMass() -> Mass? {
        let trimmed = overrideInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
            value > 0
        else {
            return nil
        }
        return UnitConversion.mass(value, in: presentation.unitSystem.massUnit)
    }
}
