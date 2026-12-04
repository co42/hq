import AppKit
import HQKit
import Observation
@testable import HQCore

extension SelfTest {
    /// The page's update paths (T-891): what a session change rebuilds, once per change and never per read.
    static func pagePerfChecks(_ model: AppModel) {
        guard var session = model.gridSessions.first else { return check("the page's perf checks have a session on the grid", false) }
        // A toolbar render, the menus and the grid read the teams and the grid many times per change: built once.
        let builds = AppModel.sessionTreeBuilds
        session.customName = "Perf check"
        model.put(session)
        for _ in 0..<20 { _ = (model.sessionTree.roots.count, model.gridSessions.count, model.closedSessions.count, model.gridRoots.count) }
        check("a session renamed builds the teams once, however often they're read", AppModel.sessionTreeBuilds - builds == 1,
              "\(AppModel.sessionTreeBuilds - builds) built")
        // A tool call changes what the session shows, not where it is: the teams stay, the grid shows the new call.
        let still = AppModel.sessionTreeBuilds
        for round in 0..<20 {
            session.tool = "Bash"
            session.toolInput = "perf check \(round)"
            model.put(session)
            _ = (model.sessionTree.roots.count, model.closedSessions.count, model.gridRoots.count)
        }
        check("20 tool calls build no team, and the grid shows the last one", AppModel.sessionTreeBuilds == still
              && model.gridSessions.first { $0.id == session.id }?.toolInput == "perf check 19", "\(AppModel.sessionTreeBuilds - still) built")
        // T-970: the clock ticks every 30 s; Closed Sessions only cuts its list at 14 days then, sorted once per change.
        let clock = model.now, closed = model.closedSessions.map(\.id), built = AppModel.closedBuilds
        for tick in 1...20 { model.now = clock.addingTimeInterval(Double(tick) * 30); _ = model.closedSessions.count }
        let ticked = model.closedSessions.map(\.id)
        model.now = clock.addingTimeInterval(15 * 86_400)
        let aged = model.closedSessions.count
        model.now = clock
        check("20 clock ticks sort Closed Sessions none, and it still drops what's past 14 days", AppModel.closedBuilds == built
              && ticked == closed && aged == 0, "\(AppModel.closedBuilds - built) built, \(aged) left after 15 days")
        // Cached, they still follow the change: a view that read them is redrawn and reads the new one.
        let redrawn = PerfFlag()
        withObservationTracking { _ = (model.gridSessions.count, model.sessionTree.roots.count) } onChange: { redrawn.on = true }
        session.customName = "Perf check again"
        model.put(session)
        check("a session change still redraws the grid, which shows it", redrawn.on && model.gridSessions.contains { $0.customName == "Perf check again" },
              "redrawn \(redrawn.on)")
        // The menus follow once a turn of the main loop, however many changes came in it.
        model.flushMenu()
        let before = PerfCount.counts["menu state"] ?? 0
        for round in 0..<20 {
            session.toolInput = "perf check \(round)"
            model.put(session)
        }
        let during = (PerfCount.counts["menu state"] ?? 0) - before
        model.flushMenu()
        check("20 session changes in one turn update the menus once, at its end", during == 0 && (PerfCount.counts["menu state"] ?? 0) - before == 1,
              "\(during) during, \((PerfCount.counts["menu state"] ?? 0) - before) in all")
        // The toolbar, the sky and the day's line read the counts: tool calls leave them, a ping changes them.
        // A working session's: one that waits is among who waits, its face and name shown.
        model.flushMenu()
        let counted = PerfFlag()
        if var working = model.gridSessions.first(where: { !$0.status.needsYou }) {
            withObservationTracking { _ = model.counts } onChange: { counted.on = true }
            for round in 0..<20 {
                working.toolInput = "perf counts \(round)"
                model.put(working)
                model.flushMenu()
            }
            check("20 tool calls leave the toolbar's counts and redraw none of it", !counted.on && model.counts == PageCounts(model),
                  "redrawn \(counted.on), \(model.counts.needs) needs, \(model.counts.waiting.count) waiting")
        }
        // One that waits on the user is in who waits: what its face and words show counts, not the rest of it.
        if var waiting = model.gridSessions.first(where: { $0.isRunning && $0.status.needsYou }) {
            let still = PerfFlag()
            withObservationTracking { _ = (model.counts, model.skyMood) } onChange: { still.on = true }
            for round in 0..<5 {
                waiting.toolInput = "perf waits \(round)"
                waiting.lastMessage = "perf waits \(round)"
                model.put(waiting)
                model.flushMenu()
            }
            check("a waiting session's changes it doesn't show leave the toolbar and the sky", !still.on)
        }
        let needs = model.counts.needs
        withObservationTracking { _ = model.counts } onChange: { counted.on = true }
        // A session that waits on nothing yet: its ping adds its face (T-893).
        let quiet = model.gridSessions.first { item in !model.waitingItems.contains { $0.session?.id == item.id } }?.id ?? session.id
        model.notices.append(Notice(kind: .session, source: quiet, text: "Perf ping", at: .now))
        model.flushMenu()
        check("a ping counts in who waits at the end of its turn", counted.on && model.counts.needs == needs + 1, "\(needs) → \(model.counts.needs)")
        model.notices.removeAll { $0.text == "Perf ping" }
        model.flushMenu()
        let selected = model.selectedSession
        model.selectedSession = session.id
        model.flushMenu()
        check("the menus act on the session selected in that turn", MenuState.shared.session == session.id, "\(String(describing: MenuState.shared.session))")
        model.selectedSession = selected
        session.customName = nil
        session.toolInput = nil
        model.put(session)
    }

    /// A PR's sessions and a link's tasks come from indexes (T-891): the same as a scan of every session and task.
    static func indexPerfChecks(_ model: AppModel) {
        let items = model.github?.items ?? []
        let scanned = { (item: GitHubItem) -> [String] in
            let direct = model.sessions.filter { $0.links.contains(item.url) || GitHubLinks.matches(item, branch: $0.branch, origin: $0.origin) }
            let viaTask = model.tasks.filter { $0.links.contains { $0.absoluteString == item.url } }.flatMap { model.sessions(on: $0.id, includeEnded: true) }
            var seen = Set<String>()
            return AppModel.openFirst((direct + viaTask).filter { seen.insert($0.id).inserted }, includeEnded: true).map(\.id)
        }
        let differ = items.filter { model.sessions(onPullRequest: $0, includeEnded: true).map(\.id) != scanned($0) }
        let linked = items.filter { item in model.tasks(linking: item.url).map(\.id) != model.tasks.filter { $0.links.contains { $0.absoluteString == item.url } }.map(\.id) }
        check("every PR's sessions and tasks from the indexes are a scan's, in its order",
              !items.isEmpty && differ.isEmpty && linked.isEmpty && items.contains { !model.sessions(onPullRequest: $0).isEmpty },
              "\(items.count) PRs; sessions differ on \(differ.map(\.number)), tasks on \(linked.map(\.number))")
        // A session that moves to a PR's branch is on it at once.
        guard let pr = items.first(where: { $0.kind == .pullRequest && $0.headBranch != nil && model.sessions(onPullRequest: $0).isEmpty }),
              var session = model.gridSessions.first(where: { !model.sessions(onPullRequest: pr).contains($0) }) else { return }
        let before = (session.branch, session.origin)
        session.branch = pr.headBranch ?? ""
        session.origin = pr.repo
        model.put(session)
        check("a session that moves to a PR's branch shows on its row", model.sessions(onPullRequest: pr).contains { $0.id == session.id })
        (session.branch, session.origin) = before
        model.put(session)
    }

    /// A resize redraws the page, not the window's view and its toolbar, which read only whether the section bar fits (T-891).
    static func resizePerfChecks(_ model: AppModel) {
        let size = model.windowSize
        defer { model.windowSize = size }
        let wide = Metric.sectionBarWindow
        model.windowSize = CGSize(width: wide + 200, height: 800)
        let redrawn = PerfFlag()
        withObservationTracking { _ = model.wideWindow } onChange: { redrawn.on = true }
        for step in 1...30 { model.windowSize = CGSize(width: wide + 200 + CGFloat(step) * 10, height: 800) }
        check("30 resize steps above the section bar's width leave the window's view and its toolbar alone", !redrawn.on && model.wideWindow)
        model.windowSize = CGSize(width: wide - 10, height: 800)
        check("narrower than the section bar, the toolbar is redrawn without it", redrawn.on && !model.wideWindow)
    }
}

/// Set once an observed value changes.
private nonisolated final class PerfFlag: @unchecked Sendable {
    var on = false
}
