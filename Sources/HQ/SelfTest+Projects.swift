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

extension SelfTest {
    /// Managing projects (T-863, part 2): folders as a list, rename, merge and delete as one Undo, a session's own project.
    static func projectManageChecks(_ model: AppModel) {
        let legacy = #"{"name":"Old","links":{"folder":"~/code/old","repos":["acme/old"]}}"#
        let stored = try? JSONDecoder().decode(StoredProject.self, from: Data(legacy.utf8))
        check("a project's one folder from before reads as a list of one", stored?.links.folders == ["~/code/old"] && stored?.links.repos == ["acme/old"])
        let links = model.projectLinks, colors = model.labelColors, filter = model.projectFilter
        defer { model.projectLinks = links; model.labelColors = colors; model.projectFilter = filter }
        let cdn = model.tasks.filter { $0.project == "CDN" }.map(\.id)
        guard !cdn.isEmpty, let undo = model.undoManager else { return check("the seed has CDN tasks and Undo", false) }
        model.setLinks("CDN", folders: ["~/code/cdn", "~/code/cdn-bench"], repos: ["acme/cdn"])
        model.setLabelColor(.teal, .project, "CDN")
        model.projectFilter = .hiding([AppModel.projectKey("CDN")])
        model.renameProject("CDN", to: "Edge")
        check("Rename gives every task the new name", cdn.allSatisfy { model.task($0)?.project == "Edge" } && !model.allProjects.contains("CDN"))
        check("its folders, repositories, color and place in the filter follow", model.links(of: "Edge").folders == ["~/code/cdn", "~/code/cdn-bench"]
              && model.links(of: "Edge").repos == ["acme/cdn"] && model.labelColor(.project, "Edge") == .teal
              && model.projectFilter == .hiding([AppModel.projectKey("Edge")]), "\(model.projectFilter)")
        undo.undo()
        check("one Undo puts the name back everywhere", cdn.allSatisfy { model.task($0)?.project == "CDN" } && model.links(of: "CDN").folders.count == 2
              && model.labelColor(.project, "CDN") == .teal && model.projectFilter == .hiding([AppModel.projectKey("CDN")]))
        model.renameProject("CDN", to: "registry")
        check("a name in use merges into that project, its folders joining", cdn.allSatisfy { model.task($0)?.project == "Registry" }
              && model.links(of: "Registry").folders.contains("~/code/cdn"))
        undo.undo()
        model.deleteProject("CDN")
        check("Delete leaves its tasks in Default, its folders gone", cdn.allSatisfy { model.task($0)?.project == nil } && model.links(of: "CDN").isEmpty)
        undo.undo()
        check("and Undo brings it all back", cdn.allSatisfy { model.task($0)?.project == "CDN" } && model.links(of: "CDN").folders.count == 2)
        model.deleteProject("CDN", into: "HQ")
        check("Delete into another project moves what named it there", cdn.allSatisfy { model.task($0)?.project == "HQ" })
        undo.undo()
        // Default renames only its name.
        let fallback = model.defaultProjectName
        model.renameProject(fallback, to: "Loose Ends")
        check("Default takes a new name, nothing written", model.defaultProjectName == "Loose Ends" && model.projectRows.last?.name == "Loose Ends")
        model.defaultProjectName = fallback
        // A session's own project comes before its tasks and folder.
        if let session = model.gridSessions.first(where: { $0.parent == nil }) {
            model.setSessionProject(session.id, "Home")
            check("a session's own project wins", ProjectLookup(model).session(session) == AppModel.projectKey("Home"))
            undo.undo()
            check("and Undo gives it back to its tasks and folder", model.session(session.id)?.project == nil)
        }
        // hq project edit and delete.
        let folder = NSTemporaryDirectory()
        let edited = agent("project edit", ["project": "CDN", "add-folder": folder, "remove-folder": "~/code/cdn-bench", "add-repo": "https://github.com/acme/edge"])
        check("hq project edit adds and removes folders and repositories", (edited["folders"] as? [String])?.count == 2
              && (edited["repos"] as? [String]) == ["acme/cdn", "acme/edge"], "\(edited)")
        let renamed = agent("project edit", ["project": "CDN", "rename": "Edge"])
        check("hq project edit --rename renames", renamed["name"] as? String == "Edge" && cdn.allSatisfy { model.task($0)?.project == "Edge" })
        // hq changes aren't the user's to undo: put it back the same way.
        _ = agent("project edit", ["project": "Edge", "rename": "CDN"])
        let task = cdn[0]
        model.setProject(task, "Scratch")
        check("hq project delete without --yes says what would move", agent("project delete", ["project": "Scratch"])["wouldDelete"] as? String == "Scratch"
              && model.task(task)?.project == "Scratch")
        _ = agent("project delete", ["project": "Scratch", "into": "Home", "yes": "true"])
        check("hq project delete --into --yes moves them", model.task(task)?.project == "Home")
        model.setProject(task, "CDN")
    }
}
