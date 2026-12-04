import AppKit
import HQKit

/// What the page's update paths cost, counted and timed in a test copy (T-891): `PerfPage` prints them per phase.
@MainActor
enum PerfCount {
    /// Test copies only: read once, a count costs nothing else.
    private static let enabled = Store.isOverridden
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

/// HQ_PERF_OPEN=@page, test copy only (tools/perf.sh, T-891): the page's own work, round after round, with every project
/// shown and then one alone: a session updated 30 times, the page scrolled, the window resized from its screen's width
/// to half of it and back as a drag does. Prints each phase's main-thread stalls and what ran in it (`perf page` lines).
@MainActor
enum PerfPage {
    /// `only`: the phases and filters to run, from `@page:resize:one`; all of them when empty.
    static func start(_ model: AppModel, only: [String] = []) {
        func runs(_ name: String, among names: [String]) -> Bool { !only.contains(where: names.contains) || only.contains(name) }
        Task { @MainActor in
            for _ in 0..<300 where model.tasks.isEmpty || model.window == nil { try? await Task.sleep(for: .milliseconds(100)) }
            // After launch's last work, the store's first prune at 10 s, which refreshes the page (T-993).
            for _ in 0..<200 where LaunchLog.times["pruned"] == nil { try? await Task.sleep(for: .milliseconds(100)) }
            guard let window = model.window, let screen = window.screen ?? NSScreen.main else { return report("no window") }
            let full = screen.visibleFrame
            let half = NSRect(x: full.minX, y: full.minY, width: (full.width / 2).rounded(), height: full.height)
            let alone = model.projectFilter.isFiltering ? model.projectFilter
                : ProjectFilter.only([model.allProjects.first.map(AppModel.projectKey) ?? ProjectFilter.defaultKey])
            report("\(model.sessions.count) sessions (\(model.gridSessions.count) on the grid), \(model.tasks.count) tasks, "
                   + "\(model.notices.count) notifications, \(model.github?.items.count ?? 0) GitHub items; screen \(Int(full.width)) × \(Int(full.height)) pt")
            for round in 1... {
                let filters = ["all", "one"]
                for (key, name, filter) in [("all", "every project", ProjectFilter.all), ("one", "one project", alone)] where runs(key, among: filters) {
                    model.projectFilter = filter
                    window.setFrame(half, display: true)
                    await quiet()
                    let phases = ["updates", "scroll", "resize"]
                    if runs("updates", among: phases) { await phase("round \(round), \(name), session updates", budgeted: round == 1 && key == "all") { await updates(model, round) } }
                    if runs("scroll", among: phases) { await phase("round \(round), \(name), scroll") { await scroll(window, model) } }
                    if runs("resize", among: phases) { await phase("round \(round), \(name), resize") { await resize(window, from: half, to: full) } }
                }
            }
        }
    }

    /// Until a second goes by with nothing counted on the page, 15 s at most: the filter and the window's size set before
    /// a phase are drawn, however slowly beside other runs (T-993).
    private static func quiet() async {
        PerfCount.reset()
        var still = 0, seen = PerfCount.counts
        for _ in 0..<150 where still < 10 {
            try? await Task.sleep(for: .milliseconds(100))
            if PerfCount.counts == seen { still += 1 } else { still = 0; seen = PerfCount.counts }
        }
    }

    /// `budgeted`: the phase tools/perf.sh --check judges, its measures written as metrics.
    private static func phase(_ name: String, budgeted: Bool = false, _ run: () async -> Stall.Result) async {
        PerfCount.reset()
        let result = await run()
        report("\(name): \(result); \(PerfCount.summary)")
        guard budgeted else { return }
        let counts = PerfCount.counts
        TestResults.metric("refreshes", Double(counts["outline refresh"] ?? 0), "outline refreshes")
        let redraws = ["page body", "toolbar body", "PR row body", "item row body", "row layout"].reduce(0) { $0 + (counts[$1] ?? 0) }
        TestResults.metric("redraws", Double(redraws), "redraws")
        TestResults.metric("hold", Double(result.median), "ms")
        if !result.work.isEmpty { TestResults.metric("work", result.workMedian, "M instructions") }
    }

    /// A session's tool input changed 30 times, 100 ms apart: what each tool call costs the page.
    private static func updates(_ model: AppModel, _ round: Int) async -> Stall.Result {
        // A working session's, as tool calls come: one that waits on the user makes none.
        let sessions = model.gridSessions
        guard let id = (sessions.first { $0.isRunning && !$0.status.needsYou } ?? sessions.first { $0.isRunning } ?? sessions.first)?.id
        else { return Stall.Result(steps: [0]) }
        return await Stall.measure((1...30).map { n in {
            guard var item = model.session(id) else { return }
            item.tool = "Bash"
            item.toolInput = "perf \(round).\(n)"
            model.put(item)
        } }, gap: 0.1)
    }

    /// The page to its end and back, 40 pt a frame, as a trackpad scrolls.
    private static func scroll(_ window: NSWindow, _ model: AppModel) async -> Stall.Result {
        guard let content = window.contentView else { return Stall.Result(steps: [0]) }
        func all(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(all) }
        guard let page = all(content).max(by: { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }) else { return Stall.Result(steps: [0]) }
        let end = max((page.documentView?.frame.height ?? 0) - page.contentView.bounds.height, 0)
        report("page \(Int(page.documentView?.frame.height ?? 0)) pt tall, \(model.tasksWithOutputs.count) tasks with outputs")
        let ys = Array(stride(from: 0, through: min(end, 4000), by: 40))
        return await Stall.measure((ys + ys.reversed()).map { y in {
            page.contentView.scroll(to: NSPoint(x: 0, y: y))
            page.reflectScrolledClipView(page.contentView)
        } }, gap: 0.017)
    }

    /// Half to full and back in 30 steps each way, a frame apart, as a drag of the window's edge does.
    private static func resize(_ window: NSWindow, from half: NSRect, to full: NSRect) async -> Stall.Result {
        let widths = (0...30).map { half.width + (full.width - half.width) * CGFloat($0) / 30 }
        return await Stall.measure((widths + widths.reversed()).map { width in {
            window.setFrame(NSRect(x: half.minX, y: half.minY, width: width.rounded(), height: half.height), display: true)
        } }, gap: 0.017)
    }

    private static func report(_ line: String) {
        print("perf page \(line)")
        fflush(stdout)
    }
}
