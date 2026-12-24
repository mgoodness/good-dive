import Foundation

/// A native unit that converts to and from a canonical fixed-point quantity.
public protocol MeasurementUnit: Hashable, Sendable, Codable {
    associatedtype Quantity: CanonicalQuantity

    /// The unit system this native unit belongs to.
    var unitSystem: UnitSystem { get }

    /// Converts a value in this unit to its canonical fixed-point quantity.
    func canonical(from value: Decimal) -> Quantity
}

/// Depth units available for import and display.
public enum DepthUnit: String, Codable, Sendable, CaseIterable, MeasurementUnit {
    case metres
    case feet

    public typealias Quantity = Depth

    public var unitSystem: UnitSystem {
        switch self {
        case .metres: .metric
        case .feet: .imperial
        }
    }

    public func canonical(from value: Decimal) -> Depth {
        UnitConversion.depth(value, in: self)
    }
}

/// Pressure units available for import and display.
public enum PressureUnit: String, Codable, Sendable, CaseIterable, MeasurementUnit {
    case bar
    case psi

    public typealias Quantity = Pressure

    public var unitSystem: UnitSystem {
        switch self {
        case .bar: .metric
        case .psi: .imperial
        }
    }

    public func canonical(from value: Decimal) -> Pressure {
        UnitConversion.pressure(value, in: self)
    }
}

/// Temperature units available for import and display.
public enum TemperatureUnit: String, Codable, Sendable, CaseIterable, MeasurementUnit {
    case celsius
    case fahrenheit

    public typealias Quantity = Temperature

    public var unitSystem: UnitSystem {
        switch self {
        case .celsius: .metric
        case .fahrenheit: .imperial
        }
    }

    public func canonical(from value: Decimal) -> Temperature {
        UnitConversion.temperature(value, in: self)
    }
}

/// Volume units available for import and display.
public enum VolumeUnit: String, Codable, Sendable, CaseIterable, MeasurementUnit {
    case litres
    case cubicFeet

    public typealias Quantity = Volume

    public var unitSystem: UnitSystem {
        switch self {
        case .litres: .metric
        case .cubicFeet: .imperial
        }
    }

    public func canonical(from value: Decimal) -> Volume {
        UnitConversion.volume(value, in: self)
    }
}

/// Mass units available for import and display.
public enum MassUnit: String, Codable, Sendable, CaseIterable, MeasurementUnit {
    case kilograms
    case pounds

    public typealias Quantity = Mass

    public var unitSystem: UnitSystem {
        switch self {
        case .kilograms: .metric
        case .pounds: .imperial
        }
    }

    public func canonical(from value: Decimal) -> Mass {
        UnitConversion.mass(value, in: self)
    }
}
