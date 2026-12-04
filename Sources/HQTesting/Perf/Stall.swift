import AppKit
import HQKit
@testable import HQCore

/// How long the main thread went without a turn of its run loop after each step, in ms, and the work it did for the step.
final class Stall {
    private var last = CACurrentMediaTime()
    private var worst = 0.0
    /// While a measure runs: the model's clock skips its tick, which refreshes every row (T-993).
    static var measuring: Bool { TestRun.measuring }

    // Budgets hold on a release build: a debug one (check.sh --fast) gets clock ×1.5 and instructions ×5 (1 to 4.8 measured,
    // 2026-12-03); the clock also gets UITEST_SLOWDOWN beside other runs, which leave the main thread's instructions alone (T-993).
    static func budget(_ ms: Int) -> Int {
        var factor = Driver.slowdown
        #if DEBUG
        factor *= 1.5
        #endif
        return Int(Double(ms) * factor)
    }

    static func work(_ millions: Int) -> Double {
        #if DEBUG
        return Double(millions) * 5
        #else
        return Double(millions)
        #endif
    }

    struct Result: CustomStringConvertible {
        let steps: [Int]
        /// Each step's work: the main thread's instructions from the step to the end of its gap, in millions, which the
        /// gate's other runs neither stretch nor slow (T-993).
        var work: [Double] = []
        // With no step measured, every statistic is past any budget: its check fails by name.
        var worst: Int { steps.max() ?? .max }
        var median: Int { steps.isEmpty ? .max : steps.sorted()[steps.count / 2] }
        var workWorst: Double { work.max() ?? .infinity }
        var workMedian: Double { work.isEmpty ? .infinity : work.sorted()[work.count / 2] }
        var workMean: Double { work.isEmpty ? .infinity : work.reduce(0, +) / Double(work.count) }
        /// Steps that held the main thread longer than two frames.
        var hitches: Int { steps.filter { $0 > 34 }.count }
        var description: String {
            guard !steps.isEmpty else { return "no step measured" }
            return "worst \(worst) at step \(steps.firstIndex(of: worst).map { $0 + 1 } ?? 0), median \(median), \(hitches) of \(steps.count) over 34 ms"
                + (work.isEmpty ? "" : String(format: "; work worst %.1fM, median %.1fM instructions, mean %.1fM", workWorst, workMedian, workMean))
        }
    }

    static func measure(_ steps: [() -> Void], gap: Double = 0.08) async -> Result {
        await afterFirstPrune()
        let stall = Stall()
        TestRun.measuring = true
        defer { TestRun.measuring = false }
        let timer = Timer(timeInterval: 0.002, repeats: true) { _ in MainActor.assumeIsolated { stall.tick() } }
        RunLoop.main.add(timer, forMode: .common)
        try? await Task.sleep(for: .seconds(0.05))
        var results: [Int] = [], work: [Double] = []
        for step in steps {
            stall.worst = 0
            stall.last = CACurrentMediaTime()
            let start = ThreadWork.instructions()
            step()
            try? await Task.sleep(for: .seconds(gap))
            // A stall past the gap may wake this before the timer: counted up to now.
            stall.tick()
            results.append(Int(stall.worst * 1000))
            work.append(Double(ThreadWork.instructions() &- start) / 1_000_000)
        }
        timer.invalidate()
        return Result(steps: results, work: work)
    }

    /// Until the store's first prune, which refreshes the page: 1 s after launch in the UI test, 10 s in perf.sh's copies.
    static func afterFirstPrune() async {
        guard LaunchLog.times["pruned"] == nil else { return }
        print("  perf: waiting for the store's first prune")
        while LaunchLog.times["pruned"] == nil { try? await Task.sleep(for: .milliseconds(50)) }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        worst = max(worst, now - last)
        last = now
    }
}
