import AppKit
import HQKit
import Observation
@testable import HQCore

extension SelfTest {
    /// The Projects filter (DESIGN.md §3, T-863): every item resolves to one project, Default last; hiding one takes its
    /// sessions, tasks, PRs, notifications and waits off the page, the counts and Quick Open; the menu says what waits.
    static func projectChecks(_ model: AppModel) {
        let before = model.settings.projectFilter
        defer { model.settings.projectFilter = before }
        model.settings.projectFilter = .all
        let keys = model.projectFilterKeys
        check("the Projects menu lists every project, then Default", model.projectRows.last?.key == ProjectFilter.defaultKey
              && model.projectRows.count == keys.count && model.projectRows.allSatisfy(\.shown) && model.projectFilterLabel == nil,
              "\(model.projectRows.map(\.name))")
        let lookup = model.projectLookup
        let registry = AppModel.projectKey("Registry")
        // A task takes its parent's project; a session its tasks'.
        if let sub = require("a subtask with no project under a Registry task", model.tasks.first(where: { $0.project == nil && $0.parent.flatMap(model.task)?.project == "Registry" })) {
            check("a subtask is in its parent's project", lookup.task(sub.id) == registry)
        }
        let all = model.shownSessions.count
        let openTasks = OutlineSnapshot.matches(model)
        model.toggleProject(registry)
        check("a click hides a project", model.settings.projectFilter == .hiding([registry]) && model.projectFilterLabel == .count(keys.count - 1),
              "\(model.settings.projectFilter) \(String(describing: model.projectFilterLabel))")
        let tops = OutlineSnapshot.matches(model)
        check("its tasks leave the outline, the others stay", !tops.contains { lookup.task($0) == registry }
              && tops.count < openTasks.count && !tops.isEmpty, "\(tops.count) of \(openTasks.count)")
        check("its sessions leave the grid, Needs You and who waits", model.shownSessions.allSatisfy { lookup.session($0) != registry }
              && model.blockedSessions.allSatisfy { lookup.session($0) != registry }
              && model.waitingItems.compactMap(\.session).allSatisfy { lookup.session($0) != registry }, "\(all) → \(model.shownSessions.count)")
        check("its PRs, files, artifacts and notifications leave the page and the center",
              (model.reviewRequests + model.ownPullRequests).allSatisfy { lookup.pullRequest($0) != registry }
              && model.listedFiles.allSatisfy { lookup.output($0) != registry } && model.listedArtifacts.allSatisfy { lookup.output($0) != registry }
              && model.shownNotices.allSatisfy { lookup.notice($0) != registry })
        let hiddenFiles = model.files.filter { lookup.output($0) == registry }.count
        check("the Files card counts a filter's rows against the projects shown only (T-1067)", hiddenFiles > 0
              && model.filesTotals.files == model.files.count - hiddenFiles
              && model.filesTotals.artifacts == model.artifacts.count - model.artifacts.filter { lookup.output($0) == registry }.count,
              "\(model.filesTotals) of \(model.files.count) files, \(hiddenFiles) hidden")
        let routes = QuickOpen.results(model, query: "").map(\.route)
        check("Quick Open finds only what shows", !routes.contains { route in
            switch route {
            case .session(let id): model.session(id).map { lookup.session($0) == registry } ?? false
            case .task(let id): lookup.task(id) == registry
            default: false
            }
        })
        // What waits in a hidden project says so in its row, and only there (Co, 2026-12-01).
        if let waiting = require("a running session that needs you", model.gridSessions.first(where: { $0.isRunning && $0.status.needsYou })) {
            let key = lookup.session(waiting)
            model.settings.projectFilter = .all
            let needs = model.waitingCount
            model.settings.projectFilter = .hiding([key])
            check("a hidden project's waits leave the counts and show in its menu row", model.waitingCount < needs
                  && (model.projectRows.first { $0.key == key }?.waiting ?? 0) > 0 && !model.waitingItems.contains { $0.session?.id == waiting.id },
                  "\(needs) → \(model.waitingCount), key '\(key)', blocked \(model.blockedSessions.map { "\($0.name):\(lookup.session($0))" }), waiting \(waiting.name), row \(model.projectRows.first { $0.key == key }.map { "\($0.name) \($0.waiting)" } ?? "none")")
        }
        // ⌥-click: that project alone; the button says its name.
        model.showOnlyProject(AppModel.projectKey("HQ"))
        check("Show Only shows one project, the button its name", model.projectFilterLabel == .one("HQ")
              && OutlineSnapshot.matches(model).allSatisfy { lookup.task($0) == AppModel.projectKey("HQ") })
        createdInShownProject(model)
        model.showAllProjects()
        check("Show All shows every project again", model.settings.projectFilter == .all && model.shownSessions.count == all
              && OutlineSnapshot.matches(model) == openTasks)
        // hq project hide|show|only, and ls projects says what is hidden.
        let hidden = agent("project hide", ["projects": "Registry,Default"])
        check("hq project hide hides projects", model.settings.projectFilter == .hiding([registry, ProjectFilter.defaultKey])
              && ((hidden["projects"] as? [JSONObject])?.filter { $0["hidden"] as? Bool == true }.count) == 2, "\(hidden)")
        check("hq project hide refuses a project HQ doesn't know", agent("project hide", ["projects": "Nope"])["error"] != nil)
        _ = agent("project only", ["projects": "HQ"])
        check("hq project only shows one", model.settings.projectFilter == .only([AppModel.projectKey("HQ")]))
        _ = agent("project show", ["all": "true"])
        check("hq project show --all shows every one", model.settings.projectFilter == .all)
    }

    /// With HQ shown alone, what the user creates starts in HQ and stays on the page; several or Default shown, no project (T-916).
    private static func createdInShownProject(_ model: AppModel) {
        let notices = model.notices, files = model.files
        defer {
            model.notices = notices
            model.files = files
        }
        check("one project shown alone is the one things start in", model.shownProject == "HQ", model.shownProject ?? "none")
        model.addReminder("Shown project reminder", at: .now.addingTimeInterval(3600))
        let reminder = model.notices.last { $0.text == "Shown project reminder" }
        check("a reminder added while HQ shows alone is in HQ and stays listed", reminder?.project == "HQ"
              && model.shownNotices.contains { $0.id == reminder?.id }, "\(reminder?.project ?? "no project")")
        let file = model.addFile(title: "Shown project note", project: model.shownProject)
        check("a file made while HQ shows alone is in HQ", file?.project == "HQ", file?.project ?? "no project")
        if let file { _ = model.deleteFile(file.id, tell: false) }
        model.beginStart()
        check("a session started on nothing is in HQ", model.startDraft?.project == "HQ", model.startDraft?.project ?? "no project")
        model.closeModal()
        if let task = require("a Registry task", model.tasks.first(where: { $0.project == "Registry" })) {
            model.beginStart(task: task.id)
            check("a session started on a task keeps the task's project", model.startDraft?.project == nil)
            model.closeModal()
        }
        let only = model.settings.projectFilter
        model.settings.projectFilter = .only([AppModel.projectKey("HQ"), AppModel.projectKey("Registry")])
        check("two projects shown: nothing starts in one", model.shownProject == nil)
        model.settings.projectFilter = .only([ProjectFilter.defaultKey])
        check("Default shown alone: nothing gets a project", model.shownProject == nil)
        model.settings.projectFilter = only
    }
}

extension SelfTest {
    /// With projects hidden, a session's update and the counts stay quick on a large store (T-867): each item's project is
    /// found once per change, never by scanning every session and task for each notification (a 78 s freeze before).
    static func projectCostChecks(_ model: AppModel) {
        let sessions = model.sessions, notices = model.notices, filter = model.settings.projectFilter
        defer {
            model.sessions = sessions
            model.notices = notices
            model.settings.projectFilter = filter
        }
        let ids = (0..<400).map { String(format: "7e1e0000-0000-4000-8000-%012d", 867_000 + $0) }
        var many = sessions
        for (index, id) in ids.enumerated() {
            many.append(SessionItem(id: id, customName: "Load \(index)", live: SessionLive(status: SessionStatus(state: .idle, since: .now)), cwd: "/tmp/load-\(index % 9)",
                                    repo: "load", branch: "main", started: .now, order: Double(index)))
        }
        model.sessions = many
        model.notices = notices + (0..<600).map { index in
            Notice(kind: .session, source: ids[index % ids.count], text: "Load \(index)",
                   links: ["session:\(ids[(index * 7) % ids.count])"], at: .now, readAt: index % 3 == 0 ? nil : .now)
        }
        model.settings.projectFilter = .hiding([AppModel.projectKey("Registry")])
        // Twenty session updates, each read by the counts as the menu bar, the Dock and who waits do.
        let built = ProjectLookup.builds
        let work = ThreadWork.millions {
            for round in 0..<20 {
                guard var session = model.session(ids[round]) else { continue }
                session.customName = "Load \(round) again"
                model.put(session)
                _ = (model.waitingCount, model.waitsBreathe, model.waitingItems.count, model.dueReminders.count, model.projectRows.count)
            }
        }
        check("with projects hidden, 20 session updates build the project lookup at most once each", ProjectLookup.builds - built <= 20,
              "\(ProjectLookup.builds - built) built")
        // About 2,000M on release: the budget fails when the work doubles, whatever path makes it.
        check("with projects hidden, 20 session updates and their counts on 400 sessions and 600 notifications run under 4,000 million instructions (T-993)",
              ThreadWork.counted && Double(work) < Stall.work(4_000), "\(work)M instructions")
        // The toolbar reads them on every render, each frame of a resize: the lookup is built once per change, not per render.
        _ = model.projectLookup
        let builds = ProjectLookup.builds
        for _ in 0..<50 {
            _ = (model.waitingCount, model.waitsBreathe, model.remindersSummary, model.waitingItems.count, model.projectFilterLabel)
        }
        check("with projects hidden, 50 toolbar renders build no project lookup", ProjectLookup.builds == builds, "\(ProjectLookup.builds - builds) built")
        // A ping that comes while they're cached still redraws who waits: its count reads the pings, not only the cache.
        let waits = model.waitingCount
        let redrawn = Flag()
        withObservationTracking { _ = model.waitingCount } onChange: { redrawn.on = true }
        // From a session no unread ping already counts.
        guard let quiet = require("a load session with no unread ping", ids.first { id in !model.notices.contains { $0.source == id && $0.readAt == nil } }) else { return }
        model.notices.append(Notice(kind: .session, source: quiet, text: "A new ping", at: .now))
        check("with projects hidden, a new ping redraws who waits, one more in its count", redrawn.on && model.waitingCount == waits + 1,
              "redrawn \(redrawn.on), \(waits) → \(model.waitingCount)")
    }

    /// Set once an observed value changes.
    private nonisolated final class Flag: @unchecked Sendable {
        var on = false
    }
}

extension SelfTest {
    /// Managing projects (T-863, part 2): folders as a list, rename, merge and delete as one Undo, a session's own project.
    static func projectManageChecks(_ model: AppModel) async {
        let legacy = #"{"name":"Old","links":{"folder":"~/code/old","repos":["acme/old"]}}"#
        let stored = try? JSONDecoder().decode(StoredProject.self, from: Data(legacy.utf8))
        check("a project's one folder from before reads as a list of one", stored?.links.folders == ["~/code/old"] && stored?.links.repos == ["acme/old"])
        let links = model.settings.projectLinks, colors = model.settings.labelColors, filter = model.settings.projectFilter
        defer { model.settings.projectLinks = links; model.settings.labelColors = colors; model.settings.projectFilter = filter }
        let cdn = model.tasks.filter { $0.project == "CDN" }.map(\.id)
        guard !cdn.isEmpty, let undo = model.undoManager else { return check("the seed has CDN tasks and Undo", false) }
        model.setLinks("CDN", folders: ["~/code/cdn", "~/code/cdn-bench"], repos: ["acme/cdn"])
        model.setLabelColor(.teal, .project, "CDN")
        model.settings.projectFilter = .hiding([AppModel.projectKey("CDN")])
        let reminder = model.remind("CDN reminder", at: .now.addingTimeInterval(3600), project: "CDN").id
        defer { model.notices.removeAll { $0.id == reminder } }
        await undoStep(model)
        model.renameProject("CDN", to: "Edge")
        check("Rename gives every task the new name", cdn.allSatisfy { model.task($0)?.project == "Edge" } && !model.allProjects.contains("CDN"))
        check("a reminder's own project follows the rename", model.notices.first { $0.id == reminder }?.project == "Edge")
        check("its folders, repositories, color and place in the filter follow", model.links(of: "Edge").folders == ["~/code/cdn", "~/code/cdn-bench"]
              && model.links(of: "Edge").repos == ["acme/cdn"] && model.labelColor(.project, "Edge") == .teal
              && model.settings.projectFilter == .hiding([AppModel.projectKey("Edge")]), "\(model.settings.projectFilter)")
        undo.undo()
        check("one Undo puts the name back everywhere", cdn.allSatisfy { model.task($0)?.project == "CDN" } && model.links(of: "CDN").folders.count == 2
              && model.labelColor(.project, "CDN") == .teal && model.settings.projectFilter == .hiding([AppModel.projectKey("CDN")])
              && model.notices.first { $0.id == reminder }?.project == "CDN")
        await renameKeepsNewSessions(model, undo)
        await undoStep(model)
        model.renameProject("CDN", to: "registry")
        check("a name in use merges into that project, its folders joining", cdn.allSatisfy { model.task($0)?.project == "Registry" }
              && model.links(of: "Registry").folders.contains("~/code/cdn"))
        undo.undo()
        await undoStep(model)
        model.deleteProject("CDN")
        check("Delete leaves its tasks in Default, its folders gone", cdn.allSatisfy { model.task($0)?.project == nil } && model.links(of: "CDN").isEmpty)
        undo.undo()
        check("and Undo brings it all back", cdn.allSatisfy { model.task($0)?.project == "CDN" } && model.links(of: "CDN").folders.count == 2)
        await undoStep(model)
        model.deleteProject("CDN", into: "HQ")
        check("Delete into another project moves what named it there", cdn.allSatisfy { model.task($0)?.project == "HQ" })
        undo.undo()
        // Default renames only its name.
        let fallback = model.settings.defaultProjectName
        model.renameProject(fallback, to: "Loose Ends")
        check("Default takes a new name, nothing written", model.settings.defaultProjectName == "Loose Ends" && model.projectRows.last?.name == "Loose Ends")
        model.settings.defaultProjectName = fallback
        // A session's own project comes before its tasks and folder.
        if let session = require("a session at the top of its tree", model.gridSessions.first(where: { $0.parent == nil })) {
            await undoStep(model)
            model.setSessionProject(session.id, "Home")
            check("a session's own project wins", model.projectLookup.session(session) == AppModel.projectKey("Home"))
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
        let scratch = model.remind("Scratch reminder", at: .now.addingTimeInterval(3600), project: "Scratch").id
        let would = agent("project delete", ["project": "Scratch"])
        check("hq project delete without --yes says what would move, its reminders too", would["wouldDelete"] as? String == "Scratch"
              && (would["text"] as? String)?.contains(" sessions and 1 reminder move to") == true
              && model.task(task)?.project == "Scratch", would["text"] as? String ?? "\(would)")
        _ = agent("project delete", ["project": "Scratch", "into": "Home", "yes": "true"])
        check("hq project delete --into --yes moves them, its reminders too", model.task(task)?.project == "Home"
              && model.notices.first { $0.id == scratch }?.project == "Home")
        model.notices.removeAll { $0.id == scratch }
        model.setProject(task, "CDN")
    }

    /// Undo of a rename puts back the sessions' project only: a session started since stays, and what its hooks changed (T-1058).
    private static func renameKeepsNewSessions(_ model: AppModel, _ undo: UndoManager) async {
        guard let session = require("a root session", model.gridSessions.first { $0.parent == nil }) else { return }
        let fresh = "t1058-\(UUID().uuidString.prefix(8).lowercased())"
        defer { model.sessions.removeAll { $0.id == fresh } }
        let (project, title) = (session.project, session.title)
        defer {
            if var back = model.session(session.id) {
                back.project = project
                back.title = title
                model.put(back)
            }
        }
        model.setSessionProject(session.id, "CDN")
        await undoStep(model)
        model.renameProject("CDN", to: "Edge")
        check("Rename gives a session's own project the new name", model.session(session.id)?.project == "Edge")
        await undoStep(model)
        hook("SessionStart", fresh, #","source":"startup""#)
        if var item = model.session(session.id) {
            item.title = "Titled since the rename"
            model.put(item)
        }
        undo.undo()
        await undoStep(model)
        check("Undo of a rename keeps a session started since", model.session(fresh) != nil)
        check("and what a session's hooks changed since, its project back", model.session(session.id)?.title == "Titled since the rename"
              && model.session(session.id)?.project == "CDN", "\(String(describing: model.session(session.id)?.title)) \(String(describing: model.session(session.id)?.project))")
    }
}

extension SelfTest {
    /// Renaming a project rewrites archived notes on the note writer (T-863): only their `project` key changes, the rest
    /// byte for byte, the Archive's index with them; Undo writes the old name back.
    static func projectArchiveChecks(_ model: AppModel) async {
        guard let vault = model.vault, let undo = model.undoManager else { return check("a vault and Undo for archived renames", false) }
        func text(_ id: Int) -> String { (try? String(contentsOf: vault.archivedURL(id), encoding: .utf8)) ?? "" }
        func lines(_ text: String) -> [String] { text.components(separatedBy: "\n").filter { !$0.hasPrefix("project:") } }
        guard let story = model.addTask(status: .todo, title: "Bench rename story"), let step = model.addSubtask(to: story.id, title: "Its bench step") else {
            return check("a story to archive for a rename", false)
        }
        model.setProject(story.id, "Bench")
        model.setDescription(story.id, "Kept **as written**, with a [link](https://example.com).")
        await notesWritten(model)
        model.archive([story.id])
        await notesWritten(model)
        await undoStep(model)
        let before = text(story.id), stepBefore = text(step.id)
        guard FrontMatter(before).string("project") == "Bench" else { return check("the archived story names its project", false, before) }
        model.renameProject("Bench", to: "Bench Two")
        await notesWritten(model)
        let after = text(story.id)
        check("a rename writes the new name into an archived note", FrontMatter(after).string("project") == "Bench Two", after)
        check("and changes nothing else in it, byte for byte", lines(after) == lines(before) && after.count == before.count + 4)
        check("an archived note that names no project stays as it was", text(step.id) == stepBefore)
        let entry = ArchiveStore.shared.index().entry(story.id)
        ArchiveStore.shared.release()
        check("the Archive's index takes the new name", entry?.project == "Bench Two", "\(String(describing: entry?.project))")
        undo.undo()
        await notesWritten(model)
        check("Undo writes the old name back: the note as it was", text(story.id) == before,
              "undo was \(undo.undoActionName) \(undo.redoActionName), live \(model.task(story.id) != nil), archived \(FileManager.default.fileExists(atPath: vault.archivedURL(story.id).path)) project \(FrontMatter(text(story.id)).string("project") ?? "-")")
        let back = ArchiveStore.shared.index().entry(story.id)
        ArchiveStore.shared.release()
        check("and the index with it", back?.project == "Bench", "\(String(describing: back?.project))")
    }
}
