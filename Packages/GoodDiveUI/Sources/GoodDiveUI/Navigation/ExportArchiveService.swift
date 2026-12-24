import Foundation

/// Failure modes for starting an export archive (ADR-0011).
public enum ExportArchiveError: Error, Equatable, Sendable, LocalizedError {
    case unavailable

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Export archive is not available yet"
        }
    }
}

/// Seam for the versioned export archive action in Settings (#34 provides the
/// real implementation; the shell ships a disabled/unavailable default so the
/// screen and its tests work offline).
public protocol ExportArchiveService: Sendable {
    func exportArchive() async throws -> URL
}

/// Default service used until the archive implementation is wired in.
public struct UnavailableExportArchiveService: ExportArchiveService {
    public init() {}

    public func exportArchive() async throws -> URL {
        throw ExportArchiveError.unavailable
    }
}
