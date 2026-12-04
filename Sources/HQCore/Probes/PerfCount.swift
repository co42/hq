import AppKit
import HQKit

/// What the page's update paths cost, counted and timed in a test copy (T-891): `PerfPage` prints them per phase.
@MainActor
enum PerfCount {
    /// Test copies only: read once, a count costs nothing else.
    private static let enabled = LaunchHooks.countsWork
    private(set) static var counts: [String: Int] = [:]
    private(set) static var times: [String: Double] = [:]

    static func count(_ name: String) {
        guard enabled else { return }
        counts[name, default: 0] += 1
    }

    /// Runs `work`, adding its time to `name`'s.
    static func time<T>(_ name: String, _ work: () -> T) -> T {
        guard enabled else { return work() }
        let started = CACurrentMediaTime()
        defer {
            counts[name, default: 0] += 1
            times[name, default: 0] += CACurrentMediaTime() - started
        }
        return work()
    }

    static func reset() {
        counts = [:]
        times = [:]
    }

    /// "outline refresh 31× 412 ms, menu state 64× 80 ms", the slowest first.
    static var summary: String {
        let names = Set(counts.keys)
        return names.sorted { (times[$0] ?? 0, counts[$0] ?? 0) > (times[$1] ?? 0, counts[$1] ?? 0) }.map { name in
            times[name].map { "\(name) \(counts[name] ?? 0)× \(Int($0 * 1000)) ms" } ?? "\(name) \(counts[name] ?? 0)×"
        }.joined(separator: ", ")
    }
}
