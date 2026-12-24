import Testing
@testable import GoodDiveUI

@Suite("GoodDiveUI")
struct SmokeTests {
    @Test
    @MainActor
    func rootViewConstructs() {
        _ = GoodDiveRootView()
    }
}
