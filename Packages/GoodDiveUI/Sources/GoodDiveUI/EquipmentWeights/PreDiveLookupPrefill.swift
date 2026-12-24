import Foundation
import GoodDiveDomain

/// Prefill inputs for the offline pre-dive weight lookup panel.
///
/// A dive's weight-check card passes that dive's configuration and water type
/// (the linked check's values win when present) so the same panel is reachable
/// from dive detail and from Equipment & weights (SPEC §6.4).
public struct PreDiveLookupPrefill: Equatable, Hashable, Sendable {
    public let configurationID: UUID?
    public let waterType: WaterType?

    public init(configurationID: UUID? = nil, waterType: WaterType? = nil) {
        self.configurationID = configurationID
        self.waterType = waterType
    }

    public static func from(dive: Dive, check: WeightCheck? = nil) -> PreDiveLookupPrefill {
        PreDiveLookupPrefill(
            configurationID: check?.equipmentConfigurationID ?? dive.equipmentConfigurationID,
            waterType: check?.waterType ?? dive.waterType
        )
    }
}
