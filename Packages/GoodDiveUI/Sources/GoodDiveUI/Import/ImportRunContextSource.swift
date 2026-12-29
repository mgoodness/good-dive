import Foundation
import GoodDiveImport
#if os(iOS)
    import UIKit
#endif

/// Source of the local import diagnostics context (#95).
///
/// The pure initialiser takes fixed values so previews and tests never read
/// the running bundle or device; `current()` performs the resource lookups at
/// the app boundary.
public struct ImportRunContextSource: Sendable {
    public let shortVersion: String?
    public let buildVersion: String?
    public let osVersion: String
    public let deviceName: String?

    public init(
        shortVersion: String?,
        buildVersion: String?,
        osVersion: String,
        deviceName: String?
    ) {
        self.shortVersion = shortVersion
        self.buildVersion = buildVersion
        self.osVersion = osVersion
        self.deviceName = deviceName
    }

    /// Reads the running app's bundle version/build, process OS version and
    /// platform device name.
    @MainActor
    public static func current() -> ImportRunContextSource {
        let info = Bundle.main.infoDictionary
        return ImportRunContextSource(
            shortVersion: info?["CFBundleShortVersionString"] as? String,
            buildVersion: info?["CFBundleVersion"] as? String,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            deviceName: currentDeviceName()
        )
    }

    /// The context recorded in import diagnostics. Placeholder defaults stay
    /// only for what the source cannot supply.
    public var context: ImportRunContext {
        ImportRunContext(
            appVersion: Self.formattedAppVersion(short: shortVersion, build: buildVersion),
            osVersion: osVersion,
            deviceName: normalizedDeviceName
        )
    }

    /// Formats the bundle version and build so both are visible, e.g. `1.0 (123)`.
    public static func formattedAppVersion(short: String?, build: String?) -> String {
        let short = short?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let build = build?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch (short.isEmpty, build.isEmpty) {
        case (false, false):
            return "\(short) (\(build))"
        case (false, true):
            return short
        case (true, false):
            return build
        case (true, true):
            return "unknown"
        }
    }

    private var normalizedDeviceName: String? {
        guard let deviceName else { return nil }
        let trimmed = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    @MainActor
    private static func currentDeviceName() -> String? {
        #if os(iOS)
            return UIDevice.current.name
        #elseif os(macOS)
            return Host.current().localizedName
        #else
            return nil
        #endif
    }
}
