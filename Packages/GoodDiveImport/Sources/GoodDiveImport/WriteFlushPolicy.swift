import Foundation

/// How long a transport waits after its last write before it disconnects.
///
/// The Peregrine TX never saw the end-of-session WDBI `0x9020` when the link
/// closed straight after a write-without-response, and stayed in "Wait Cmnd"
/// (Clock sync) or "Sent Dive" (import) until it timed out (#88). On hardware
/// a 100 ms wait cleared it; 500 ms leaves a wide margin. The wait lives in
/// the transport's `close()`, so scripted fake transports stay instant.
public enum WriteFlushPolicy {
    public static let settle: Duration = .milliseconds(500)

    /// How much longer to wait before closing, given the time since the last
    /// write, or `nil` when nothing was written.
    public static func remainingWait(sinceLastWrite elapsed: Duration?) -> Duration {
        guard let elapsed else { return .zero }
        return max(.zero, settle - elapsed)
    }
}
