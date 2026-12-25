import SwiftUI
import GoodDiveDomain

struct EquipmentAndWeightsContent: View {
    @State private var model: EquipmentWeightsViewModel
    @Environment(AppShellViewModel.self) private var shell
    #if DEBUG
    @State private var prototype = PrototypeWeightCheckState()
    #endif

    init(store: any GoodDiveStore) {
        _model = State(initialValue: EquipmentWeightsViewModel(store: store))
    }

    var body: some View {
        LoadStateView(state: model.state) { presentation in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let reloadError = model.reloadErrorMessage {
                        LoadErrorView(message: reloadError)
                    }
                    if let errorMessage = model.errorMessage {
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }

                    EquipmentConfigurationSection(model: model, presentation: presentation)
                    WeightRecommendationSection(model: model, presentation: presentation)
                    WeightChecksSection(model: model, presentation: presentation)
                    #if DEBUG
                    if PrototypeWeightCheckState.isEnabled {
                        PrototypeWeightCheckEntry(
                            model: model,
                            presentation: presentation,
                            variant: prototype.variant
                        )
                    } else {
                        WeightCheckFormSection(model: model, presentation: presentation)
                            .id(presentation.settings.displayUnitSystem)
                    }
                    #else
                    WeightCheckFormSection(model: model, presentation: presentation)
                        .id(presentation.settings.displayUnitSystem)
                    #endif
                    PreDiveWeightLookupPanel(title: "Pre-dive lookup")
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task(id: shell.settings) {
            await model.load()
        }
        #if DEBUG
        .overlay(alignment: .bottom) {
            if PrototypeWeightCheckState.isEnabled {
                PrototypeSwitcherBar(
                    variant: prototype.variant,
                    onPrevious: { prototype.previous() },
                    onNext: { prototype.next() }
                )
                .padding(.bottom, 16)
            }
        }
        #endif
    }
}

struct WeightRecommendationSection: View {
    let model: EquipmentWeightsViewModel
    let presentation: EquipmentWeightsPresentation
    @State private var dryGearMassText: String = ""
    @State private var offsetTexts: [String: String] = [:]

    var body: some View {
        EquipmentCard(title: "Weight recommendation") {
            if presentation.configurations.isEmpty {
                Text("Create an equipment configuration to see a weight recommendation.")
                    .foregroundStyle(.secondary)
            } else {
                Picker(
                    "Configuration",
                    selection: Binding(
                        get: { presentation.selectedConfigurationID },
                        set: { model.selectConfiguration($0) }
                    )
                ) {
                    Text("Select configuration").tag(UUID?.none)
                    ForEach(presentation.configurations) { configuration in
                        Text(configuration.name).tag(Optional(configuration.id))
                    }
                }

                Picker(
                    "Water type",
                    selection: Binding(
                        get: { presentation.selectedWaterType },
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
                        get: { presentation.targetGasState },
                        set: { model.setTargetGasState($0) }
                    )
                ) {
                    Text("Full").tag(TankGasState.full)
                    Text("Reserve").tag(TankGasState.reserve)
                    Text("Empty").tag(TankGasState.empty)
                }

                Picker(
                    "Gas mix",
                    selection: Binding(
                        get: { presentation.gasMixPreset },
                        set: { model.setGasMixPreset($0) }
                    )
                ) {
                    ForEach(GasMixCatalog.definitions, id: \.preset) { definition in
                        Text(definition.name).tag(definition.preset)
                    }
                }

                HStack {
                    Text("Dry gear mass (optional)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    TextField("Optional", text: $dryGearMassText)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110)
                        .onChange(of: dryGearMassText) { _, newText in
                            updateDryGearMass(newText)
                        }
                    Text(presentation.settings.displayUnitSystem.massUnit.symbol)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Per-component offsets")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(EquipmentWeightsViewModel.editableComponentKeys, id: \.rawValue) { key in
                        HStack {
                            Text(WeightPresentationFormatting.component(key))
                                .font(.caption)
                            Spacer()
                            TextField("0", text: bindingForOffset(key))
                                .textFieldStyle(.roundedBorder)
                                .frame(maxWidth: 90)
                            Text(presentation.settings.displayUnitSystem.massUnit.symbol)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let recommendation = presentation.recommendation {
                    WeightRecommendationBodyView(
                        presentation: recommendation,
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

    private func updateDryGearMass(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            model.setDryGearMass(nil)
            return
        }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
              value >= 0
        else { return }
        model.setDryGearMass(
            UnitConversion.mass(value, in: presentation.settings.displayUnitSystem.massUnit)
        )
    }

    private func bindingForOffset(_ key: WeightingComponentKey) -> Binding<String> {
        Binding(
            get: { offsetTexts[key.rawValue] ?? "" },
            set: { newValue in
                offsetTexts[key.rawValue] = newValue
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    model.setComponentOffset(nil, for: key)
                    return
                }
                let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
                guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
                else { return }
                model.setComponentOffset(
                    UnitConversion.mass(
                        value,
                        in: presentation.settings.displayUnitSystem.massUnit
                    ),
                    for: key
                )
            }
        )
    }
}

struct WeightChecksSection: View {
    let model: EquipmentWeightsViewModel
    let presentation: EquipmentWeightsPresentation

    var body: some View {
        EquipmentCard(title: "Weight checks") {
            if presentation.selectedConfiguration == nil {
                Text("Select a configuration to see its weight checks.")
                    .foregroundStyle(.secondary)
            } else if presentation.configurationChecks.isEmpty {
                Text("No weight checks for this configuration and water type yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(presentation.configurationChecks) { check in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(
                                WeightPresentationFormatting.mass(
                                    check.totalWeight,
                                    in: presentation.settings.displayUnitSystem,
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
                            "\(WeightPresentationFormatting.date(check.dateTime)) · \(WeightPresentationFormatting.waterType(check.waterType)) · \(WeightPresentationFormatting.gasState(check.tankGasState, in: presentation.settings.displayUnitSystem)) · \(EquipmentWeightsDisplay.outcomeText(check.outcome, unitSystem: presentation.settings.displayUnitSystem))"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(
                            WeightPresentationFormatting.distributionSummary(
                                check.distribution,
                                in: presentation.settings.displayUnitSystem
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
