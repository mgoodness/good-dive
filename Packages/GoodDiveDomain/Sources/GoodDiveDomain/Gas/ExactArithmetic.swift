import Foundation

/// Exact rational arithmetic used by the GUE calculations so boundary values
/// (for example the D12 30 m max-gas-time of 45 min) never depend on binary
/// floating-point rounding.
struct Rational: Hashable, Comparable, Sendable {
    let numerator: Int128
    let denominator: Int128

    init(_ numerator: Int128, _ denominator: Int128 = 1) {
        precondition(denominator != 0, "Rational denominator cannot be zero")
        var n = numerator
        var d = denominator
        if d < 0 {
            n = -n
            d = -d
        }
        let divisor = Self.gcd(Self.absolute(n), d)
        self.numerator = n / divisor
        self.denominator = d / divisor
    }

    init(_ value: Int) {
        self.init(Int128(value))
    }

    static let zero = Rational(0)
    static let one = Rational(1)

    var isZero: Bool { numerator == 0 }
    var isPositive: Bool { numerator > 0 }

    var decimal: Decimal {
        let n = Decimal(string: String(numerator))!
        let d = Decimal(string: String(denominator))!
        return n / d
    }

    var intValue: Int {
        Int(numerator / denominator)
    }

    static func + (lhs: Rational, rhs: Rational) -> Rational {
        Rational(
            lhs.numerator * rhs.denominator + rhs.numerator * lhs.denominator,
            lhs.denominator * rhs.denominator
        )
    }

    static func - (lhs: Rational, rhs: Rational) -> Rational {
        Rational(
            lhs.numerator * rhs.denominator - rhs.numerator * lhs.denominator,
            lhs.denominator * rhs.denominator
        )
    }

    static func * (lhs: Rational, rhs: Rational) -> Rational {
        Rational(lhs.numerator * rhs.numerator, lhs.denominator * rhs.denominator)
    }

    static func / (lhs: Rational, rhs: Rational) -> Rational {
        precondition(rhs.numerator != 0, "Division by zero")
        return Rational(lhs.numerator * rhs.denominator, lhs.denominator * rhs.numerator)
    }

    static func < (lhs: Rational, rhs: Rational) -> Bool {
        lhs.numerator * rhs.denominator < rhs.numerator * lhs.denominator
    }

    static func <= (lhs: Rational, rhs: Rational) -> Bool {
        lhs.numerator * rhs.denominator <= rhs.numerator * lhs.denominator
    }

    func floor() -> Int128 {
        if numerator >= 0 {
            return numerator / denominator
        }
        return -((-numerator + denominator - 1) / denominator)
    }

    func ceil() -> Int128 {
        if numerator >= 0 {
            return (numerator + denominator - 1) / denominator
        }
        return -((-numerator) / denominator)
    }

    func rounded() -> Int128 {
        (self + Rational(1, 2)).floor()
    }

    /// Rounds up to the next multiple of `step` (which must be positive).
    func roundedUpToMultiple(of step: Rational) -> Rational {
        let quotient = self / step
        return Rational(quotient.ceil()) * step
    }

    /// Rounds to the nearest multiple of `step`, with half-way cases away from
    /// zero (matching `Decimal`'s `.plain` rounding).
    func roundedToNearestMultiple(of step: Rational) -> Rational {
        let quotient = self / step
        return Rational(quotient.rounded()) * step
    }

    /// Rounds to the nearest multiple of `step`, with half-way cases up.
    func roundedToNearestMultipleHalfUp(of step: Rational) -> Rational {
        let shifted = (self / step) + Rational(1, 2)
        return Rational(shifted.floor()) * step
    }

    /// Fraction digits kept when importing a `Decimal`. Derived values such as
    /// SCR are non-terminating quotients with ~38 significant digits; imported
    /// whole, their ~10^38 denominators overflow `Int128` on the first
    /// add or compare. Twelve places is exact for every GUE constant and far
    /// finer than any displayed value.
    static let decimalFractionDigits = 12

    init(decimal value: Decimal) {
        var source = value
        var bounded = Decimal()
        NSDecimalRound(&bounded, &source, Self.decimalFractionDigits, .plain)
        let string = NSDecimalNumber(decimal: bounded).stringValue
        self = Self.parse(string)
    }

    private static func parse(_ raw: String) -> Rational {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let integerDigits = String(parts.first ?? "0")
        let fractionDigits = parts.count > 1 ? String(parts[1]) : ""
        let digits = (integerDigits.isEmpty ? "0" : integerDigits) + fractionDigits
        let numerator = Int128(digits) ?? 0
        var denominator: Int128 = 1
        for _ in 0..<fractionDigits.count {
            denominator *= 10
        }
        return Rational(numerator, denominator)
    }

    private static func absolute(_ value: Int128) -> Int128 {
        value < 0 ? -value : value
    }

    private static func gcd(_ a: Int128, _ b: Int128) -> Int128 {
        var x = a
        var y = b
        while y != 0 {
            let remainder = x % y
            x = y
            y = remainder
        }
        return x == 0 ? 1 : x
    }
}

enum GUENativeUnits {
    static let mbarPerPsi = Rational(689_475_729, 10_000_000)
    static let millilitresPerCubicFoot = Rational(28_316_846_592, 1_000_000)

    static func depth(_ depth: Depth, unitSystem: UnitSystem) -> Rational {
        switch unitSystem {
        case .metric:
            return Rational(Int128(depth.millimetres), 1_000)
        case .imperial:
            let feet = Rational(Int128(depth.millimetres) * 10, 3_048)
            return feet.roundedToNearestMultiple(of: Rational(1, 100))
        }
    }

    static func pressure(_ pressure: Pressure, unitSystem: UnitSystem) -> Rational {
        switch unitSystem {
        case .metric:
            return Rational(Int128(pressure.millibars), 1_000)
        case .imperial:
            // Cylinder rated pressures and GUE pressures are specified in
            // whole or 0.05 psi increments; recovering that precision keeps a
            // 3000 psi cylinder exactly 3000 psi rather than 3000.004 psi
            // after canonical mbar storage (ADR-0009).
            let psi = Rational(Int128(pressure.millibars)) / mbarPerPsi
            return psi.roundedToNearestMultiple(of: Rational(1, 20))
        }
    }

    static func exactPressure(_ pressure: Pressure, unitSystem: UnitSystem) -> Rational {
        switch unitSystem {
        case .metric:
            return Rational(Int128(pressure.millibars), 1_000)
        case .imperial:
            return Rational(Int128(pressure.millibars)) / mbarPerPsi
        }
    }

    static func canonicalPressure(_ value: Rational, unitSystem: UnitSystem) -> Pressure {
        let mbar: Rational
        switch unitSystem {
        case .metric:
            mbar = value * Rational(1_000)
        case .imperial:
            mbar = value * mbarPerPsi
        }
        return Pressure(millibars: Int64(mbar.rounded()))
    }

    static func volumeLitres(_ volume: Volume) -> Rational {
        Rational(Int128(volume.millilitres), 1_000)
    }

    static func volumeCubicFeet(_ volume: Volume) -> Rational {
        let cubicFeet = Rational(Int128(volume.millilitres)) / millilitresPerCubicFoot
        return cubicFeet.roundedToNearestMultiple(of: Rational(1, 100))
    }

    static func canonicalVolume(_ value: Rational, unitSystem: UnitSystem) -> Volume {
        let millilitres: Rational
        switch unitSystem {
        case .metric:
            millilitres = value * Rational(1_000)
        case .imperial:
            millilitres = value * millilitresPerCubicFoot
        }
        return Volume(millilitres: Int64(millilitres.rounded()))
    }
}
