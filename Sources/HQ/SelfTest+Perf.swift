import AppKit
import HQKit
import Observation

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
        let selected = model.selectedSession
        model.selectedSession = session.id
        model.flushMenu()
        check("the menus act on the session selected in that turn", MenuState.shared.session == session.id, "\(String(describing: MenuState.shared.session))")
        model.selectedSession = selected
        session.customName = nil
        session.toolInput = nil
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
