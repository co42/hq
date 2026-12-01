import AppKit
import HQKit
import Observation

extension SelfTest {
    /// The page's update paths (T-891): what a session change rebuilds, once per change and never per read.
    static func pagePerfChecks(_ model: AppModel) {
        guard var session = model.gridSessions.first else { return check("the page's perf checks have a session on the grid", false) }
        // A toolbar render, the menus and the grid read the teams and the grid many times per change: built once.
        let builds = AppModel.sessionTreeBuilds
        session.toolInput = "perf check"
        model.put(session)
        for _ in 0..<20 { _ = (model.sessionTree.roots.count, model.gridSessions.count, model.closedSessions.count, model.gridRoots.count) }
        check("a session change builds the teams once, however often they're read", AppModel.sessionTreeBuilds - builds == 1,
              "\(AppModel.sessionTreeBuilds - builds) built")
        // Cached, they still follow the change: a view that read them is redrawn and reads the new one.
        let redrawn = PerfFlag()
        withObservationTracking { _ = (model.gridSessions.count, model.sessionTree.roots.count) } onChange: { redrawn.on = true }
        session.customName = "Perf check"
        model.put(session)
        check("a session change still redraws the grid, which shows it", redrawn.on && model.gridSessions.contains { $0.customName == "Perf check" },
              "redrawn \(redrawn.on)")
        session.customName = nil
        session.toolInput = nil
        model.put(session)
    }
}

/// Set once an observed value changes.
private nonisolated final class PerfFlag: @unchecked Sendable {
    var on = false
}
