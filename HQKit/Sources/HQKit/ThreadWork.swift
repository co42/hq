import Darwin

/// The instructions the calling thread has retired: the work it did, which neither the machine's load nor the core it ran
/// on changes. Timing checks judge it, the clock only bounding them (T-993).
public enum ThreadWork {
    private typealias SelfCounts = @convention(c) (Int32, UnsafeMutableRawPointer, Int) -> Int32

    /// The kernel's count for this thread (instructions, then cycles), as Instruments reads it.
    private static let selfCounts: SelfCounts? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "thread_selfcounts")
        .map { unsafeBitCast($0, to: SelfCounts.self) }

    /// This thread's instructions so far; 0 when the system doesn't count them.
    public static func instructions() -> UInt64 {
        guard let selfCounts else { return 0 }
        var counts: (UInt64, UInt64) = (0, 0)
        return withUnsafeMutableBytes(of: &counts) { selfCounts(1, $0.baseAddress!, $0.count) } == 0 ? counts.0 : 0
    }

    /// Whether this Mac counts them: a check that judges them fails without it.
    public static var counted: Bool { instructions() > 0 }

    /// The millions of instructions `body` ran on this thread.
    public static func millions(_ body: () throws -> Void) rethrows -> Int {
        let start = instructions()
        try body()
        return Int((instructions() &- start) / 1_000_000)
    }
}
