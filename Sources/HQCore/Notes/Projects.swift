import AppKit
import HQKit
import SwiftUI

/// Where a project lives: its folders (the first where its sessions start) and its GitHub repositories (`owner/name`).
struct ProjectLinks: Codable, Equatable {
    var folders: [String] = []
    var repos: [String] = []

    /// Where new sessions on it start.
    var folder: String? { folders.first }
    var isEmpty: Bool { folders.isEmpty && repos.isEmpty }

    init(folders: [String] = [], repos: [String] = []) {
        self.folders = folders
        self.repos = repos
    }

    private enum CodingKeys: String, CodingKey { case folders, folder, repos }

    /// Before T-863 a project had one folder: it becomes a list of one.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        folders = try c.decodeIfPresent([String].self, forKey: .folders) ?? (try c.decodeIfPresent(String.self, forKey: .folder)).map { [$0] } ?? []
        repos = try c.decodeIfPresent([String].self, forKey: .repos) ?? []
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(folders, forKey: .folders)
        try c.encode(repos, forKey: .repos)
    }
}

/// The projects' and tags' names, each once and sorted, and the project each key names.
struct LabelNames {
    /// Projects in use.
    let projects: [String]
    /// Projects in use and the ones with links alone.
    let all: [String]
    let tags: [String]
    private let byKey: [String: String]

    init(projects: [String], linked: [(key: String, name: String)], tags: [String]) {
        self.projects = Self.sorted(projects)
        let used = Set(self.projects.map(AppModel.projectKey))
        all = Self.sorted(self.projects + linked.filter { !used.contains($0.key) }.map(\.name))
        self.tags = Self.sorted(tags)
        byKey = Dictionary(all.map { (AppModel.projectKey($0), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The project with this key, as it's written.
    func project(key: String) -> String? { byKey[key] }

    /// The project `name` means: the one with its key.
    func project(named name: String) -> String? { byKey[AppModel.projectKey(name)] }

    private static func sorted(_ names: [String]) -> [String] {
        Array(Set(names)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

extension AppModel {
    /// Every project: the ones in use and the ones with links.
    var allProjects: [String] { labelNames.all }

    func links(of project: String) -> ProjectLinks {
        projectLinks[Self.projectKey(project)]?.links ?? ProjectLinks()
    }

    /// Sets a project's folders (`folder`: that one alone) and repositories; nil leaves one as it is. A project named here
    /// exists even with no task yet.
    func setLinks(_ project: String, folder: String?? = nil, folders: [String]? = nil, repos: [String]? = nil) {
        let name = project.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var links = links(of: name)
        if let folders {
            var seen = Set<String>()
            links.folders = folders.map { ($0.trimmingCharacters(in: .whitespaces) as NSString).abbreviatingWithTildeInPath }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
        }
        if let folder { links.folders = folder.map { [($0 as NSString).abbreviatingWithTildeInPath] }?.filter { !$0.isEmpty } ?? [] }
        if let repos {
            var seen = Set<String>()
            links.repos = repos.compactMap(GitHubRef.repository).filter { seen.insert($0.lowercased()).inserted }
        }
        projectLinks[Self.projectKey(name)] = StoredProject(name: projects.first { Self.projectKey($0) == Self.projectKey(name) } ?? name, links: links)
    }

    /// The project a GitHub repository belongs to.
    func project(ofRepo repo: String) -> String? {
        allProjects.first { links(of: $0).repos.contains { $0.caseInsensitiveCompare(repo) == .orderedSame } }
    }

    /// The project a task belongs to: its own, else the nearest parent's.
    func project(ofTask id: Int?) -> String? {
        guard let id else { return nil }
        let tree = taskTree
        for candidate in [id] + tree.ancestors(of: id) {
            if let project = task(candidate)?.project { return project }
        }
        return nil
    }

    /// Where a project's sessions start: its folder, else the folder its sessions ran in most.
    func folder(of project: String) -> String? {
        if let folder = links(of: project).folder { return folder }
        return guessedFolder(of: project)
    }

    /// `hq ls projects`: the name, its folder (or the guess), repositories and open tasks.
    func projectJSON(_ project: String) -> [String: Any] {
        let links = links(of: project)
        let key = Self.projectKey(project)
        var json: [String: Any] = ["name": labelNames.project(key: key) ?? project,
                                   "openTasks": tasks.filter { $0.status != .done && $0.project.map(Self.projectKey) == key }.count]
        if let folder = links.folder { json["folder"] = folder; json["folders"] = links.folders } else if let guess = guessedFolder(of: project) { json["folderGuess"] = guess }
        if !links.repos.isEmpty { json["repos"] = links.repos }
        if !projectFilter.shows(key) { json["hidden"] = true }
        return json
    }

    /// `hq ls projects`: every project, then Default, what matches none.
    var projectsListJSON: [[String: Any]] {
        var fallback: [String: Any] = ["name": defaultProjectName, "default": true,
                                       "openTasks": tasks.filter { $0.status != .done && project(ofTask: $0.id) == nil }.count]
        if !projectFilter.shows(ProjectFilter.defaultKey) { fallback["hidden"] = true }
        return allProjects.map(projectJSON) + [fallback]
    }

    /// The folder the sessions on a project's tasks ran in most, the latest first on a tie.
    func guessedFolder(of project: String) -> String? {
        let key = Self.projectKey(project)
        var counts: [String: (count: Int, last: Date)] = [:]
        for session in sessions where !session.cwd.isEmpty
        && tasks(of: session.id).contains(where: { $0.project.map(Self.projectKey) == key }) {
            let entry = counts[session.cwd] ?? (0, .distantPast)
            counts[session.cwd] = (entry.count + 1, max(entry.last, lastActivity(session)))
        }
        return counts.max { ($0.value.count, $0.value.last) < ($1.value.count, $1.value.last) }
            .map { ($0.key as NSString).abbreviatingWithTildeInPath }
    }
}

/// A project's links as stored, with its name as the user wrote it.
struct StoredProject: Codable, Equatable {
    var name: String?
    var links: ProjectLinks
}

// MARK: Which project, and is it shown

/// Each item's project, as a key (`projectKey`; Default is `ProjectFilter.defaultKey`), first match wins (DESIGN.md §3,
/// T-863). One per change of what it reads (`AppModel.projectLookup`): its maps are built once, each key found once.
final class ProjectLookup {
    let model: AppModel
    let places: [ProjectPlace]
    private let pullRequests: [String: GitHubItem]
    /// The first task that links each address.
    private let linkingTask: [String: Int]
    private let files: [String: FileItem]
    private let artifacts: [URL: ArtifactItem]
    private var taskKeys: [Int: String] = [:]
    private var sessionKeys: [String: String] = [:]
    /// How many were built, for the self-test.
    static var builds = 0

    init(_ model: AppModel) {
        self.model = model
        Self.builds += 1
        places = model.allProjects.map { name in
            let links = model.links(of: name)
            let folders = links.folders.map { (($0 as NSString).expandingTildeInPath as NSString).standardizingPath }
            return ProjectPlace(key: AppModel.projectKey(name), folders: folders, repos: links.repos)
        }
        pullRequests = Dictionary((model.github?.items ?? []).map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        var linking: [String: Int] = [:]
        for task in model.tasks { for link in task.links where linking[link.absoluteString] == nil { linking[link.absoluteString] = task.id } }
        linkingTask = linking
        files = Dictionary(model.files.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        artifacts = Dictionary(model.artifacts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func key(_ name: String?) -> String { name.map(AppModel.projectKey) ?? ProjectFilter.defaultKey }

    /// A task: its own project, else the nearest parent's.
    func task(_ id: Int?) -> String {
        guard let id else { return Self.key(nil) }
        if let known = taskKeys[id] { return known }
        let key = Self.key(model.project(ofTask: id))
        taskKeys[id] = key
        return key
    }

    /// A session goes with its team: its top session's task (an open one first), else its folder, else its origin's repository.
    func session(_ item: SessionItem) -> String {
        if let known = sessionKeys[item.id] { return known }
        let key = sessionKey(item)
        sessionKeys[item.id] = key
        return key
    }

    private func sessionKey(_ item: SessionItem) -> String {
        var top = model.session(item.id) ?? item
        var seen: Set<String> = [item.id]
        while let parent = top.parent, seen.insert(parent).inserted, let next = model.session(parent) { top = next }
        if let own = top.project { return Self.key(own) }
        let tasks = model.tasks(of: top.id)
        if let found = tasks.first(where: { $0.status != .done }) ?? tasks.first { return task(found.id) }
        if !top.cwd.isEmpty, let key = ProjectPlace.project(holding: (top.cwd as NSString).standardizingPath, in: places) { return key }
        if let origin = top.origin, let key = ProjectPlace.project(ofRepo: origin, in: places) { return key }
        return ProjectFilter.defaultKey
    }

    /// A PR or an issue: the project with its repository, else its task's.
    func pullRequest(_ item: GitHubItem) -> String {
        if let key = ProjectPlace.project(ofRepo: item.repo, in: places) { return key }
        if let task = linkingTask[item.url] { return self.task(task) }
        return ProjectFilter.defaultKey
    }

    func file(_ item: FileItem) -> String { item.project.map(AppModel.projectKey) ?? task(item.tasks.first) }

    func artifact(_ item: ArtifactItem) -> String { item.project.map(AppModel.projectKey) ?? task(item.tasks.first) }

    /// A notification or a reminder: its session or PR, else the first thing it links, else a reminder's own project.
    func notice(_ notice: Notice) -> String {
        let linked = linkedKey(notice)
        return linked == ProjectFilter.defaultKey ? notice.project.map(AppModel.projectKey) ?? linked : linked
    }

    private func linkedKey(_ notice: Notice) -> String {
        if notice.kind == .session, let id = notice.source, let session = model.session(id) { return self.session(session) }
        for link in notice.links {
            switch ModalRoute(key: link) {
            case .task(let id): return task(id)
            case .session(let id): if let session = model.session(id) { return self.session(session) }
            case .github(let url): if let key = github(url) { return key }
            case .file(let id): if let file = files[id] { return self.file(file) }
            case .artifact(let url): if let artifact = artifacts[url] { return self.artifact(artifact) }
            default: continue
            }
        }
        return ProjectFilter.defaultKey
    }

    private func github(_ url: String) -> String? {
        if let item = pullRequests[url] { return pullRequest(item) }
        let parts = URL(string: url)?.pathComponents ?? []
        return parts.count > 2 ? ProjectPlace.project(ofRepo: "\(parts[1])/\(parts[2])", in: places) : nil
    }
}

extension AppModel {
    /// The keys the filter knows: every project's, then Default's.
    var projectFilterKeys: [String] { allProjects.map(Self.projectKey) + [ProjectFilter.defaultKey] }

    /// Each item's project, until the sessions, tasks, files, artifacts, PRs or projects' links change (T-867).
    var projectLookup: ProjectLookup {
        // What it reads, read here too: a view that asks for it redraws when one changes, the lookup cached or not.
        _ = (sessions.count, tasks.count, files.count, artifacts.count, github?.items.count, projectLinks.count)
        if let lookupCache { return lookupCache }
        let lookup = ProjectLookup(self)
        lookupCache = lookup
        return lookup
    }

    /// The items of a list whose project the filter shows; all of them while nothing is filtered.
    func inShownProjects<Item>(_ items: [Item], _ key: (ProjectLookup, Item) -> String) -> [Item] {
        guard projectFilter.isFiltering else { return items }
        let lookup = projectLookup, filter = projectFilter
        return items.filter { filter.shows(key(lookup, $0)) }
    }

    /// The open cards the filter shows: a team with its top session.
    var shownSessions: [SessionItem] { inShownProjects(gridSessions) { $0.session($1) } }

    /// The notifications and reminders the filter shows.
    var shownNotices: [Notice] {
        guard projectFilter.isFiltering else { return notices }
        // Read before the cache: a view that shows these redraws when a notification comes, the lookup's inputs too.
        _ = (noticeStore.notices.count, projectLookup)
        if let shownNoticesCache { return shownNoticesCache }
        let shown = inShownProjects(notices) { $0.notice($1) }
        shownNoticesCache = shown
        return shown
    }

    func shows(_ session: SessionItem) -> Bool {
        !projectFilter.isFiltering || projectFilter.shows(projectLookup.session(session))
    }

    /// One project in the Projects menu: shown or not, and what waits there while hidden.
    struct ProjectRow: Equatable {
        var key: String
        var name: String
        var shown: Bool
        var waiting: Int

        var isDefault: Bool { key == ProjectFilter.defaultKey }
        /// "1 needs you", "2 need you".
        var waitingWords: String { "\(waiting) need\(waiting == 1 ? "s" : "") you" }
    }

    /// A project's color in its menus and lists: Default's is gray.
    func projectColor(_ row: ProjectRow) -> LabelColor { row.isDefault ? .gray : labelColor(.project, row.name) }

    /// Every project by name, then Default; a hidden one counts the sessions, reviews, pings and due reminders that wait on
    /// the user there.
    var projectRows: [ProjectRow] {
        var waits: [String: Int] = [:]
        if projectFilter.isFiltering {
            let lookup = projectLookup
            for session in gridSessions where session.waitsOnUser { waits[lookup.session(session), default: 0] += 1 }
            for item in allReviewRequests where waitsForReview(item) && !dismissed(item) { waits[lookup.pullRequest(item), default: 0] += 1 }
            for notice in notices where unread(notice) {
                waits[lookup.notice(notice), default: 0] += 1
            }
        }
        let names = allProjects.map { ($0, Self.projectKey($0)) } + [(defaultProjectName, ProjectFilter.defaultKey)]
        return names.map { name, key in
            let shown = projectFilter.shows(key)
            return ProjectRow(key: key, name: name, shown: shown, waiting: shown ? 0 : waits[key] ?? 0)
        }
    }

    /// What the Projects button shows beside its glyph while filtered (T-927): how many show, or the one project's name.
    enum ProjectsLabel: Equatable {
        case count(Int)
        case one(String)
    }

    /// The Projects button's label while filtered; nil while every project shows.
    var projectFilterLabel: ProjectsLabel? {
        guard projectFilter.isFiltering else { return nil }
        let shown = projectRows.filter(\.shown)
        return shown.count == 1 ? .one(shown[0].name) : .count(shown.count)
    }

    /// A click on a project in the Projects menu: shown, it hides; hidden, it shows.
    func toggleProject(_ key: String) { projectFilter = projectFilter.toggled(key, among: projectFilterKeys) }

    /// ⌥-click: that project alone.
    func showOnlyProject(_ key: String) { projectFilter = ProjectFilter.only([key]).normalized(among: projectFilterKeys) }

    func showAllProjects() { projectFilter = .all }

    /// The one project the filter shows, by name: what the user creates starts in it (T-916). Nil while several, all or Default show.
    var shownProject: String? {
        let shown = projectFilterKeys.filter(projectFilter.shows)
        guard projectFilter.isFiltering, shown.count == 1, shown[0] != ProjectFilter.defaultKey else { return nil }
        return labelNames.project(key: shown[0])
    }

    /// A project's key from what a session typed: a project's name, any case, or Default.
    func projectKey(named name: String) -> String? {
        if name.caseInsensitiveCompare(defaultProjectName) == .orderedSame { return ProjectFilter.defaultKey }
        let key = Self.projectKey(name)
        return projectFilterKeys.contains(key) && !key.isEmpty ? key : nil
    }

    /// The project's name for a key.
    func projectName(ofKey key: String) -> String {
        key == ProjectFilter.defaultKey ? defaultProjectName : labelNames.project(key: key) ?? key
    }
}

// MARK: Rename, merge, delete

/// The archived tasks a project change rewrote, filled in once the note writer has them: Undo puts back those only.
nonisolated final class ArchivedProjectChange: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Int] = []

    var ids: [Int] {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

extension AppModel {
    /// Renames a project, or merges it into the project that already has the name: every task, file, artifact and session
    /// that names it, archived tasks too, its folders and repositories, its color and its place in the filter. One Undo.
    func renameProject(_ old: String, to new: String) {
        let name = new.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name != old else { return }
        if Self.projectKey(old) == ProjectFilter.defaultKey || old.caseInsensitiveCompare(defaultProjectName) == .orderedSame {
            return defaultProjectName = name
        }
        moveProject(old, to: labelNames.project(named: name) ?? name,
                    action: allProjects.contains { Self.projectKey($0) == Self.projectKey(name) && $0 != old } ? "Merge Projects" : "Rename Project")
    }

    /// Deletes a project: what named it moves to `target`, or to Default (no project); its folders and repositories go. One Undo.
    func deleteProject(_ name: String, into target: String? = nil) {
        guard Self.projectKey(name) != ProjectFilter.defaultKey else { return }
        moveProject(name, to: target, action: "Delete Project")
    }

    /// How many things name a project now, for the Delete sheet and `hq project delete`: open tasks, sessions, files,
    /// artifacts, reminders to come.
    func projectUse(_ name: String) -> (tasks: Int, sessions: Int, files: Int, artifacts: Int, reminders: Int) {
        let key = Self.projectKey(name)
        return (tasks.count { $0.status != .done && $0.project.map(Self.projectKey) == key },
                sessions.count { $0.closedAt == nil && $0.project.map(Self.projectKey) == key },
                files.count { $0.project.map(Self.projectKey) == key }, artifacts.count { $0.project.map(Self.projectKey) == key },
                notices.count { $0.kind == .reminder && $0.readAt == nil && $0.project.map(Self.projectKey) == key })
    }

    /// "3 open tasks, 1 file, 2 artifacts, 4 sessions and 1 reminder": what moves when the project goes.
    func projectUseText(_ name: String) -> String {
        let use = projectUse(name)
        let parts = [(use.tasks, "open task"), (use.files, "file"), (use.artifacts, "artifact"), (use.sessions, "session"), (use.reminders, "reminder")]
            .map { count, word in "\(count) \(word)\(count == 1 ? "" : "s")" }
        return parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
    }

    private func moveProject(_ old: String, to new: String?, action: String) {
        let oldKey = Self.projectKey(old), newKey = new.map(Self.projectKey)
        let named = { (project: String?) in project.map(Self.projectKey) == oldKey }
        editTasks(action) { tasks in
            for id in Array(tasks.keys) where named(tasks[id]?.project) { tasks[id]?.project = new }
        }
        for file in files where named(file.project) { setFileLabels(file.id, project: .some(new)) }
        for artifact in artifacts where named(artifact.project) { setArtifactLabels(artifact.id, project: .some(new)) }
        let before = (sessions: sessions, links: projectLinks, colors: labelColors, filter: projectFilter)
        var after = sessions
        for index in after.indices where named(after[index].project) { after[index].project = new }
        if after != sessions { sessions = after }
        let reminders = Set(notices.filter { named($0.project) }.map(\.id))
        if !reminders.isEmpty { notices = Self.setProject(new, of: reminders, in: notices) }
        // Its folders and repositories join the project it becomes; deleted, they go.
        var links = projectLinks
        let moved = links.removeValue(forKey: oldKey)
        if let new, let newKey, let moved {
            var merged = links[newKey]?.links ?? ProjectLinks()
            merged.folders += moved.links.folders.filter { !merged.folders.contains($0) }
            merged.repos += moved.links.repos.filter { repo in !merged.repos.contains { $0.caseInsensitiveCompare(repo) == .orderedSame } }
            links[newKey] = StoredProject(name: new, links: merged)
        }
        projectLinks = links
        let oldColor = "\(LabelKind.project.rawValue):\(old.lowercased())"
        if let color = labelColors.removeValue(forKey: oldColor), let new {
            let newColor = "\(LabelKind.project.rawValue):\(new.lowercased())"
            if labelColors[newColor] == nil { labelColors[newColor] = color }
        }
        projectFilter = (newKey.map { projectFilter.renamed(oldKey, to: $0) } ?? projectFilter).normalized(among: projectFilterKeys)
        let change = moveArchived(oldKey, to: new)
        registerUndo(action) { model in
            model.sessions = before.sessions
            if !reminders.isEmpty { model.notices = Self.setProject(old, of: reminders, in: model.notices) }
            model.projectLinks = before.links
            model.labelColors = before.colors
            model.projectFilter = before.filter
            model.restoreArchived(change, to: old)
        }
        undoManager?.setActionName(action)
    }

    private static func setProject(_ project: String?, of ids: Set<Notice.ID>, in notices: [Notice]) -> [Notice] {
        notices.map { notice in
            var notice = notice
            if ids.contains(notice.id) { notice.project = project }
            return notice
        }
    }

    /// Archived tasks that name the project take its new name, on the note writer: the index says which.
    private func moveArchived(_ key: String, to project: String?) -> ArchivedProjectChange {
        let change = ArchivedProjectChange()
        guard let vault else { return change }
        let store = ArchiveStore.shared
        writeNotes([]) {
            let ids = store.index().entries.filter { $0.project.map(AppModel.projectKey) == key }.map(\.id)
            guard !ids.isEmpty else { return }
            change.ids = ids
            try vault.setArchivedProject(ids, to: project)
            store.update { index in for i in index.entries.indices where ids.contains(index.entries[i].id) { index.entries[i].project = project } }
        }
        return change
    }

    private func restoreArchived(_ change: ArchivedProjectChange, to project: String) {
        guard let vault else { return }
        let store = ArchiveStore.shared
        writeNotes([]) {
            let ids = change.ids
            guard !ids.isEmpty else { return }
            try vault.setArchivedProject(ids, to: project)
            store.update { index in for i in index.entries.indices where ids.contains(index.entries[i].id) { index.entries[i].project = project } }
        }
    }
}

extension AppModel {
    /// A session's own project (Session › Project ▸, `hq session new --project`); nil: its team's tasks and folder say. One Undo.
    func setSessionProject(_ id: String, _ project: String?) {
        guard var item = session(id) else { return }
        let old = item.project, name = project?.trimmingCharacters(in: .whitespaces)
        item.project = name?.isEmpty == false ? name : nil
        guard item.project != old else { return }
        put(item)
        registerUndo("Set Project") { model in
            guard var back = model.session(id) else { return }
            back.project = old
            model.put(back)
        }
    }
}

extension AppModel {
    /// What a project holds now, as the filter resolves it: open tasks and open sessions.
    func projectCounts(_ key: String) -> (tasks: Int, sessions: Int) {
        let lookup = projectLookup
        return (tasks.count { $0.status != .done && lookup.task($0.id) == key }, gridSessions.count { lookup.session($0) == key })
    }

    /// Another project with the same folder, which matching then gives to the first by name.
    func otherProject(withFolder folder: String, than project: String) -> String? {
        allProjects.first { $0 != project && links(of: $0).folders.contains(folder) }
    }

    /// "Now in Registry: 31 open tasks · 4 sessions · 6 pull requests · 2 files · 1 artifact".
    func projectNowLine(_ key: String) -> String {
        let lookup = projectLookup
        let tasks = tasks.count { $0.status != .done && lookup.task($0.id) == key }
        let sessions = gridSessions.count { lookup.session($0) == key }
        let prs = (github?.items ?? []).count { $0.kind == .pullRequest && ($0.state == .open || $0.state == .draft) && lookup.pullRequest($0) == key }
        let files = files.count { lookup.file($0) == key }, artifacts = artifacts.count { lookup.artifact($0) == key }
        func count(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        return "Now in \(projectName(ofKey: key)): " + [count(tasks, "open task"), count(sessions, "session"), count(prs, "pull request"),
                                                      count(files, "file"), count(artifacts, "artifact")].joined(separator: " · ")
    }
}
