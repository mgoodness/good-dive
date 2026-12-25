import Foundation
import GoodDiveDomain

/// Failure modes for starting an export archive (ADR-0011).
public enum ExportArchiveError: Error, Equatable, Sendable, LocalizedError {
    case unavailable

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Export archive is not available yet"
        }
    }
}

/// Seam for the versioned export archive action in Settings.
public protocol ExportArchiveService: Sendable {
    func exportArchive() async throws -> URL
}

/// Default service used by previews/environments where no archive store is
/// wired; app builds inject `StoreExportArchiveService`.
public struct UnavailableExportArchiveService: ExportArchiveService {
    public init() {}

    public func exportArchive() async throws -> URL {
        throw ExportArchiveError.unavailable
    }
}

/// Offline export implementation backed by the `GoodDiveStore` seam and the
/// versioned `ArchiveExporter` (SPEC §3, §6.2, §6.4; ADR-0011). Writes a
/// timestamped `.zip` into the configured destination directory (Documents by
/// default) and returns its URL.
public struct StoreExportArchiveService: ExportArchiveService {
    public let store: any GoodDiveStore
    public let directory: URL
    public let appVersion: String
    public let includeCSVSummary: Bool
    private let now: @Sendable () -> Date

    public init(
        store: any GoodDiveStore,
        directory: URL? = nil,
        appVersion: String? = nil,
        includeCSVSummary: Bool = true,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.directory = directory ?? Self.defaultDirectory()
        self.appVersion = appVersion ?? Self.defaultAppVersion()
        self.includeCSVSummary = includeCSVSummary
        self.now = now
    }

    public func exportArchive() async throws -> URL {
        let exportedAt = now()
        let data = try await ArchiveExporter().export(
            from: store,
            exportedAt: exportedAt,
            appVersion: appVersion,
            includeCSVSummary: includeCSVSummary
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(Self.filename(for: exportedAt))
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func defaultAppVersion() -> String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            ?? "1.0.0"
    }

    private static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    private static func filename(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "GoodDive-archive-\(formatter.string(from: date)).zip"
    }
}
