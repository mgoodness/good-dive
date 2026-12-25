import Foundation
import GoodDiveDomain
import Observation

/// Mass fields in the weight-check entry form.
public enum WeightCheckMassField: String, Hashable, Sendable, CaseIterable {
    case total
    case ditchable
    case backplate
    case trimPockets
    case ankleOther
}

/// Validation issues for the weight-check entry form (SPEC §2.3).
public enum WeightCheckFormIssue: Hashable, Sendable {
    case missingConfiguration
    case missingTotalWeight
    case invalidMass(field: WeightCheckMassField)
    case distributionMismatch(total: Mass, distributed: Mass)
    case invalidGasPressure
    case missingOutcomeAmount
    case invalidOutcomeAmount
    case invalidStopDepth
    case invalidReserveGas
    case linkedDiveAlreadyHasWeightCheck(diveID: UUID)

    public var message: String {
        switch self {
        case .missingConfiguration:
            return "Choose an equipment configuration."
        case .missingTotalWeight:
            return "Enter the total weight carried."
        case let .invalidMass(field):
            return "Enter a valid weight for \(field.displayName)."
        case let .distributionMismatch(total, distributed):
            return "Distribution buckets must sum to the total weight (total \(total.grams) g, buckets \(distributed.grams) g)."
        case .invalidGasPressure:
            return "Enter a positive cylinder pressure."
        case .missingOutcomeAmount:
            return "Enter how much the diver was over- or underweighted."
        case .invalidOutcomeAmount:
            return "Enter a positive outcome amount."
        case .invalidStopDepth:
            return "Enter a positive stop depth."
        case .invalidReserveGas:
            return "Enter a positive reserve gas pressure."
        case .linkedDiveAlreadyHasWeightCheck:
            return "That dive already has a weight check; a dive links at most one."
        }
    }
}

private extension WeightCheckMassField {
    var displayName: String {
        switch self {
        case .total: return "total weight"
        case .ditchable: return "ditchable"
        case .backplate: return "backplate / P-weight"
        case .trimPockets: return "trim pockets"
        case .ankleOther: return "ankle / other"
        }
    }
}

public enum WeightCheckFormError: Error, Equatable, Sendable {
    case invalid([WeightCheckFormIssue])
}

/// Gas-state selector for the check entry form.
public enum WeightCheckGasStateChoice: String, CaseIterable, Identifiable, Sendable {
    case full
    case reserve
    case empty
    case pressure

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .full: return "Full"
        case .reserve: return "Reserve"
        case .empty: return "Empty"
        case .pressure: return "Pressure…"
        }
    }
}

/// Outcome selector for the check entry form.
public enum WeightCheckOutcomeChoice: String, CaseIterable, Identifiable, Sendable {
    case neutral
    case overweighted
    case underweighted

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .neutral: return "Neutral"
        case .overweighted: return "Overweighted"
        case .underweighted: return "Underweighted"
        }
    }
}

/// `@MainActor` entry state for logging or editing a Weight check: total,
/// distribution buckets summing to total, gas state, outcome, notes and an
/// optional linked dive (at most one check per dive).
@MainActor
@Observable
public final class WeightCheckFormModel {
    @ObservationIgnored public let unitSystem: UnitSystem
    @ObservationIgnored private let editingCheckID: UUID?
    @ObservationIgnored private let editingCreatedAt: Date
    @ObservationIgnored private let editingProvenance: WeightCheckProvenance
    @ObservationIgnored private let editingConfirmed: Bool
    @ObservationIgnored private let editingPinned: Bool
    @ObservationIgnored private let editingExcluded: Bool
    @ObservationIgnored private let editingLinkedDiveID: UUID?

    public var configurationID: UUID?
    public var waterType: WaterType
    public var totalWeightText: String = ""
    public var ditchableText: String = ""
    public var backplateText: String = ""
    public var trimPocketsText: String = ""
    public var ankleOtherText: String = ""
    public var gasStateChoice: WeightCheckGasStateChoice = .reserve
    public var pressureText: String = ""
    public var outcomeChoice: WeightCheckOutcomeChoice = .neutral
    public var outcomeAmountText: String = ""
    public var stopDepthText: String = ""
    public var reserveGasText: String = ""
    public var notes: String = ""
    public var linkedDiveID: UUID?
    public var dateTime: Date
    public var existingChecks: [WeightCheck]

    public init(
        configurationID: UUID? = nil,
        waterType: WaterType = .fresh,
        unitSystem: UnitSystem = .metric,
        existingChecks: [WeightCheck] = [],
        linkedDiveID: UUID? = nil,
        now: Date = Date()
    ) {
        self.unitSystem = unitSystem
        self.editingCheckID = nil
        self.editingCreatedAt = now
        self.editingProvenance = .userEntered
        self.editingConfirmed = true
        self.editingPinned = false
        self.editingExcluded = false
        self.editingLinkedDiveID = nil
        self.configurationID = configurationID
        self.waterType = waterType
        self.linkedDiveID = linkedDiveID
        self.dateTime = now
        self.existingChecks = existingChecks
    }

    public init(
        check: WeightCheck,
        unitSystem: UnitSystem = .metric,
        existingChecks: [WeightCheck] = []
    ) {
        self.unitSystem = unitSystem
        self.editingCheckID = check.id
        self.editingCreatedAt = check.createdAt
        self.editingProvenance = check.provenance
        self.editingConfirmed = check.isConfirmed
        self.editingPinned = check.isPinned
        self.editingExcluded = check.isExcluded
        self.editingLinkedDiveID = check.linkedDiveID
        self.configurationID = check.equipmentConfigurationID
        self.waterType = check.waterType
        self.linkedDiveID = check.linkedDiveID
        self.dateTime = check.dateTime
        self.existingChecks = existingChecks
        self.totalWeightText = Self.formatMassInput(check.totalWeight, unitSystem: unitSystem)
        self.ditchableText = Self.formatMassInput(check.distribution.ditchable, unitSystem: unitSystem)
        self.backplateText = Self.formatMassInput(check.distribution.backplate, unitSystem: unitSystem)
        self.trimPocketsText = Self.formatMassInput(check.distribution.trimPockets, unitSystem: unitSystem)
        self.ankleOtherText = Self.formatMassInput(check.distribution.ankleOther, unitSystem: unitSystem)
        switch check.tankGasState {
        case .full:
            gasStateChoice = .full
        case .reserve:
            gasStateChoice = .reserve
        case .empty:
            gasStateChoice = .empty
        case let .pressure(pressure):
            gasStateChoice = .pressure
            pressureText = Self.format(
                UnitConversion.value(of: pressure, in: unitSystem.pressureUnit)
            )
        }
        switch check.outcome {
        case let .neutral(stopDepth, reserveGas):
            outcomeChoice = .neutral
            if let stopDepth {
                stopDepthText = Self.format(
                    UnitConversion.value(of: stopDepth, in: unitSystem.depthUnit)
                )
            }
            if let reserveGas {
                reserveGasText = Self.format(
                    UnitConversion.value(of: reserveGas, in: unitSystem.pressureUnit)
                )
            }
        case let .overweighted(amount):
            outcomeChoice = .overweighted
            outcomeAmountText = Self.formatMassInput(amount, unitSystem: unitSystem)
        case let .underweighted(amount):
            outcomeChoice = .underweighted
            outcomeAmountText = Self.formatMassInput(amount, unitSystem: unitSystem)
        }
        self.notes = check.notes ?? ""
    }

    public var massUnitSymbol: String {
        unitSystem.massUnit.symbol
    }

    /// Parsed total weight for UI feedback (nil when invalid).
    public var parsedTotal: Mass? {
        parsedTotalMass
    }

    /// Parsed sum of distribution buckets for UI feedback (nil when invalid).
    public var parsedDistributionTotal: Mass? {
        parsedDistribution?.total
    }

    public var pressureUnitSymbol: String {
        unitSystem.pressureUnit.symbol
    }

    public var depthUnitSymbol: String {
        unitSystem.depthUnit.symbol
    }

    /// True when all four distribution buckets parse and sum to the total.
    public var distributionMatchesTotal: Bool {
        guard let total = parsedTotalMass, let distribution = parsedDistribution else {
            return false
        }
        return distribution.total == total
    }

    public var validationIssues: [WeightCheckFormIssue] {
        issues(existingChecks: existingChecks)
    }

    public var isValid: Bool {
        validationIssues.isEmpty
    }

    /// Builds the domain WeightCheck when valid; nil otherwise.
    public func makeCheck() -> WeightCheck? {
        buildCheck(existingChecks: existingChecks)
    }

    @discardableResult
    public func save(using store: any GoodDiveStore) async throws -> WeightCheck {
        let currentChecks = try await store.allWeightChecks()
        guard
            let check = buildCheck(existingChecks: currentChecks)
        else {
            throw WeightCheckFormError.invalid(issues(existingChecks: currentChecks))
        }

        try await store.saveWeightCheck(check)

        if let linkedDiveID {
            if var dive = try await store.dive(id: linkedDiveID) {
                dive.weightCheckID = check.id
                try await store.saveDive(dive)
            }
        }
        if let oldDiveID = editingLinkedDiveID, oldDiveID != linkedDiveID {
            if var oldDive = try await store.dive(id: oldDiveID),
                oldDive.weightCheckID == check.id
            {
                oldDive.weightCheckID = nil
                try await store.saveDive(oldDive)
            }
        }
        return check
    }

    // MARK: - Validation and construction

    private func issues(existingChecks: [WeightCheck]) -> [WeightCheckFormIssue] {
        var issues: [WeightCheckFormIssue] = []

        if configurationID == nil {
            issues.append(.missingConfiguration)
        }

        let trimmedTotal = totalWeightText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedTotal.isEmpty {
            issues.append(.missingTotalWeight)
        } else if parsedTotalMass == nil {
            issues.append(.invalidMass(field: .total))
        }

        let bucketInputs: [(WeightCheckMassField, String)] = [
            (.ditchable, ditchableText),
            (.backplate, backplateText),
            (.trimPockets, trimPocketsText),
            (.ankleOther, ankleOtherText),
        ]
        var allBucketsValid = true
        for (field, text) in bucketInputs {
            if parseBucketMass(text) == nil {
                allBucketsValid = false
                issues.append(.invalidMass(field: field))
            }
        }
        if allBucketsValid,
            let total = parsedTotalMass,
            let distribution = parsedDistribution
        {
            if distribution.total != total {
                issues.append(
                    .distributionMismatch(total: total, distributed: distribution.total)
                )
            }
        }

        if gasStateChoice == .pressure && parsedPressure == nil {
            issues.append(.invalidGasPressure)
        }

        switch outcomeChoice {
        case .neutral:
            if !trimmedStopDepth.isEmpty && parsedStopDepth == nil {
                issues.append(.invalidStopDepth)
            }
            if !trimmedReserveGas.isEmpty && parsedReserveGas == nil {
                issues.append(.invalidReserveGas)
            }
        case .overweighted, .underweighted:
            let trimmedAmount = outcomeAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedAmount.isEmpty {
                issues.append(.missingOutcomeAmount)
            } else if parsedOutcomeAmount == nil {
                issues.append(.invalidOutcomeAmount)
            }
        }

        if let linkedDiveID,
            existingChecks.contains(where: {
                $0.linkedDiveID == linkedDiveID && $0.id != editingCheckID
            })
        {
            issues.append(.linkedDiveAlreadyHasWeightCheck(diveID: linkedDiveID))
        }

        return issues
    }

    private func buildCheck(existingChecks: [WeightCheck]) -> WeightCheck? {
        guard issues(existingChecks: existingChecks).isEmpty,
            let configurationID,
            let total = parsedTotalMass,
            let distribution = parsedDistribution,
            let gasState = resolvedGasState,
            let outcome = resolvedOutcome
        else {
            return nil
        }
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return WeightCheck(
            id: editingCheckID ?? UUID(),
            createdAt: editingCreatedAt,
            dateTime: dateTime,
            linkedDiveID: linkedDiveID,
            notes: trimmedNotes.isEmpty ? nil : trimmedNotes,
            equipmentConfigurationID: configurationID,
            waterType: waterType,
            totalWeight: total,
            distribution: distribution,
            tankGasState: gasState,
            outcome: outcome,
            provenance: editingProvenance,
            isConfirmed: editingConfirmed,
            isPinned: editingPinned,
            isExcluded: editingExcluded
        )
    }

    private var parsedTotalMass: Mass? {
        guard let decimal = parsedPositiveDecimal(totalWeightText) else { return nil }
        return UnitConversion.mass(decimal, in: unitSystem.massUnit)
    }

    private var parsedDistribution: WeightDistribution? {
        guard let ditchable = parseBucketMass(ditchableText),
            let backplate = parseBucketMass(backplateText),
            let trimPockets = parseBucketMass(trimPocketsText),
            let ankleOther = parseBucketMass(ankleOtherText)
        else {
            return nil
        }
        return WeightDistribution(
            ditchable: ditchable,
            backplate: backplate,
            trimPockets: trimPockets,
            ankleOther: ankleOther
        )
    }

    private func parseBucketMass(_ text: String) -> Mass? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return Mass(grams: 0)
        }
        guard let decimal = parsedNonNegativeDecimal(trimmed) else { return nil }
        return UnitConversion.mass(decimal, in: unitSystem.massUnit)
    }

    private var resolvedGasState: TankGasState? {
        switch gasStateChoice {
        case .full:
            return .full
        case .reserve:
            return .reserve
        case .empty:
            return .empty
        case .pressure:
            guard let pressure = parsedPressure else { return nil }
            return .pressure(pressure)
        }
    }

    private var parsedPressure: Pressure? {
        guard let decimal = parsedPositiveDecimal(pressureText) else { return nil }
        return UnitConversion.pressure(decimal, in: unitSystem.pressureUnit)
    }

    private var parsedOutcomeAmount: Mass? {
        guard let decimal = parsedPositiveDecimal(outcomeAmountText) else { return nil }
        return UnitConversion.mass(decimal, in: unitSystem.massUnit)
    }

    private var trimmedStopDepth: String {
        stopDepthText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedStopDepth: Depth? {
        guard let decimal = parsedPositiveDecimal(stopDepthText) else { return nil }
        return UnitConversion.depth(decimal, in: unitSystem.depthUnit)
    }

    private var trimmedReserveGas: String {
        reserveGasText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedReserveGas: Pressure? {
        guard let decimal = parsedPositiveDecimal(reserveGasText) else { return nil }
        return UnitConversion.pressure(decimal, in: unitSystem.pressureUnit)
    }

    private var resolvedOutcome: WeightCheckOutcome? {
        switch outcomeChoice {
        case .neutral:
            let depth: Depth? = trimmedStopDepth.isEmpty ? nil : parsedStopDepth
            if !trimmedStopDepth.isEmpty && depth == nil {
                return nil
            }
            let reserveGas: Pressure? = trimmedReserveGas.isEmpty ? nil : parsedReserveGas
            if !trimmedReserveGas.isEmpty && reserveGas == nil {
                return nil
            }
            return .neutral(stopDepth: depth, reserveGas: reserveGas)
        case .overweighted:
            guard let amount = parsedOutcomeAmount else { return nil }
            return .overweighted(amount: amount)
        case .underweighted:
            guard let amount = parsedOutcomeAmount else { return nil }
            return .underweighted(amount: amount)
        }
    }

    // MARK: - Parsing helpers

    private func parsedPositiveDecimal(_ text: String) -> Decimal? {
        guard let value = parseDecimal(text), value > 0 else { return nil }
        return value
    }

    private func parsedNonNegativeDecimal(_ text: String) -> Decimal? {
        guard let value = parseDecimal(text), value >= 0 else { return nil }
        return value
    }

    private func parseDecimal(_ text: String) -> Decimal? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func format(_ value: Decimal) -> String {
        NSDecimalNumber(decimal: value).stringValue
    }

    private static func formatMassInput(_ mass: Mass, unitSystem: UnitSystem) -> String {
        format(UnitConversion.value(of: mass, in: unitSystem.massUnit))
    }
}
