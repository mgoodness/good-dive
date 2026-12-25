import Foundation
import GoodDiveDomain
import Observation

/// Fully loaded Equipment & weights presentation consumed non-optionally by
/// the screen; no field content or actions render before `.loaded`.
struct EquipmentWeightsPresentation {
    let configurations: [EquipmentConfiguration]
    let checks: [WeightCheck]
    let dives: [Dive]
    let overrides: [Override]
    let settings: AppSettings
    let selectedConfigurationID: UUID?
    let selectedWaterType: WaterType
    let targetGasState: TankGasState
    let gasMixPreset: GasMixPreset
    let dryGearMass: Mass?
    let componentOffsets: [WeightingComponentKey: Mass]
    let recommendationResult: WeightRecommendationResult?
    let recommendation: WeightRecommendationPresentation?

    var selectedConfiguration: EquipmentConfiguration? {
        guard let selectedConfigurationID else { return nil }
        return configurations.first { $0.id == selectedConfigurationID }
    }

    var configurationChecks: [WeightCheck] {
        guard let selectedConfigurationID else { return [] }
        return checks
            .filter {
                $0.equipmentConfigurationID == selectedConfigurationID
                    && $0.waterType == selectedWaterType
            }
            .sorted { lhs, rhs in
                if lhs.dateTime != rhs.dateTime {
                    return lhs.dateTime > rhs.dateTime
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }
}

/// `@MainActor` state for the Equipment & weights screen: equipment
/// configurations, weight checks, recommendation evaluation, anchor
/// pin/exclude/Override controls and the pre-dive lookup seam (SPEC §2.3,
/// §6.2–6.4).
///
/// Everything is driven off `GoodDiveStore` value types; views never touch
/// SwiftData model classes (ADR-0008). Recommendations are derived and
/// in-app only — no print output.
@MainActor
@Observable
public final class EquipmentWeightsViewModel {
    @ObservationIgnored public let store: any GoodDiveStore

    public private(set) var configurations: [EquipmentConfiguration] = []
    public private(set) var checks: [WeightCheck] = []
    public private(set) var dives: [Dive] = []
    public private(set) var overrides: [Override] = []
    public private(set) var settings = AppSettings()

    public var selectedConfigurationID: UUID?
    public var selectedWaterType: WaterType = .fresh
    public var targetGasState: TankGasState = .reserve
    public var gasMixPreset: GasMixPreset = .air
    public var dryGearMass: Mass?
    public var componentOffsets: [WeightingComponentKey: Mass] = [:]

    public static let editableComponentKeys: [WeightingComponentKey] = [
        .exposureSuit,
        .undergarment,
        .cylinder,
        .backplate,
        .canisterLight,
        .camera,
    ]

    public private(set) var recommendationResult: WeightRecommendationResult?
    public private(set) var recommendation: WeightRecommendationPresentation?
    public private(set) var errorMessage: String?
    /// Loaded screen presentation; `.initialLoading` until `load()` reaches
    /// `.loaded`. Later reloads keep the loaded content visible.
    private(set) var state: LoadState<EquipmentWeightsPresentation> = .initialLoading

    public init(store: any GoodDiveStore) {
        self.store = store
    }

    public var selectedConfiguration: EquipmentConfiguration? {
        guard let selectedConfigurationID else { return nil }
        return configurations.first { $0.id == selectedConfigurationID }
    }

    /// Weight checks for the selected configuration + water type, most recent
    /// first, with pin/exclude controls available on each row.
    public var configurationChecks: [WeightCheck] {
        guard let selectedConfigurationID else { return [] }
        return checks
            .filter {
                $0.equipmentConfigurationID == selectedConfigurationID
                    && $0.waterType == selectedWaterType
            }
            .sorted { lhs, rhs in
                if lhs.dateTime != rhs.dateTime {
                    return lhs.dateTime > rhs.dateTime
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public func load() async {
        if state.content == nil {
            state = .initialLoading
        }
        do {
            try await reload()
            errorMessage = nil
        } catch {
            let message = "Could not load equipment and weights: \(error.localizedDescription)"
            errorMessage = message
            if state.content == nil {
                state = .failed(message)
            }
        }
    }

    public func selectConfiguration(_ id: UUID?) {
        if let id, configurations.contains(where: { $0.id == id }) {
            selectedConfigurationID = id
        } else {
            selectedConfigurationID = configurations.first?.id
        }
        recomputeRecommendation()
    }

    public func selectWaterType(_ waterType: WaterType) {
        selectedWaterType = waterType
        recomputeRecommendation()
    }

    public func setTargetGasState(_ gasState: TankGasState) {
        targetGasState = gasState
        recomputeRecommendation()
    }

    public func setGasMixPreset(_ preset: GasMixPreset) {
        gasMixPreset = preset
        recomputeRecommendation()
    }

    public func setDryGearMass(_ mass: Mass?) {
        dryGearMass = mass
        recomputeRecommendation()
    }

    public func setComponentOffset(_ mass: Mass?, for key: WeightingComponentKey) {
        if let mass {
            componentOffsets[key] = mass
        } else {
            componentOffsets.removeValue(forKey: key)
        }
        recomputeRecommendation()
    }

    public var gasMix: GasMix {
        GasMixCatalog.mix(for: gasMixPreset)
            ?? GasMix(oxygenPercent: 21, heliumPercent: 0, preset: .air)
    }

    /// Re-evaluates the recommendation from the currently loaded store values.
    public func recomputeRecommendation() {
        if let configuration = selectedConfiguration {
            let options = WeightingOptions(
                displayUnitSystem: settings.displayUnitSystem,
                gasMix: gasMix,
                bodyMass: settings.bodyMass?.canonical,
                dryGearMass: dryGearMass,
                reservePressure: WeightingConstants.defaultReservePressure,
                componentOffsets: componentOffsets,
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
            recommendation = WeightRecommendationPresentation.make(result: result, checks: checks)
        } else {
            recommendationResult = nil
            recommendation = nil
        }
        publishLoadedState()
    }

    private func makePresentation() -> EquipmentWeightsPresentation {
        EquipmentWeightsPresentation(
            configurations: configurations,
            checks: checks,
            dives: dives,
            overrides: overrides,
            settings: settings,
            selectedConfigurationID: selectedConfigurationID,
            selectedWaterType: selectedWaterType,
            targetGasState: targetGasState,
            gasMixPreset: gasMixPreset,
            dryGearMass: dryGearMass,
            componentOffsets: componentOffsets,
            recommendationResult: recommendationResult,
            recommendation: recommendation
        )
    }

    private func publishLoadedState() {
        if case .loaded = state {
            state = .loaded(makePresentation())
        }
    }

    // MARK: - Configuration edits

    public func makeConfigurationForm(
        editing configuration: EquipmentConfiguration? = nil
    ) -> EquipmentConfigurationFormModel {
        EquipmentConfigurationFormModel(
            configuration: configuration,
            unitSystem: settings.displayUnitSystem,
            defaultCylinder: settings.defaultCylinder
        )
    }

    @discardableResult
    public func saveConfiguration(
        _ form: EquipmentConfigurationFormModel
    ) async throws -> EquipmentConfiguration? {
        do {
            let saved = try await form.save(using: store)
            selectedConfigurationID = saved.id
            try await reload()
            errorMessage = nil
            return saved
        } catch {
            errorMessage = "Could not save configuration: \(error.localizedDescription)"
            throw error
        }
    }

    public func deleteConfiguration(id: UUID) async {
        do {
            try await store.deleteEquipmentConfiguration(id: id)
            if selectedConfigurationID == id {
                selectedConfigurationID = nil
            }
            try await reload()
            errorMessage = nil
        } catch {
            errorMessage = "Could not delete configuration: \(error.localizedDescription)"
        }
    }

    // MARK: - Weight checks

    public func makeWeightCheckForm(
        linkedDiveID: UUID? = nil,
        editing check: WeightCheck? = nil
    ) -> WeightCheckFormModel {
        if let check {
            return WeightCheckFormModel(
                check: check,
                unitSystem: settings.displayUnitSystem,
                existingChecks: checks
            )
        }
        return WeightCheckFormModel(
            configurationID: selectedConfigurationID,
            waterType: selectedWaterType,
            unitSystem: settings.displayUnitSystem,
            existingChecks: checks,
            linkedDiveID: linkedDiveID
        )
    }

    @discardableResult
    public func saveWeightCheck(_ form: WeightCheckFormModel) async -> WeightCheck? {
        do {
            let saved = try await form.save(using: store)
            try await reload()
            errorMessage = nil
            return saved
        } catch {
            errorMessage = "Could not save weight check: \(error.localizedDescription)"
            return nil
        }
    }

    public func togglePin(checkID: UUID) async {
        await mutateCheck(id: checkID) { check in
            var updated = check
            updated.isPinned.toggle()
            return updated
        }
    }

    public func toggleExclude(checkID: UUID) async {
        await mutateCheck(id: checkID) { check in
            var updated = check
            updated.isExcluded.toggle()
            return updated
        }
    }

    private func mutateCheck(
        id: UUID,
        transform: (WeightCheck) -> WeightCheck
    ) async {
        do {
            guard let check = try await store.weightCheck(id: id) else { return }
            try await store.saveWeightCheck(transform(check))
            try await reload()
            errorMessage = nil
        } catch {
            errorMessage = "Could not update weight check: \(error.localizedDescription)"
        }
    }

    // MARK: - Overrides and disagreement choices

    /// Applies a recommendation Override for the selected configuration while
    /// preserving the original median (SPEC §2.3).
    public func applyOverride(mass: Mass) async {
        guard let configurationID = selectedConfigurationID else { return }
        do {
            let override = Override(
                targetID: configurationID,
                fieldKey: WeightRecommendationEngine.recommendationOverrideFieldKey,
                value: .mass(mass),
                source: .userEntered,
                recordedAt: Date()
            )
            try await store.saveOverride(override)
            try await reload()
            errorMessage = nil
        } catch {
            errorMessage = "Could not apply override: \(error.localizedDescription)"
        }
    }

    public func clearOverride() async {
        guard let configurationID = selectedConfigurationID else { return }
        do {
            let matching = try await store.overrides(targetID: configurationID)
                .filter { $0.fieldKey == WeightRecommendationEngine.recommendationOverrideFieldKey }
            for override in matching {
                try await store.deleteOverride(id: override.id)
            }
            try await reload()
            errorMessage = nil
        } catch {
            errorMessage = "Could not clear override: \(error.localizedDescription)"
        }
    }

    public func chooseDisagreementChoice(_ mass: Mass) async {
        await applyOverride(mass: mass)
    }

    // MARK: - Loading

    private func reload() async throws {
        let loadedConfigurations = try await store.allEquipmentConfigurations()
            .sorted { lhs, rhs in
                if lhs.createdAt != rhs.createdAt {
                    return lhs.createdAt < rhs.createdAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        let loadedChecks = try await store.allWeightChecks()
            .sorted { lhs, rhs in
                if lhs.dateTime != rhs.dateTime {
                    return lhs.dateTime > rhs.dateTime
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        let loadedDives = try await store.dives()
        let loadedOverrides = try await store.allOverrides()
        let loadedSettings = try await store.settings() ?? AppSettings()

        configurations = loadedConfigurations
        checks = loadedChecks
        dives = loadedDives
        overrides = loadedOverrides
        settings = loadedSettings
        if selectedConfigurationID == nil
            || !configurations.contains(where: { $0.id == selectedConfigurationID })
        {
            selectedConfigurationID = configurations.first?.id
        }
        recomputeRecommendation()
        state = .loaded(makePresentation())
    }
}
