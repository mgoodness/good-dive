import Foundation

/// Deterministic decimal formatting shared by domain-owned presentation labels
/// so UI formatters do not diverge on rounding or unit symbols.
public enum DisplayNumber {
    public static func string(_ value: Decimal, maxFractionDigits: Int) -> String {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, maxFractionDigits, .plain)
        let text = NSDecimalNumber(decimal: rounded).stringValue
        return text == "-0" ? "0" : text
    }
}

public extension WaterType {
    /// User-facing Water type name (GLOSSARY: Water type).
    var displayName: String {
        switch self {
        case .fresh: "Fresh"
        case .en13319: "EN13319"
        case .salt: "Salt"
        case .brackish: "Brackish"
        }
    }
}

public extension Entry {
    /// User-facing Entry name (GLOSSARY: Entry).
    var displayName: String {
        switch self {
        case .shore: "Shore"
        case .boat: "Boat"
        case .other: "Other"
        }
    }
}

public extension DiveLeadershipRole {
    /// User-facing leadership role name (GLOSSARY: Dive leader, Instructor).
    var displayName: String {
        switch self {
        case .diveLeader: "Dive leader"
        case .instructor: "Instructor"
        }
    }
}

public extension OwnRole {
    /// User-facing Own role name (GLOSSARY: Own role).
    var displayName: String {
        switch self {
        case .diveLeader: "Dive leader"
        case .instructor: "Instructor"
        case .student: "Student"
        }
    }
}

public extension OperatorType {
    /// User-facing Operator type name (GLOSSARY: Operator type).
    var displayName: String {
        switch self {
        case .diveShop: "Dive shop"
        case .resort: "Resort"
        case .liveaboard: "Liveaboard"
        case .other: "Other"
        }
    }
}

public extension TankGasState {
    /// User-facing Tank gas state label, converting an explicit pressure into
    /// the user's display unit system (ADR-0009).
    func displayName(in unitSystem: UnitSystem) -> String {
        switch self {
        case .full:
            return "Full"
        case .reserve:
            return "Reserve"
        case .empty:
            return "Empty"
        case let .pressure(pressure):
            let increment = unitSystem == .metric ? Decimal(string: "0.1")! : Decimal(1)
            let value = UnitConversion.displayPressure(
                pressure,
                in: unitSystem.pressureUnit,
                roundingIncrement: increment
            )
            return "\(DisplayNumber.string(value, maxFractionDigits: 1)) \(unitSystem.pressureUnit.symbol)"
        }
    }
}
