import AppKit
import HQKit

extension SelfTest {
    /// The Projects filter (DESIGN.md §3, T-863): every item resolves to one project, Default last; hiding one takes its
    /// sessions, tasks, PRs, notifications and waits off the page, the counts and Quick Open; the menu says what waits.
    static func projectChecks(_ model: AppModel) {
        let before = model.projectFilter
        defer { model.projectFilter = before }
        model.projectFilter = .all
        let keys = model.projectFilterKeys
        check("the Projects menu lists every project, then Default", model.projectRows.last?.key == ProjectFilter.defaultKey
              && model.projectRows.count == keys.count && model.projectRows.allSatisfy(\.shown) && model.projectFilterLabel == nil,
              "\(model.projectRows.map(\.name))")
        let lookup = ProjectLookup(model)
        let registry = AppModel.projectKey("Registry")
        // A task takes its parent's project; a session its tasks'.
        if let sub = model.tasks.first(where: { $0.project == nil && $0.parent.flatMap(model.task)?.project == "Registry" }) {
            check("a subtask is in its parent's project", lookup.task(sub.id) == registry)
        }
        let all = model.shownSessions.count
        let openTasks = OutlineSnapshot.matches(model)
        model.toggleProject(registry)
        check("a click hides a project", model.projectFilter == .hiding([registry]) && model.projectFilterLabel == "\(keys.count - 1) of \(keys.count)",
              "\(model.projectFilter) \(model.projectFilterLabel ?? "-")")
        let tops = OutlineSnapshot.matches(model)
        check("its tasks leave the outline, the others stay", !tops.contains { lookup.task($0) == registry }
              && tops.count < openTasks.count && !tops.isEmpty, "\(tops.count) of \(openTasks.count)")
        check("its sessions leave the grid, Needs You and who waits", model.shownSessions.allSatisfy { lookup.session($0) != registry }
              && model.blockedSessions.allSatisfy { lookup.session($0) != registry }
              && model.waitingItems.compactMap(\.session).allSatisfy { lookup.session($0) != registry }, "\(all) → \(model.shownSessions.count)")
        check("its PRs, files, artifacts and notifications leave the page and the center",
              (model.reviewRequests + model.ownPullRequests).allSatisfy { lookup.pullRequest($0) != registry }
              && model.listedFiles.allSatisfy { lookup.file($0) != registry } && model.listedArtifacts.allSatisfy { lookup.artifact($0) != registry }
              && model.shownNotices.allSatisfy { lookup.notice($0) != registry })
        let routes = QuickOpen.results(model, query: "").map(\.route)
        check("Quick Open finds only what shows", !routes.contains { route in
            switch route {
            case .session(let id): model.session(id).map { lookup.session($0) == registry } ?? false
            case .task(let id): lookup.task(id) == registry
            default: false
            }
        })
        // What waits in a hidden project says so in its row, and only there (Co, 2026-12-01).
        if let waiting = model.gridSessions.first(where: { $0.isRunning && $0.status.needsYou }) {
            let key = lookup.session(waiting)
            model.projectFilter = .all
            let needs = model.importantCount
            model.projectFilter = .hiding([key])
            check("a hidden project's waits leave the counts and show in its menu row", model.importantCount < needs
                  && (model.projectRows.first { $0.key == key }?.waiting ?? 0) > 0 && !model.waitingItems.contains { $0.session?.id == waiting.id },
                  "\(needs) → \(model.importantCount), key '\(key)', blocked \(model.blockedSessions.map { "\($0.name):\(lookup.session($0))" }), waiting \(waiting.name), row \(model.projectRows.first { $0.key == key }.map { "\($0.name) \($0.waiting)" } ?? "none")")
        }
        // ⌥-click: that project alone; the button says its name.
        model.showOnlyProject(AppModel.projectKey("HQ"))
        check("Show Only shows one project, the button its name", model.projectFilterLabel == "HQ"
              && OutlineSnapshot.matches(model).allSatisfy { lookup.task($0) == AppModel.projectKey("HQ") })
        model.showAllProjects()
        check("Show All shows every project again", model.projectFilter == .all && model.shownSessions.count == all
              && OutlineSnapshot.matches(model) == openTasks)
        // hq project hide|show|only, and ls projects says what is hidden.
        let hidden = agent("project hide", ["projects": "Registry,Default"])
        check("hq project hide hides projects", model.projectFilter == .hiding([registry, ProjectFilter.defaultKey])
              && ((hidden["projects"] as? [JSONObject])?.filter { $0["hidden"] as? Bool == true }.count) == 2, "\(hidden)")
        check("hq project hide refuses a project HQ doesn't know", agent("project hide", ["projects": "Nope"])["error"] != nil)
        _ = agent("project only", ["projects": "HQ"])
        check("hq project only shows one", model.projectFilter == .only([AppModel.projectKey("HQ")]))
        _ = agent("project show", ["all": "true"])
        check("hq project show --all shows every one", model.projectFilter == .all)
    }
}
