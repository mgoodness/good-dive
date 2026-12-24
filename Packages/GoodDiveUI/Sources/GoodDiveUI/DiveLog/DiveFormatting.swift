import Foundation
import GoodDiveDomain

/// Deterministic display formatting for dive log and dive detail views.
///
/// Every value comes from canonical SI storage (ADR-0009); conversion and
/// rounding happen only on the presented copy and never rewrite stored values.
enum DiveDisplayFormat {
    // MARK: Time and duration

    /// Stopwatch-style duration such as `42:10` or `1:05:00`.
    static func duration(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3_600
        let minutes = (clamped % 3_600) / 60
        let remainder = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }

    static func duration(_ duration: DeviceDuration) -> String {
        self.duration(seconds: duration.seconds)
    }

    /// Deterministic `yyyy-MM-dd HH:mm` rendering in the supplied time zone.
    static func dateTime(
        _ date: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        var working = calendar
        working.locale = locale
        let parts = working.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%04d-%02d-%02d %02d:%02d",
            parts.year ?? 0,
            parts.month ?? 0,
            parts.day ?? 0,
            parts.hour ?? 0,
            parts.minute ?? 0
        )
    }

    static func dateTime(
        _ date: Date,
        timeZone: TimeZone,
        locale: Locale
    ) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        return dateTime(date, calendar: calendar, locale: locale)
    }

    /// Short time-of-day rendering `HH:mm`.
    static func timeOfDay(
        _ date: Date,
        timeZone: TimeZone,
        locale: Locale
    ) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    // MARK: Measurements

    static func depth(_ depth: Depth, in unitSystem: UnitSystem) -> String {
        let increment = unitSystem == .metric ? Decimal(string: "0.1")! : Decimal(1)
        let value = UnitConversion.displayDepth(
            depth,
            in: unitSystem.depthUnit,
            roundingIncrement: increment
        )
        let unit = unitSystem == .metric ? "m" : "ft"
        return "\(formatted(value, maxFractionDigits: 1)) \(unit)"
    }

    static func pressure(_ pressure: Pressure, in unitSystem: UnitSystem) -> String {
        let increment = unitSystem == .metric ? Decimal(string: "0.1")! : Decimal(1)
        let value = UnitConversion.displayPressure(
            pressure,
            in: unitSystem.pressureUnit,
            roundingIncrement: increment
        )
        let unit = unitSystem == .metric ? "bar" : "psi"
        return "\(formatted(value, maxFractionDigits: 1)) \(unit)"
    }

    static func temperature(_ temperature: Temperature, in unitSystem: UnitSystem) -> String {
        let value = UnitConversion.displayTemperature(
            temperature,
            in: unitSystem.temperatureUnit,
            roundingIncrement: Decimal(string: "0.1")!
        )
        let unit = unitSystem == .metric ? "°C" : "°F"
        return "\(formatted(value, maxFractionDigits: 1)) \(unit)"
    }

    static func weight(_ mass: Mass, in unitSystem: UnitSystem) -> String {
        let value = WeightRounding.displayWeight(mass, in: unitSystem)
        let unit = unitSystem == .metric ? "kg" : "lb"
        return "\(formatted(value, maxFractionDigits: 1)) \(unit)"
    }

    static func scr(_ scr: SCR) -> String {
        let unit = scr.unitSystem == .metric ? "L/min" : "ft³/min"
        return "\(scr.displayString) \(unit)"
    }

    static func formatted(_ value: Decimal, maxFractionDigits: Int) -> String {
        var source = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, maxFractionDigits, .plain)
        let text = NSDecimalNumber(decimal: rounded).stringValue
        return text == "-0" ? "0" : text
    }

    // MARK: Domain labels

    static func entry(_ entry: Entry) -> String {
        switch entry {
        case .shore: "Shore"
        case .boat: "Boat"
        case .other: "Other"
        }
    }

    static func waterType(_ waterType: WaterType) -> String {
        switch waterType {
        case .fresh: "Fresh"
        case .en13319: "EN13319"
        case .salt: "Salt"
        case .brackish: "Brackish"
        }
    }

    static func tankGasState(_ state: TankGasState, in unitSystem: UnitSystem) -> String {
        switch state {
        case .full: "Full"
        case .reserve: "Reserve"
        case .empty: "Empty"
        case let .pressure(pressure): self.pressure(pressure, in: unitSystem)
        }
    }

    static func gasState(_ state: TankGasState) -> String {
        switch state {
        case .full: "Full"
        case .reserve: "Reserve"
        case .empty: "Empty"
        case .pressure: "At pressure"
        }
    }

    static func weightOutcome(_ outcome: WeightCheckOutcome, in unitSystem: UnitSystem) -> String {
        switch outcome {
        case let .neutral(stopDepth, reserveGas):
            var parts = ["Neutral"]
            if let stopDepth {
                parts.append("at \(depth(stopDepth, in: unitSystem))")
            }
            if let reserveGas {
                parts.append("with \(pressure(reserveGas, in: unitSystem)) reserve")
            }
            return parts.joined(separator: " ")
        case let .overweighted(amount):
            return "Overweighted by \(weight(amount, in: unitSystem))"
        case let .underweighted(amount):
            return "Underweighted by \(weight(amount, in: unitSystem))"
        }
    }

    static func pressureGapReason(_ reason: PressureGapReason) -> String {
        switch reason {
        case .aiOff: "AI off"
        case .noSignal90SecondsPlus: "No signal 90 s+"
        case .noSignal30Seconds: "No signal 30 s"
        case .transmitterNotPaired: "Transmitter not paired"
        case .unknownSentinel: "No pressure reading"
        }
    }

    static func scrUnavailableReason(_ reason: SCRUnavailabilityReason) -> String {
        switch reason {
        case .noPrimaryGasSupply: "No primary gas supply"
        case .multipleGasSupplies: "Multiple gas supplies"
        case .missingPressureReadings: "Missing pressure readings"
        case .nonPositivePressureDrop: "No pressure drop over the in-water window"
        case .missingDuration: "Missing in-water duration"
        case .nonPositiveDuration: "Duration must be positive"
        case .missingDepth: "Missing depth data"
        case .missingCylinderCapacity: "Missing cylinder capacity"
        }
    }

    static func overrideSource(_ source: OverrideSource) -> String {
        switch source {
        case .userEntered: "User entered"
        case .imported: "Imported"
        case .derived: "Derived"
        }
    }

    static func overrideField(_ key: String) -> String {
        switch key {
        case SCRFieldKey.scr, "scr": "SCR"
        case SCRFieldKey.startPressure, "startPressure": "Start pressure"
        case SCRFieldKey.endPressure, "endPressure": "End pressure"
        case SCRFieldKey.duration, "duration": "Duration"
        case SCRFieldKey.averageDepth, "averageDepth": "Average depth"
        case "diveNumber": "Dive number"
        default: key
        }
    }

    static func overrideValue(_ value: OverrideValue, in unitSystem: UnitSystem) -> String {
        switch value {
        case let .depth(depth):
            return self.depth(depth, in: unitSystem)
        case let .pressure(pressure):
            return self.pressure(pressure, in: unitSystem)
        case let .temperature(temperature):
            return self.temperature(temperature, in: unitSystem)
        case let .volume(volume):
            let converted = UnitConversion.displayVolume(
                volume,
                in: unitSystem.volumeUnit,
                roundingIncrement: Decimal(string: "0.1")!
            )
            return "\(formatted(converted, maxFractionDigits: 1)) \(unitSystem == .metric ? "L" : "ft³")"
        case let .mass(mass):
            return weight(mass, in: unitSystem)
        case let .duration(duration):
            return self.duration(duration)
        case let .text(text):
            return text
        case let .number(number):
            return formatted(number, maxFractionDigits: 2)
        case let .boolean(boolean):
            return boolean ? "Yes" : "No"
        }
    }
}
