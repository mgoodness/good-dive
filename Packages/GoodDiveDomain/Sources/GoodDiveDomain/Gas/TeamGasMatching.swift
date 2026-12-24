import Foundation

/// Converts cylinder pressure to gas volume (and back) using GUE's ideal-gas
/// conventions in the pinned unit system.
public enum CylinderGasConversion {
    /// The cylinder set's rated fill pressure in its pinned native unit
    /// (bar metric, psi imperial).
    public static func fillPressureNative(
        cylinderSet: CylinderSet,
        unitSystem: UnitSystem
    ) -> Decimal {
        NativeCylinderSet(cylinderSet: cylinderSet, unitSystem: unitSystem).fill.decimal
    }

    public static func volume(
        forPressure pressure: Pressure,
        cylinderSet: CylinderSet,
        unitSystem: UnitSystem
    ) -> Volume {
        let cylinder = NativeCylinderSet(cylinderSet: cylinderSet, unitSystem: unitSystem)
        let nativePressure = GUENativeUnits.pressure(pressure, unitSystem: unitSystem)
        let volume = cylinder.volume(forPressure: nativePressure)
        return GUENativeUnits.canonicalVolume(volume, unitSystem: unitSystem)
    }

    public static func pressure(
        forVolume volume: Volume,
        cylinderSet: CylinderSet,
        unitSystem: UnitSystem
    ) -> Pressure {
        let cylinder = NativeCylinderSet(cylinderSet: cylinderSet, unitSystem: unitSystem)
        let nativeVolume: Rational
        switch unitSystem {
        case .metric:
            nativeVolume = GUENativeUnits.volumeLitres(volume)
        case .imperial:
            nativeVolume = GUENativeUnits.volumeCubicFeet(volume)
        }
        let pressure = cylinder.pressure(forVolume: nativeVolume)
        return GUENativeUnits.canonicalPressure(pressure, unitSystem: unitSystem)
    }
}

public struct TeamGasMatchingMember: Hashable, Sendable {
    public let id: UUID
    public let name: String?
    public let cylinderSet: CylinderSet
    public let minimumGas: Pressure?

    public init(
        id: UUID,
        name: String? = nil,
        cylinderSet: CylinderSet,
        minimumGas: Pressure? = nil
    ) {
        self.id = id
        self.name = name
        self.cylinderSet = cylinderSet
        self.minimumGas = minimumGas
    }
}

public struct TeamGasMatchingMemberResult: Hashable, Sendable {
    public let memberID: UUID
    public let name: String?
    public let totalVolumeNative: Decimal
    public let availableVolumeNative: Decimal
    public let shareVolumeNative: Decimal
    public let matchedShareVolumeNative: Decimal
    public let sharePressureNativeExact: Decimal
    public let turnPressureExactNative: Decimal
    public let turnPressureNative: Int?
    public let turnPressure: Pressure?
    public let isInsufficientGas: Bool
}

public struct TeamGasMatchingResult: Hashable, Sendable {
    public let unitSystem: UnitSystem
    public let rule: GasRule
    public let limitingVolume: Volume
    public let limitingVolumeNative: Decimal
    public let limitingMemberID: UUID?
    public let members: [TeamGasMatchingMemberResult]

    public func member(id: UUID) -> TeamGasMatchingMemberResult? {
        members.first { $0.memberID == id }
    }
}

/// Matches a team's gas by volume for dissimilar cylinder sets: the
/// lowest-volume diver limits everyone (SPEC §5.3).
public enum TeamGasMatching {
    public static func match(
        members: [TeamGasMatchingMember],
        rule: GasRule,
        unitSystem: UnitSystem
    ) -> TeamGasMatchingResult {
        let constants = GUEConstants.forUnitSystem(unitSystem)
        let turnStep = Rational(decimal: constants.turnPressureRoundingStep)

        struct Prepared {
            let member: TeamGasMatchingMember
            let cylinder: NativeCylinderSet
            let totalVolume: Rational
            let availableVolume: Rational
            let shareVolume: Rational
        }

        let prepared: [Prepared] = members.map { member in
            let cylinder = NativeCylinderSet(cylinderSet: member.cylinderSet, unitSystem: unitSystem)
            let totalVolume = cylinder.volume(forPressure: cylinder.fill)
            let mgVolume: Rational
            if let minimumGas = member.minimumGas {
                let mgNative = GUENativeUnits.pressure(minimumGas, unitSystem: unitSystem)
                mgVolume = cylinder.volume(forPressure: mgNative)
            } else {
                mgVolume = .zero
            }
            let rawAvailable = totalVolume - mgVolume
            let available = rawAvailable.isPositive ? rawAvailable : .zero
            let shareVolume = available * rule.shareFraction
            return Prepared(
                member: member,
                cylinder: cylinder,
                totalVolume: totalVolume,
                availableVolume: available,
                shareVolume: shareVolume
            )
        }

        let limiting = prepared.map(\.shareVolume).min() ?? .zero
        let limitingMember = prepared.min { lhs, rhs in
            if lhs.shareVolume == rhs.shareVolume {
                return lhs.member.id.uuidString < rhs.member.id.uuidString
            }
            return lhs.shareVolume < rhs.shareVolume
        }?.member.id

        let results: [TeamGasMatchingMemberResult] = prepared.map { item in
            let sharePressure = item.cylinder.pressure(forVolume: limiting)
            let turnRaw = item.cylinder.fill - sharePressure
            let insufficient = !limiting.isPositive
            let roundedTurn = turnRaw.roundedUpToMultiple(of: turnStep)
            return TeamGasMatchingMemberResult(
                memberID: item.member.id,
                name: item.member.name,
                totalVolumeNative: item.totalVolume.decimal,
                availableVolumeNative: item.availableVolume.decimal,
                shareVolumeNative: item.shareVolume.decimal,
                matchedShareVolumeNative: limiting.decimal,
                sharePressureNativeExact: sharePressure.decimal,
                turnPressureExactNative: turnRaw.decimal,
                turnPressureNative: insufficient ? nil : Int(roundedTurn.intValue),
                turnPressure: insufficient
                    ? nil
                    : GUENativeUnits.canonicalPressure(roundedTurn, unitSystem: unitSystem),
                isInsufficientGas: insufficient
            )
        }

        return TeamGasMatchingResult(
            unitSystem: unitSystem,
            rule: rule,
            limitingVolume: GUENativeUnits.canonicalVolume(limiting, unitSystem: unitSystem),
            limitingVolumeNative: limiting.decimal,
            limitingMemberID: limitingMember,
            members: results
        )
    }
}
