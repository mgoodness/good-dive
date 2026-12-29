import Foundation
import Testing

/// Guards the local-dev / CloudKit entitlements split: local builds must not
/// carry restricted iCloud entitlements (free Personal Team / ad-hoc signing
/// rejects them at launch), while the opt-in CloudKit file carries them.
@Suite("App entitlements split")
struct EntitlementsSplitTests {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // GoodDivePersistence
        .deletingLastPathComponent()  // Packages
        .deletingLastPathComponent()  // repo root

    private static let sandboxKey = "com.apple.security.app-sandbox"
    private static let bluetoothKey = "com.apple.security.device.bluetooth"
    private static let servicesKey = "com.apple.developer.icloud-services"
    private static let containerIdentifiersKey = "com.apple.developer.icloud-container-identifiers"
    private static let containerIdentifier = "iCloud.com.gooddive.GoodDive"

    private func entitlements(at relativePath: String) throws -> [String: Any] {
        let url = Self.repoRoot.appendingPathComponent(relativePath)
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(plist as? [String: Any], "expected dictionary plist at \(relativePath)")
    }

    @Test("Default local-dev entitlements carry only sandbox and Bluetooth")
    func localDevEntitlementsHaveNoCloudKit() throws {
        let plist = try entitlements(at: "App/GoodDive/GoodDive.entitlements")
        #expect(plist[Self.sandboxKey] as? Bool == true)
        #expect(plist[Self.bluetoothKey] as? Bool == true)
        #expect(plist[Self.servicesKey] == nil)
        #expect(plist[Self.containerIdentifiersKey] == nil)
    }

    @Test("Opt-in CloudKit entitlements add the CloudKit service and container")
    func cloudKitEntitlementsDeclareCloudKit() throws {
        let plist = try entitlements(at: "App/GoodDive-CloudKit.entitlements")
        #expect(plist[Self.sandboxKey] as? Bool == true)
        #expect(plist[Self.bluetoothKey] as? Bool == true)
        #expect(plist[Self.servicesKey] as? [String] == ["CloudKit"])
        #expect(plist[Self.containerIdentifiersKey] as? [String] == [Self.containerIdentifier])
    }
}
