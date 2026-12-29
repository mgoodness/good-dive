import Testing

/// Deliberately failing test for #131: proves the required `swift test` check
/// blocks a merge instead of merely observing it. Throwaway, lives only on the
/// `demo/red-check` branch.
@Suite("Red check demo")
struct RedCheckDemoTests {
    @Test("a red check blocks the merge")
    func failsOnPurpose() {
        #expect(1 == 2)
    }
}
