import Foundation
import Testing
import GoodDiveUI

@Suite("Sync status reducer")
struct SyncStatusMonitorTests {
    @Test("CloudKit disabled or signed-out stays informational and graceful")
    func disabledAndSignedOut() {
        var disabled = SyncStatusReducer(cloudKitEnabled: false)
        #expect(disabled.status == .localOnly)
        #expect(disabled.apply(.account(.available)) == .localOnly)

        var signedOut = SyncStatusReducer(cloudKitEnabled: true)
        #expect(signedOut.status == .syncing(lastSynced: nil))
        #expect(
            signedOut.apply(.account(.unavailable(reason: "Signed out of iCloud")))
                == .unavailable(reason: "Signed out of iCloud")
        )
        #expect(
            signedOut.apply(.event(.succeeded(at: Date(timeIntervalSince1970: 100))))
                == .unavailable(reason: "Signed out of iCloud")
        )
    }

    @Test("CloudKit events move the chip through syncing, synced and failed states")
    func eventTransitions() {
        var reducer = SyncStatusReducer(cloudKitEnabled: true)
        let syncedAt = Date(timeIntervalSince1970: 1_000)
        #expect(reducer.apply(.account(.available)) == .synced(lastSynced: nil))
        #expect(reducer.apply(.event(.started)) == .syncing(lastSynced: nil))
        #expect(reducer.apply(.event(.succeeded(at: syncedAt))) == .synced(lastSynced: syncedAt))
        #expect(reducer.status == .synced(lastSynced: syncedAt))
        #expect(
            reducer.apply(.event(.failed(reason: "Quota exceeded")))
                == .unavailable(reason: "Quota exceeded")
        )
        #expect(
            reducer.apply(.event(.succeeded(at: syncedAt.addingTimeInterval(60))))
                == .synced(lastSynced: syncedAt.addingTimeInterval(60))
        )
        #expect(reducer.apply(.cloudKitEnabled(false)) == .localOnly)
    }
}
