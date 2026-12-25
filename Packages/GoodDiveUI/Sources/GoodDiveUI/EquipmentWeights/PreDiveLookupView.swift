import SwiftUI
import GoodDiveDomain

/// Offline pre-dive weight lookup panel (SPEC §2.3, §6.4; issue #21 §4).
///
/// Shows the numeric recommendation, distribution, deltas, anchor basis and
/// the low-confidence / withheld / no-anchor states for an Equipment
/// configuration and Water type. Works offline with no network or iCloud
/// dependency and has no print output.
///
/// Pass a prefilled configuration and water type to embed it from a dive's
/// weight-check card (see `DiveWeightCheckLookupPanel`), or leave both nil in
/// Equipment & weights to let the diver choose.
public struct PreDiveWeightLookupPanel: View {
    @Environment(\.goodDiveStore) private var store

    private let configurationID: UUID?
    private let waterType: WaterType?
    private let title: String
    private let allowsSelection: Bool

    public init(
        configurationID: UUID? = nil,
        waterType: WaterType? = nil,
        title: String = "Pre-dive lookup",
        allowsSelection: Bool = true
    ) {
        self.configurationID = configurationID
        self.waterType = waterType
        self.title = title
        self.allowsSelection = allowsSelection
    }

    public init(
        prefill: PreDiveLookupPrefill,
        title: String = "Pre-dive lookup",
        allowsSelection: Bool = true
    ) {
        self.init(
            configurationID: prefill.configurationID,
            waterType: prefill.waterType,
            title: title,
            allowsSelection: allowsSelection
        )
    }

    public var body: some View {
        EquipmentCard(title: title) {
            PreDiveLookupContent(
                store: store,
                configurationID: configurationID,
                waterType: waterType,
                allowsSelection: allowsSelection
            )
        }
    }
}

/// Convenience entry point for a dive's weight-check card: prefills the
/// offline lookup panel with that dive's (or its linked check's) Equipment
/// configuration and Water type (SPEC §6.4).
public struct DiveWeightCheckLookupPanel: View {
    private let prefill: PreDiveLookupPrefill
    private let title: String
    private let allowsSelection: Bool

    public init(
        dive: Dive,
        check: WeightCheck? = nil,
        title: String = "Pre-dive weight lookup",
        allowsSelection: Bool = true
    ) {
        self.prefill = PreDiveLookupPrefill.from(dive: dive, check: check)
        self.title = title
        self.allowsSelection = allowsSelection
    }

    public var body: some View {
        PreDiveWeightLookupPanel(
            prefill: prefill,
            title: title,
            allowsSelection: allowsSelection
        )
    }
}

private struct PreDiveLookupContent: View {
    @State private var model: PreDiveLookupViewModel
    let configurationID: UUID?
    let waterType: WaterType?
    let allowsSelection: Bool

    init(
        store: any GoodDiveStore,
        configurationID: UUID?,
        waterType: WaterType?,
        allowsSelection: Bool
    ) {
        _model = State(
            initialValue: PreDiveLookupViewModel(
                store: store,
                configurationID: configurationID,
                waterType: waterType
            )
        )
        self.configurationID = configurationID
        self.waterType = waterType
        self.allowsSelection = allowsSelection
    }

    private var prefillTaskID: String {
        "\(configurationID?.uuidString ?? "")-\(waterType?.rawValue ?? "")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if allowsSelection && !model.configurations.isEmpty {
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
            }

            if let errorMessage = model.errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            if !model.isLoaded {
                ProgressView()
            } else if model.configurations.isEmpty {
                Text("Add an equipment configuration to use pre-dive lookup.")
                    .foregroundStyle(.secondary)
            } else if let presentation = model.presentation {
                WeightRecommendationBodyView(presentation: presentation)
            } else {
                Text("Choose a configuration to see a recommendation.")
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: prefillTaskID) {
            await model.load()
            model.applyPrefill(
                PreDiveLookupPrefill(
                    configurationID: configurationID,
                    waterType: waterType
                )
            )
        }
    }
}
