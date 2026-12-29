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

    /// Deterministic `yyyy-MM-dd HH:mm` rendering of a real instant (not a Dive
    /// start) in the supplied calendar.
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

    /// `yyyy-MM-dd` rendering of a **Dive start**. It has no zone, so the
    /// text is identical on every device (ADR-0015).
    static func dateTime(_ start: LocalDateTime) -> String {
        start.dateTimeText
    }

    // MARK: Trip dates

    /// Stored **Trip** day range: both days, one open end, or nil when undated
    /// (GLOSSARY: Trip, Local date; ADR-0019).
    static func tripDays(startDay: LocalDate?, endDay: LocalDate?) -> String? {
        switch (startDay, endDay) {
        case let (start?, end?):
            return "\(start.dateText) – \(end.dateText)"
        case let (start?, nil):
            return "From \(start.dateText)"
        case let (nil, end?):
            return "Until \(end.dateText)"
        case (nil, nil):
            return nil
        }
    }

    // MARK: Measurements

    /// Numeric depth display value (no unit) rounded to the display increment:
    /// 0.1 m metric or whole feet imperial.
    static func depthValue(_ depth: Depth, in unitSystem: UnitSystem) -> String {
        let increment = unitSystem == .metric ? Decimal(string: "0.1")! : Decimal(1)
        let value = UnitConversion.displayDepth(
            depth,
            in: unitSystem.depthUnit,
            roundingIncrement: increment
        )
        return formatted(value, maxFractionDigits: 1)
    }

    static func depth(_ depth: Depth, in unitSystem: UnitSystem) -> String {
        "\(depthValue(depth, in: unitSystem)) \(unitSystem.depthUnit.symbol)"
    }

    /// Numeric pressure display value (no unit) rounded to the display
    /// increment: 0.1 bar metric or whole psi imperial.
    static func pressureValue(_ pressure: Pressure, in unitSystem: UnitSystem) -> String {
        let increment = unitSystem == .metric ? Decimal(string: "0.1")! : Decimal(1)
        let value = UnitConversion.displayPressure(
            pressure,
            in: unitSystem.pressureUnit,
            roundingIncrement: increment
        )
        return formatted(value, maxFractionDigits: 1)
    }

    static func pressure(_ pressure: Pressure, in unitSystem: UnitSystem) -> String {
        "\(pressureValue(pressure, in: unitSystem)) \(unitSystem.pressureUnit.symbol)"
    }

    /// Numeric volume display value (no unit) rounded to the display increment:
    /// 0.1 L metric or 0.01 ft³ imperial, matching cylinder capacity precision.
    static func volumeValue(_ volume: Volume, in unitSystem: UnitSystem) -> String {
        let increment =
            unitSystem == .metric
            ? Decimal(string: "0.1")!
            : Decimal(string: "0.01")!
        let value = UnitConversion.displayVolume(
            volume,
            in: unitSystem.volumeUnit,
            roundingIncrement: increment
        )
        return formatted(value, maxFractionDigits: 2)
    }

    static func volume(_ volume: Volume, in unitSystem: UnitSystem) -> String {
        "\(volumeValue(volume, in: unitSystem)) \(unitSystem.volumeUnit.symbol)"
    }

    /// Tank volume as the user expects to read it: water capacity in litres
    /// for metric, nominal gas volume in cubic feet for imperial (never the
    /// converted water capacity; ADR-0009).
    static func tankVolume(_ cylinder: Cylinder, in unitSystem: UnitSystem) -> String {
        tankVolume(cylinder, count: .single, in: unitSystem)
    }

    /// Tank volume for a single or doubles cylinder set; doubles double the
    /// single-cylinder volume before display rounding.
    static func tankVolume(
        _ cylinder: Cylinder,
        count: CylinderCount,
        in unitSystem: UnitSystem
    ) -> String {
        let multiplier = Int64(count.cylinderCount)
        switch unitSystem {
        case .metric:
            let total = Volume(millilitres: cylinder.waterCapacity.millilitres * multiplier)
            return volume(total, in: .metric)
        case .imperial:
            return CylinderPresetCatalog.tankGasVolumeText(for: cylinder, count: count)
        }
    }

    /// Gas supply summary line: tank volume, rated pressure and cylinder count.
    static func gasSupplySubtitle(_ cylinderSet: CylinderSet, in unitSystem: UnitSystem) -> String {
        let cylinder = cylinderSet.cylinder
        let count = cylinderSet.count == .doubles ? "Doubles" : "Single"
        return
            "\(tankVolume(cylinder, count: cylinderSet.count, in: unitSystem)) · \(pressure(cylinder.ratedPressure, in: unitSystem)) · \(count)"
    }

    static func temperature(_ temperature: Temperature, in unitSystem: UnitSystem) -> String {
        let value = UnitConversion.displayTemperature(
            temperature,
            in: unitSystem.temperatureUnit,
            roundingIncrement: Decimal(string: "0.1")!
        )
        let unit = unitSystem.temperatureUnit.symbol
        return "\(formatted(value, maxFractionDigits: 1)) \(unit)"
    }

    static func weight(_ mass: Mass, in unitSystem: UnitSystem) -> String {
        let value = WeightRounding.displayWeight(mass, in: unitSystem)
        let unit = unitSystem.massUnit.symbol
        return "\(formatted(value, maxFractionDigits: 1)) \(unit)"
    }

    /// Weight carried is shown at 0.1 precision (not the 1 lb / 0.5 kg
    /// recommendation rounding), so what the diver entered reads back.
    static func weightCarried(_ mass: Mass, in unitSystem: UnitSystem) -> String {
        "\(weightCarriedValue(mass, in: unitSystem)) \(unitSystem.massUnit.symbol)"
    }

    static func weightCarriedValue(_ mass: Mass, in unitSystem: UnitSystem) -> String {
        let value = UnitConversion.displayMass(
            mass,
            in: unitSystem.massUnit,
            roundingIncrement: Decimal(string: "0.1")!
        )
        return formatted(value, maxFractionDigits: 1)
    }

    static func scr(_ scr: SCR) -> String {
        let unit = scr.unitSystem.scrUnitSymbol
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
        entry.displayName
    }

    static func waterType(_ waterType: WaterType) -> String {
        waterType.displayName
    }

    static func tankGasState(_ state: TankGasState, in unitSystem: UnitSystem) -> String {
        state.displayName(in: unitSystem)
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
        OverrideFieldKey(rawOrAlias: key)?.displayName ?? key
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
            return "\(formatted(converted, maxFractionDigits: 1)) \(unitSystem.volumeUnit.symbol)"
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

extension DiveDisplayFormat {
    /// Distribution and note line under the Weight carried total, or nil when
    /// there is neither.
    static func weightCarriedDetail(_ carried: WeightCarried, in unitSystem: UnitSystem) -> String? {
        var parts: [String] = []
        if let distribution = carried.distribution {
            parts.append(
                WeightDistribution.Bucket.allCases
                    .map { "\($0.detailLabel) \(weightCarried(distribution[$0], in: unitSystem))" }
                    .joined(separator: " · ")
            )
        }
        if let note = carried.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            parts.append(note)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " — ")
    }
}

extension WeightDistribution.Bucket {
    /// Short label in the Weight carried detail line.
    var detailLabel: String {
        switch self {
        case .ditchable: "Ditchable"
        case .backplate: "Backplate"
        case .trimPockets: "Trim"
        }
    }

    /// Label of the Weight carried editor field.
    var editorLabel: String {
        switch self {
        case .ditchable: "Ditchable"
        case .backplate: "Backplate / P-weight"
        case .trimPockets: "Trim pockets"
        }
    }

    /// Label of a Weight check distribution field and summary segment.
    var weightCheckFieldLabel: String {
        switch self {
        case .ditchable: "Ditchable"
        case .backplate: "Plate / P-weight"
        case .trimPockets: "Trim pockets"
        }
    }

    /// Bucket name in a Weight check validation message.
    var weightCheckIssueLabel: String {
        switch self {
        case .ditchable: "ditchable"
        case .backplate: "backplate / P-weight"
        case .trimPockets: "trim pockets"
        }
    }
}
