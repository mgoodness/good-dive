import SwiftUI
import GoodDiveDomain

/// Equipment & weights screen (SPEC §6.2–6.4; issue #41).
///
/// Shows equipment configurations (cylinder set with valves/manifold, exposure
/// suit, rig, accessories), the weight-check entry form, the weight
/// recommendation with anchor basis/deltas/confidence/withheld states and
/// pin/exclude/Override controls, and the offline pre-dive lookup panel.
/// Weight recommendations never print (SPEC §2.3).
public struct EquipmentAndWeightsScreen: View {
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        EquipmentAndWeightsContent(store: store)
    }
}
