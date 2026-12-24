import SwiftUI
import GoodDiveDomain

/// Equipment & weights screen (SPEC §6.2–6.4; feature ticket #41 fills in this
/// body).
public struct EquipmentAndWeightsScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        ScreenPlaceholder(
            title: "Equipment & weights",
            message: "Equipment configurations, weight recommendation with anchor basis and deltas, weight-check entry form, and offline pre-dive lookup.",
            ticket: "41"
        )
    }
}
