import Foundation
import GoodDiveDomain
import Observation

/// Validation issues for the equipment configuration editor.
public enum EquipmentConfigurationFormIssue: String, Hashable, Sendable, CaseIterable {
    case missingName
    case missingCylinderName
    case invalidCylinderCapacity
    case invalidCylinderPressure
    case missingWetsuitThickness
    case invalidUndergarmentThickness

    public var message: String {
        switch self {
        case .missingName:
            return "Configuration name is required."
        case .missingCylinderName:
            return "Cylinder name is required."
        case .invalidCylinderCapacity:
            return "Enter a positive water capacity."
        case .invalidCylinderPressure:
            return "Enter a positive rated pressure."
        case .missingWetsuitThickness:
            return "Enter a wetsuit thickness in millimetres."
        case .invalidUndergarmentThickness:
            return "Enter a positive undergarment thickness or leave it blank."
        }
    }
}

public enum EquipmentConfigurationFormError: Error, Equatable, Sendable {
    case invalid([EquipmentConfigurationFormIssue])
}

/// `@MainActor` editor state for one Equipment configuration: cylinder set
/// (with valves/manifold), exposure suit, rig and accessories (SPEC §2.3).
@MainActor
@Observable
public final class EquipmentConfigurationFormModel {
    @ObservationIgnored public let unitSystem: UnitSystem
    @ObservationIgnored private let editingID: UUID?
    @ObservationIgnored private let editingCreatedAt: Date

    public var name: String = ""

    public var includesCylinderSet: Bool = true
    public var cylinderPreset: CylinderPreset = .twelveLitre
    public var cylinderName: String = "12 L"
    public var cylinderCount: CylinderCount = .single
    public var waterCapacityText: String = "12"
    public var ratedPressureText: String = "200"
    public var valveConnection: ValveConnection = .din
    public var hasIsolationManifold: Bool = false

    public var includesExposureSuit: Bool = false
    public var suitKind: ExposureSuitKind = .wetsuit
    public var wetsuitThicknessText: String = "7"
    public var undergarmentName: String = ""
    public var undergarmentThicknessText: String = ""

    public var includesRig: Bool = false
    public var rigName: String = ""
    public var backplateMaterial: BackplateMaterial? = .stainlessSteel
    public var wingName: String = ""
    public var harnessName: String = ""

    public var accessories: [Accessory] = []

    public init(
        configuration: EquipmentConfiguration? = nil,
        unitSystem: UnitSystem = .metric,
        defaultCylinder: DefaultCylinder = .fallback,
        now: Date = Date()
    ) {
        self.unitSystem = unitSystem
        if let configuration {
            editingID = configuration.id
            editingCreatedAt = configuration.createdAt
            name = configuration.name
            if let cylinderSet = configuration.cylinderSet {
                includesCylinderSet = true
                cylinderPreset = cylinderSet.cylinder.preset
                cylinderName = cylinderSet.cylinder.name
                cylinderCount = cylinderSet.count
                waterCapacityText = Self.format(
                    UnitConversion.value(of: cylinderSet.cylinder.waterCapacity, in: unitSystem.volumeUnit)
                )
                ratedPressureText = Self.format(
                    UnitConversion.value(of: cylinderSet.cylinder.ratedPressure, in: unitSystem.pressureUnit)
                )
                valveConnection = cylinderSet.valveConfiguration.connection
                hasIsolationManifold = cylinderSet.valveConfiguration.hasIsolationManifold
            } else {
                includesCylinderSet = false
            }
            if let suit = configuration.exposureSuit {
                includesExposureSuit = true
                suitKind = suit.kind
                wetsuitThicknessText = suit.thicknessMillimetres.map(String.init) ?? ""
                undergarmentName = suit.undergarment?.name ?? ""
                undergarmentThicknessText = suit.undergarment?.thicknessMillimetres.map(String.init) ?? ""
            } else {
                includesExposureSuit = false
            }
            if let rig = configuration.rig {
                includesRig = true
                rigName = rig.name ?? ""
                backplateMaterial = rig.backplateMaterial
                wingName = rig.wing ?? ""
                harnessName = rig.harness ?? ""
            } else {
                includesRig = false
            }
            accessories = configuration.accessories
        } else {
            editingID = nil
            editingCreatedAt = now
            cylinderPreset = defaultCylinder.preset
            cylinderCount = defaultCylinder.count
            let cylinder = CylinderPresetCatalog.cylinder(for: defaultCylinder.preset)
            cylinderName = cylinder.name
            waterCapacityText = Self.format(
                UnitConversion.value(of: cylinder.waterCapacity, in: unitSystem.volumeUnit)
            )
            ratedPressureText = Self.format(
                UnitConversion.value(of: cylinder.ratedPressure, in: unitSystem.pressureUnit)
            )
        }
    }

    public var volumeUnitSymbol: String {
        unitSystem.volumeUnit.symbol
    }

    public var pressureUnitSymbol: String {
        unitSystem.pressureUnit.symbol
    }

    /// Applies a published cylinder preset to the editable fields.
    public func applyCylinderPreset(_ preset: CylinderPreset) {
        cylinderPreset = preset
        let cylinder = CylinderPresetCatalog.cylinder(for: preset)
        cylinderName = cylinder.name
        waterCapacityText = Self.format(
            UnitConversion.value(of: cylinder.waterCapacity, in: unitSystem.volumeUnit)
        )
        ratedPressureText = Self.format(
            UnitConversion.value(of: cylinder.ratedPressure, in: unitSystem.pressureUnit)
        )
    }

    public func addAccessory(name: String, category: AccessoryCategory = .other) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        accessories.append(Accessory(name: trimmed, category: category))
    }

    public func removeAccessory(id: UUID) {
        accessories.removeAll { $0.id == id }
    }

    public var validationIssues: [EquipmentConfigurationFormIssue] {
        var issues: [EquipmentConfigurationFormIssue] = []
        if trimmedName.isEmpty {
            issues.append(.missingName)
        }
        if includesCylinderSet {
            if trimmedCylinderName.isEmpty {
                issues.append(.missingCylinderName)
            }
            if parsedPositiveDecimal(waterCapacityText) == nil {
                issues.append(.invalidCylinderCapacity)
            }
            if parsedPositiveDecimal(ratedPressureText) == nil {
                issues.append(.invalidCylinderPressure)
            }
        }
        if includesExposureSuit {
            if suitKind == .wetsuit {
                if parsedPositiveInt(wetsuitThicknessText) == nil {
                    issues.append(.missingWetsuitThickness)
                }
            } else if !trimmedUndergarmentThickness.isEmpty,
                parsedPositiveInt(undergarmentThicknessText) == nil
            {
                issues.append(.invalidUndergarmentThickness)
            }
        }
        return issues
    }

    public var isValid: Bool {
        validationIssues.isEmpty
    }

    // MARK: - Inline validation messages

    public var nameValidationMessage: String? {
        trimmedName.isEmpty ? EquipmentConfigurationFormIssue.missingName.message : nil
    }

    public var cylinderNameValidationMessage: String? {
        guard includesCylinderSet, trimmedCylinderName.isEmpty else { return nil }
        return EquipmentConfigurationFormIssue.missingCylinderName.message
    }

    public var waterCapacityValidationMessage: String? {
        guard includesCylinderSet, parsedPositiveDecimal(waterCapacityText) == nil else { return nil }
        return EquipmentConfigurationFormIssue.invalidCylinderCapacity.message
    }

    public var ratedPressureValidationMessage: String? {
        guard includesCylinderSet, parsedPositiveDecimal(ratedPressureText) == nil else { return nil }
        return EquipmentConfigurationFormIssue.invalidCylinderPressure.message
    }

    public var wetsuitThicknessValidationMessage: String? {
        guard includesExposureSuit, suitKind == .wetsuit,
            parsedPositiveInt(wetsuitThicknessText) == nil
        else { return nil }
        return EquipmentConfigurationFormIssue.missingWetsuitThickness.message
    }

    public var undergarmentThicknessValidationMessage: String? {
        guard includesExposureSuit, suitKind == .drysuit,
            !trimmedUndergarmentThickness.isEmpty,
            parsedPositiveInt(undergarmentThicknessText) == nil
        else { return nil }
        return EquipmentConfigurationFormIssue.invalidUndergarmentThickness.message
    }

    /// Builds the domain value; nil when validation fails.
    public func makeConfiguration() -> EquipmentConfiguration? {
        guard validationIssues.isEmpty else { return nil }
        let createdAt = editingCreatedAt
        let id = editingID ?? UUID()

        var cylinderSet: CylinderSet?
        if includesCylinderSet,
            let capacity = parsedPositiveDecimal(waterCapacityText),
            let pressure = parsedPositiveDecimal(ratedPressureText)
        {
            let capacityVolume = UnitConversion.volume(capacity, in: unitSystem.volumeUnit)
            let ratedPressure = UnitConversion.pressure(pressure, in: unitSystem.pressureUnit)
            let descriptor = CylinderPresetCatalog.cylinder(for: cylinderPreset)
            let matchesPreset = cylinderPreset != .custom
                && abs(capacityVolume.millilitres - descriptor.waterCapacity.millilitres)
                    <= WeightingConstants.capacityToleranceMillilitres
                && abs(ratedPressure.millibars - descriptor.ratedPressure.millibars)
                    <= WeightingConstants.pressureToleranceMillibars
            let base = matchesPreset ? descriptor : nil
            let cylinder = Cylinder(
                id: base?.id ?? UUID(),
                name: trimmedCylinderName,
                waterCapacity: capacityVolume,
                ratedPressure: ratedPressure,
                nominalGasVolume: base?.nominalGasVolume,
                preset: matchesPreset ? cylinderPreset : .custom,
                gueTankFactor: base?.gueTankFactor
            )
            cylinderSet = CylinderSet(
                id: UUID(),
                label: trimmedCylinderName,
                cylinder: cylinder,
                count: cylinderCount,
                valveConfiguration: ValveConfiguration(
                    connection: valveConnection,
                    hasIsolationManifold: hasIsolationManifold
                )
            )
        }

        var exposureSuit: ExposureSuit?
        if includesExposureSuit {
            switch suitKind {
            case .wetsuit:
                exposureSuit = ExposureSuit(
                    kind: .wetsuit,
                    thicknessMillimetres: parsedPositiveInt(wetsuitThicknessText)
                )
            case .drysuit:
                let undergarmentThickness = parsedPositiveInt(undergarmentThicknessText)
                let undergarmentNameValue = trimmedUndergarmentName
                let undergarment: Undergarment?
                if undergarmentNameValue.isEmpty && undergarmentThickness == nil {
                    undergarment = nil
                } else {
                    undergarment = Undergarment(
                        name: undergarmentNameValue.isEmpty ? nil : undergarmentNameValue,
                        thicknessMillimetres: undergarmentThickness
                    )
                }
                exposureSuit = ExposureSuit(kind: .drysuit, undergarment: undergarment)
            }
        }

        var rig: Rig?
        if includesRig {
            rig = Rig(
                name: trimmedRigName.isEmpty ? nil : trimmedRigName,
                backplateMaterial: backplateMaterial,
                wing: trimmedWingName.isEmpty ? nil : trimmedWingName,
                harness: trimmedHarnessName.isEmpty ? nil : trimmedHarnessName
            )
        }

        return EquipmentConfiguration(
            id: id,
            createdAt: createdAt,
            name: trimmedName,
            cylinderSet: cylinderSet,
            exposureSuit: exposureSuit,
            rig: rig,
            accessories: accessories
        )
    }

    @discardableResult
    public func save(using store: any GoodDiveStore) async throws -> EquipmentConfiguration {
        let issues = validationIssues
        guard issues.isEmpty, let configuration = makeConfiguration() else {
            throw EquipmentConfigurationFormError.invalid(issues)
        }
        try await store.saveEquipmentConfiguration(configuration)
        return configuration
    }

    // MARK: - Parsing helpers

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedCylinderName: String {
        cylinderName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedUndergarmentName: String {
        undergarmentName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedUndergarmentThickness: String {
        undergarmentThicknessText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedRigName: String {
        rigName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedWingName: String {
        wingName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedHarnessName: String {
        harnessName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parsedPositiveDecimal(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
            value > 0
        else {
            return nil
        }
        return value
    }

    private func parsedPositiveInt(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value > 0 else { return nil }
        return value
    }

    private static func format(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).stringValue
    }
}
