import Foundation
import Testing
@testable import GoodDiveImport

@Suite("Local wall clock")
struct LocalWallClockTests {
    @Test func localWallClockSecondsAreNotUtcConverted() {
        // 2026-12-28T02:36:59Z is 21:36:59 on the 27th in New York (UTC-5).
        let instant = Date(timeIntervalSince1970: 1_798_425_419)
        let newYork = TimeZone(identifier: "America/New_York")!
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!

        #expect(LocalWallClock.seconds(at: instant, in: newYork) == 0x6B31_84FB)
        let tokyoExpected: UInt32 = 1_798_425_419 + 9 * 3600
        #expect(LocalWallClock.seconds(at: instant, in: tokyo) == tokyoExpected)
        let utc = TimeZone(secondsFromGMT: 0)!
        #expect(LocalWallClock.seconds(at: instant, in: utc) == 1_798_425_419)
    }
}
