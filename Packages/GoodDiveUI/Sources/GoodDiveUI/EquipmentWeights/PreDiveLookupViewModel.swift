import Foundation
import GoodDiveDomain
import Observation

/// Fully loaded pre-dive lookup presentation consumed non-optionally by the
/// panel; pickers, empty states and recommendations render only from `.loaded`.
struct PreDiveLookupPresentation {
    let configurations: [EquipmentConfiguration]
    let checks: [WeightCheck]
    let overrides: [Override]
    let settings: AppSettings
    let selectedConfigurationID: UUID?
    let selectedWaterType: WaterType
    let recommendationResult: WeightRecommendationResult?
    let recommendation: WeightRecommendationPresentation?
}

/// `@MainActor` state for the offline pre-dive weight lookup panel: choose an
/// Equipment configuration and Water type (or start from a dive's prefilled
/// configuration + water type) and show the numeric, low-confidence, withheld
/// or no-anchor recommendation (SPEC §2.3, §6.4; issue #21 §4).
///
/// The panel reads only `GoodDiveStore` value types and works offline with no
/// network or iCloud dependency. Recommendations have no print output.
@MainActor
@Observable
public final class PreDiveLookupViewModel {
    @ObservationIgnored public let store: any GoodDiveStore

    public private(set) var configurations: [EquipmentConfiguration] = []
    public private(set) var checks: [WeightCheck] = []
    public private(set) var overrides: [Override] = []
    public private(set) var settings = AppSettings()

    public var selectedConfigurationID: UUID?
    public var selectedWaterType: WaterType
    public var targetGasState: TankGasState = .reserve

    public private(set) var recommendationResult: WeightRecommendationResult?
    public private(set) var presentation: WeightRecommendationPresentation?
    public private(set) var errorMessage: String?
    /// Loaded panel presentation; `.initialLoading` until `load()` succeeds.
    private(set) var state: LoadState<PreDiveLookupPresentation> = .initialLoading

    public init(
        store: any GoodDiveStore,
        configurationID: UUID? = nil,
        waterType: WaterType? = nil
    ) {
        self.store = store
        self.selectedConfigurationID = configurationID
        self.selectedWaterType = waterType ?? .fresh
    }

    public var selectedConfiguration: EquipmentConfiguration? {
        guard let selectedConfigurationID else { return nil }
        return configurations.first { $0.id == selectedConfigurationID }
    }

    public func load() async {
        if state.content == nil {
            state = .initialLoading
        }
        do {
            configurations = try await store.allEquipmentConfigurations()
                .sorted { lhs, rhs in
                    if lhs.createdAt != rhs.createdAt {
                        return lhs.createdAt < rhs.createdAt
                    }
                    return lhs.id.uuidString < rhs.id.uuidString
                }
            checks = try await store.allWeightChecks()
            overrides = try await store.allOverrides()
            settings = try await store.settings() ?? AppSettings()
            if selectedConfigurationID == nil
                || !configurations.contains(where: { $0.id == selectedConfigurationID })
            {
                selectedConfigurationID = configurations.first?.id
            }
            recompute()
            errorMessage = nil
            state = .loaded(makePresentation())
        } catch {
            let message = "Could not load pre-dive lookup: \(error.localizedDescription)"
            errorMessage = message
            if state.content == nil {
                state = .failed(message)
            }
        }
    }

    public func selectConfiguration(_ id: UUID?) {
        if let id, configurations.contains(where: { $0.id == id }) {
            selectedConfigurationID = id
        }
        recompute()
    }

    public func selectWaterType(_ waterType: WaterType) {
        selectedWaterType = waterType
        recompute()
    }

    public func setTargetGasState(_ gasState: TankGasState) {
        targetGasState = gasState
        recompute()
    }

    public func applyPrefill(_ prefill: PreDiveLookupPrefill) {
        if let configurationID = prefill.configurationID,
            configurations.contains(where: { $0.id == configurationID })
        {
            selectedConfigurationID = configurationID
        }
        if let waterType = prefill.waterType {
            selectedWaterType = waterType
        }
        recompute()
    }

    public func recompute() {
        if let configuration = selectedConfiguration {
            let options = WeightingOptions(
                displayUnitSystem: settings.displayUnitSystem,
                gasMix: GasMix(oxygenPercent: Decimal(21), heliumPercent: Decimal(0), preset: .air),
                bodyMass: settings.bodyMass?.canonical,
                reservePressure: WeightingConstants.defaultReservePressure,
                overrides: overrides,
                configurations: configurations
            )
            let result = WeightRecommendationEngine.recommend(
                for: configuration,
                waterType: selectedWaterType,
                targetGasState: targetGasState,
                checks: checks,
                options: options
            )
            recommendationResult = result
            presentation = WeightRecommendationPresentation.make(result: result, checks: checks)
        } else {
            recommendationResult = nil
            presentation = nil
        }
        if case .loaded = state {
            state = .loaded(makePresentation())
        }
    }

    private func makePresentation() -> PreDiveLookupPresentation {
        PreDiveLookupPresentation(
            configurations: configurations,
            checks: checks,
            overrides: overrides,
            settings: settings,
            selectedConfigurationID: selectedConfigurationID,
            selectedWaterType: selectedWaterType,
            recommendationResult: recommendationResult,
            recommendation: presentation
        )
    }
}
