import SwiftUI
import GoodDiveDomain

private struct GoodDiveStoreEnvironmentKey: EnvironmentKey {
    static let defaultValue: any GoodDiveStore = InMemoryGoodDiveStore()
}

private struct ExportArchiveServiceEnvironmentKey: EnvironmentKey {
    static let defaultValue: any ExportArchiveService = UnavailableExportArchiveService()
}

public extension EnvironmentValues {
    /// Environment-injected `GoodDiveStore` seam (ADR-0008).
    ///
    /// Feature screens read this (or `AppShellViewModel.store`) and never touch
    /// SwiftData model classes directly. The default is an offline in-memory
    /// store so previews and tests never require CloudKit or network access.
    var goodDiveStore: any GoodDiveStore {
        get { self[GoodDiveStoreEnvironmentKey.self] }
        set { self[GoodDiveStoreEnvironmentKey.self] = newValue }
    }

    /// Seam for the Settings export archive action (defaults to unavailable
    /// for previews/tests; `GoodDiveRootView` injects the real store-backed
    /// `StoreExportArchiveService`).
    var exportArchiveService: any ExportArchiveService {
        get { self[ExportArchiveServiceEnvironmentKey.self] }
        set { self[ExportArchiveServiceEnvironmentKey.self] = newValue }
    }
}
