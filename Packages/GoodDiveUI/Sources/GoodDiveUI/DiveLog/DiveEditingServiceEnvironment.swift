import SwiftUI
import GoodDiveDomain

private struct DiveEditingServiceEnvironmentKey: EnvironmentKey {
    static let defaultValue: DiveEditingService? = nil
}

extension EnvironmentValues {
    /// Shared store-backed editing service so Split/Merge records stay alive
    /// across the dive log and dive detail screens (#40).
    ///
    /// `GoodDiveRootView` injects one instance per store; feature screens
    /// construct a local fallback when the environment value is absent.
    var diveEditingService: DiveEditingService? {
        get { self[DiveEditingServiceEnvironmentKey.self] }
        set { self[DiveEditingServiceEnvironmentKey.self] = newValue }
    }
}
