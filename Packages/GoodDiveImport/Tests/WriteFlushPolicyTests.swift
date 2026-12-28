import Testing
@testable import GoodDiveImport

@Suite("Write flush policy (#88)")
struct WriteFlushPolicyTests {
    @Test("a transport with no recent write closes at once")
    func noWriteNoWait() {
        #expect(WriteFlushPolicy.remainingWait(sinceLastWrite: nil) == .zero)
    }

    @Test("a write just made waits the full settle time before closing")
    func freshWriteWaitsFully() {
        #expect(WriteFlushPolicy.remainingWait(sinceLastWrite: .zero) == WriteFlushPolicy.settle)
    }

    @Test("a write made earlier waits only for what is left")
    func partialWait() {
        let elapsed = Duration.milliseconds(200)
        #expect(
            WriteFlushPolicy.remainingWait(sinceLastWrite: elapsed)
                == WriteFlushPolicy.settle - elapsed
        )
    }

    @Test("a write made long ago does not wait")
    func oldWriteNoWait() {
        #expect(
            WriteFlushPolicy.remainingWait(sinceLastWrite: WriteFlushPolicy.settle + .milliseconds(1))
                == .zero
        )
    }

    @Test("the settle time keeps a wide margin over the 100 ms that worked on hardware")
    func marginOverHardwareThreshold() {
        #expect(WriteFlushPolicy.settle >= .milliseconds(300))
    }
}
