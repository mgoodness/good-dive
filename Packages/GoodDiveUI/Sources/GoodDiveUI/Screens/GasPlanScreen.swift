import SwiftUI
import GoodDiveDomain

/// Gas plan screen (SPEC §6.3, prototype variant 6; feature ticket #42 fills in
/// this body).
public struct GasPlanScreen: View {
    @Environment(AppShellViewModel.self) private var shell
    @Environment(\.goodDiveStore) private var store

    public init() {}

    public var body: some View {
        ScreenPlaceholder(
            title: "Gas plan",
            message: "Cylinder-set drop-down picker, notecard-layout table, and the secondary Print notecards dialog.",
            ticket: "42"
        )
    }
}
