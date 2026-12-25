import Foundation
import Testing
@testable import GoodDivePersistence

@Suite("CloudKit entitlement capability")
struct CloudKitCapabilityTests {
    @Test("CloudKit service entitlement must include the CloudKit value")
    func servicesIncludeCloudKit() {
        #expect(CloudKitCapability.includesCloudKit(services: ["CloudKit"]))
        #expect(CloudKitCapability.includesCloudKit(services: ["CloudKit", "CloudKit-Anonymous"]))
        #expect(!CloudKitCapability.includesCloudKit(services: []))
        #expect(!CloudKitCapability.includesCloudKit(services: ["CloudKit-Anonymous"]))
        #expect(!CloudKitCapability.includesCloudKit(services: ["other"]))
    }

    @Test("Private CloudKit requires both the service and the app container identifier")
    func supportsCloudKitRequiresServiceAndContainer() {
        #expect(
            CloudKitCapability.supportsCloudKit(
                services: ["CloudKit"],
                containerIdentifiers: ["iCloud.com.gooddive.GoodDive"],
                containerIdentifier: "iCloud.com.gooddive.GoodDive"
            )
        )
        #expect(
            !CloudKitCapability.supportsCloudKit(
                services: ["CloudKit"],
                containerIdentifiers: ["iCloud.com.example.Other"],
                containerIdentifier: "iCloud.com.gooddive.GoodDive"
            )
        )
        #expect(
            !CloudKitCapability.supportsCloudKit(
                services: [],
                containerIdentifiers: ["iCloud.com.gooddive.GoodDive"],
                containerIdentifier: "iCloud.com.gooddive.GoodDive"
            )
        )
    }

    @Test("Unsigned test bundle has no CloudKit entitlement")
    func testProcessIsNotEntitled() {
        #expect(
            !CloudKitCapability.isAvailable(
                containerIdentifier: "iCloud.com.gooddive.GoodDive"
            )
        )
    }
}
