import SwiftUI
import GoodDiveDomain

struct EquipmentAndWeightsContent: View {
    @State private var model: EquipmentWeightsViewModel
    @Environment(AppShellViewModel.self) private var shell

    init(store: any GoodDiveStore) {
        _model = State(initialValue: EquipmentWeightsViewModel(store: store))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !model.isLoaded {
                    ProgressView()
                        .padding(.top, 12)
                } else {
                    if let errorMessage = model.errorMessage {
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }

                    EquipmentConfigurationSection(model: model)
                    WeightRecommendationSection(model: model)
                    WeightChecksSection(model: model)
                    WeightCheckFormSection(model: model)
                        .id(model.settings.displayUnitSystem)
                    PreDiveWeightLookupPanel(title: "Pre-dive lookup")
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: shell.settings) {
            await model.load()
        }
    }
}

struct WeightRecommendationSection: View {
    let model: EquipmentWeightsViewModel

    var body: some View {
        EquipmentCard(title: "Weight recommendation") {
            if model.configurations.isEmpty {
                Text("Create an equipment configuration to see a weight recommendation.")
                    .foregroundStyle(.secondary)
            } else {
                Picker(
                    "Configuration",
                    selection: Binding(
                        get: { model.selectedConfigurationID },
                        set: { model.selectConfiguration($0) }
                    )
                ) {
                    Text("Select configuration").tag(UUID?.none)
                    ForEach(model.configurations) { configuration in
                        Text(configuration.name).tag(Optional(configuration.id))
                    }
                }

                Picker(
                    "Water type",
                    selection: Binding(
                        get: { model.selectedWaterType },
                        set: { model.selectWaterType($0) }
                    )
                ) {
                    ForEach(WaterType.allCases, id: \.self) { type in
                        Text(WeightPresentationFormatting.waterType(type)).tag(type)
                    }
                }

                Picker(
                    "Target gas state",
                    selection: Binding(
                        get: { model.targetGasState },
                        set: { model.setTargetGasState($0) }
                    )
                ) {
                    Text("Full").tag(TankGasState.full)
                    Text("Reserve").tag(TankGasState.reserve)
                    Text("Empty").tag(TankGasState.empty)
                }

                if let presentation = model.recommendation {
                    WeightRecommendationBodyView(
                        presentation: presentation,
                        onChooseDisagreement: { mass in
                            Task { await model.chooseDisagreementChoice(mass) }
                        },
                        onApplyOverride: { mass in
                            Task { await model.applyOverride(mass: mass) }
                        },
                        onClearOverride: {
                            Task { await model.clearOverride() }
                        }
                    )
                } else {
                    Text("Select a configuration to see a weight recommendation.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct WeightChecksSection: View {
    let model: EquipmentWeightsViewModel

    var body: some View {
        EquipmentCard(title: "Weight checks") {
            if model.selectedConfiguration == nil {
                Text("Select a configuration to see its weight checks.")
                    .foregroundStyle(.secondary)
            } else if model.configurationChecks.isEmpty {
                Text("No weight checks for this configuration and water type yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.configurationChecks) { check in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(
                                WeightPresentationFormatting.mass(
                                    check.totalWeight,
                                    in: model.settings.displayUnitSystem,
                                    increment: 0.1
                                )
                            )
                            .font(.callout.weight(.semibold))

                            if check.isPinned {
                                Text("Pinned")
                                    .font(.caption)
                                    .foregroundStyle(Color.accentColor)
                            }
                            if check.isExcluded {
                                Text("Excluded")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(check.isPinned ? "Unpin" : "Pin") {
                                Task { await model.togglePin(checkID: check.id) }
                            }
                            .buttonStyle(.bordered)
                            Button(check.isExcluded ? "Include" : "Exclude") {
                                Task { await model.toggleExclude(checkID: check.id) }
                            }
                            .buttonStyle(.bordered)
                        }
                        Text(
                            "\(WeightPresentationFormatting.date(check.dateTime)) · \(WeightPresentationFormatting.waterType(check.waterType)) · \(WeightPresentationFormatting.gasState(check.tankGasState)) · \(EquipmentWeightsDisplay.outcomeText(check.outcome, unitSystem: model.settings.displayUnitSystem))"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(
                            WeightPresentationFormatting.distributionSummary(
                                check.distribution,
                                in: model.settings.displayUnitSystem
                            )
                        )
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    }
                    Divider()
                }
            }
        }
    }
}
