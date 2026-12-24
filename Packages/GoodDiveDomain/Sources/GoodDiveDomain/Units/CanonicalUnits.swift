// Canonical SI fixed-point quantities (ADR-0009).
//
// Every quantity is stored in its canonical SI subunit as an `Int64`:
// depth in millimetres, pressure in millibars, temperature in 0.01 °C,
// volume in millilitres and mass in grams. `Int64` covers the full physical
// range of every quantity with room to spare (e.g. 1000 km of depth, 9 million
// bar of pressure) while keeping cross-platform arithmetic deterministic.

/// A canonical fixed-point quantity that native units convert into.
public protocol CanonicalQuantity: Hashable, Sendable, Codable {}

/// A length stored as fixed-point millimetres.
public struct Depth: CanonicalQuantity {
    public let millimetres: Int64

    public init(millimetres: Int64) {
        self.millimetres = millimetres
    }
}

/// A pressure stored as fixed-point millibars.
public struct Pressure: CanonicalQuantity {
    public let millibars: Int64

    public init(millibars: Int64) {
        self.millibars = millibars
    }
}

/// A temperature stored as fixed-point hundredths of a degree Celsius.
public struct Temperature: CanonicalQuantity {
    public let centidegreesCelsius: Int64

    public init(centidegreesCelsius: Int64) {
        self.centidegreesCelsius = centidegreesCelsius
    }
}

/// A volume stored as fixed-point millilitres.
public struct Volume: CanonicalQuantity {
    public let millilitres: Int64

    public init(millilitres: Int64) {
        self.millilitres = millilitres
    }
}

/// A mass stored as fixed-point grams.
public struct Mass: CanonicalQuantity {
    public let grams: Int64

    public init(grams: Int64) {
        self.grams = grams
    }
}
