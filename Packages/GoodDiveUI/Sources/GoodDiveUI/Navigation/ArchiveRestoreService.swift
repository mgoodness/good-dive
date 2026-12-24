import Foundation
import GoodDiveDomain

/// Failure modes for starting an archive restore (ADR-0011).
public enum RestoreArchiveError: Error, Equatable, Sendable, LocalizedError {
    case unavailable

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Archive restore is not available yet"
        }
    }
}

/// Seam for the in-app archive restore action in Settings (SPEC §3, §6.2).
public protocol ArchiveRestoreService: Sendable {
    func restore(
        archiveData: Data,
        mode: ArchiveRestoreMode,
        confirmDeletions: Bool
    ) async throws -> ArchiveRestoreOutcome
}

/// Default service for environments without a store; app builds inject
/// `StoreArchiveRestoreService`.
public struct UnavailableArchiveRestoreService: ArchiveRestoreService {
    public init() {}

    public func restore(
        archiveData: Data,
        mode: ArchiveRestoreMode,
        confirmDeletions: Bool
    ) async throws -> ArchiveRestoreOutcome {
        throw RestoreArchiveError.unavailable
    }
}

/// Offline restore implementation backed by `GoodDiveStore` and the versioned
/// `ArchiveRestorer`: validates schema, reconciles by canonical identity, and
/// never deletes existing data without explicit confirmation.
public struct StoreArchiveRestoreService: ArchiveRestoreService {
    public let store: any GoodDiveStore
    private let now: @Sendable () -> Date

    public init(
        store: any GoodDiveStore,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.now = now
    }

    public func restore(
        archiveData: Data,
        mode: ArchiveRestoreMode,
        confirmDeletions: Bool
    ) async throws -> ArchiveRestoreOutcome {
        try await ArchiveRestorer().restore(
            archiveData,
            into: store,
            options: ArchiveRestoreOptions(
                mode: mode,
                confirmDeletions: confirmDeletions,
                now: now()
            )
        )
    }
}
