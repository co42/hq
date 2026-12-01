import AppKit
import HQKit
import SwiftUI

/// Where a project lives: the folder its sessions start in, and its GitHub repositories (`owner/name`).
struct ProjectLinks: Codable, Equatable {
    var folder: String?
    var repos: [String] = []

    var isEmpty: Bool { folder == nil && repos.isEmpty }
}

extension AppModel {
    /// Every project: the ones in use and the ones with links.
    var allProjects: [String] {
        var names = projects
        for (key, stored) in projectLinks where !names.contains(where: { Self.projectKey($0) == key }) {
            if let name = stored.name { names.append(name) }
        }
        return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func links(of project: String) -> ProjectLinks {
        projectLinks[Self.projectKey(project)]?.links ?? ProjectLinks()
    }

    /// Sets a project's folder and repositories; nil leaves one as it is. A project named here exists even with no task yet.
    func setLinks(_ project: String, folder: String?? = nil, repos: [String]? = nil) {
        let name = project.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var links = links(of: name)
        if let folder { links.folder = folder.map { ($0 as NSString).abbreviatingWithTildeInPath }.flatMap { $0.isEmpty ? nil : $0 } }
        if let repos {
            var seen = Set<String>()
            links.repos = repos.map(Self.repoName).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        }
        projectLinks[Self.projectKey(name)] = StoredProject(name: projects.first { Self.projectKey($0) == Self.projectKey(name) } ?? name, links: links)
    }

    /// `owner/name` from what the user types or pastes: a GitHub URL, `owner/name.git`, spaces.
    static func repoName(_ text: String) -> String {
        var name = text.trimmingCharacters(in: .whitespaces)
        for prefix in ["https://github.com/", "http://github.com/", "github.com/", "git@github.com:"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        if name.hasSuffix(".git") { name.removeLast(4) }
        let parts = name.split(separator: "/").prefix(2)
        return parts.count == 2 ? parts.joined(separator: "/") : ""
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
        var json: [String: Any] = ["name": allProjects.first { Self.projectKey($0) == key } ?? project,
                                   "openTasks": tasks.filter { $0.status != .done && $0.project.map(Self.projectKey) == key }.count]
        if let folder = links.folder { json["folder"] = folder } else if let guess = guessedFolder(of: project) { json["folderGuess"] = guess }
        if !links.repos.isEmpty { json["repos"] = links.repos }
        if !projectFilter.shows(key) { json["hidden"] = true }
        return json
    }

    /// `hq ls projects`: every project, then Default, what matches none.
    var projectsListJSON: [[String: Any]] {
        var fallback: [String: Any] = ["name": Self.defaultProjectName, "default": true,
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

// MARK: Settings

/// Settings › Projects: each project's folder and GitHub repositories.
struct ProjectsSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let projects = model.allProjects
        if projects.isEmpty {
            Section {
                Text("No project yet. A task's project chip, or `#Name` in its title, makes one.").foregroundStyle(.secondary)
            }
        }
        ForEach(projects, id: \.self) { project in
            ProjectSection(project: project)
        }
    }
}

private struct ProjectSection: View {
    let project: String
    @Environment(AppModel.self) private var model
    @State private var repos = ""

    var body: some View {
        let links = model.links(of: project)
        Section {
            LabeledContent("Folder") {
                HStack(spacing: Space.sm) {
                    if let folder = links.folder {
                        Text(folder).kitType(.key).lineLimit(1).truncationMode(.middle)
                    } else {
                        Text(model.guessedFolder(of: project).map { "\($0) (from its sessions)" } ?? "Not set")
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Button("Choose…") { choose() }
                    if links.folder != nil {
                        Button("Clear", icon: .close) { model.setLinks(project, folder: .some(nil)) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Forget the folder")
                    }
                }
            }
            TextField("GitHub", text: $repos, prompt: Text("owner/name, owner/name"))
                .onSubmit { model.setLinks(project, repos: repos.split(separator: ",").map(String.init)) }
                .help("Its repositories: review sessions on their PRs start in its folder")
        } header: {
            LabelChip(text: project, color: model.labelColor(.project, project), icon: .project)
        }
        .onAppear { repos = links.repos.joined(separator: ", ") }
        .onChange(of: links.repos) { _, next in repos = next.joined(separator: ", ") }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        panel.message = "Where \(project)'s sessions start"
        if let folder = model.folder(of: project) { panel.directoryURL = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath) }
        if panel.runModal() == .OK, let url = panel.url { model.setLinks(project, folder: .some(url.path)) }
    }
}

// MARK: Which project, and is it shown

/// Each item's project, as a key (`projectKey`; Default is `ProjectFilter.defaultKey`), first match wins (DESIGN.md §3,
/// T-863). Made once per list: it reads the projects' folders and repositories once.
struct ProjectLookup {
    let model: AppModel
    let places: [ProjectPlace]

    init(_ model: AppModel) {
        self.model = model
        places = model.allProjects.map { name in
            let links = model.links(of: name)
            let folders = links.folder.map { [(($0 as NSString).expandingTildeInPath as NSString).standardizingPath] } ?? []
            return ProjectPlace(key: AppModel.projectKey(name), folders: folders, repos: links.repos)
        }
    }

    private static func key(_ name: String?) -> String { name.map(AppModel.projectKey) ?? ProjectFilter.defaultKey }

    /// A task: its own project, else the nearest parent's.
    func task(_ id: Int?) -> String { Self.key(model.project(ofTask: id)) }

    /// A session goes with its team: its top session's task (an open one first), else its folder, else its origin's repository.
    func session(_ item: SessionItem) -> String {
        var top = item
        var seen: Set<String> = [item.id]
        while let parent = top.parent, seen.insert(parent).inserted, let next = model.session(parent) { top = next }
        let tasks = model.tasks(of: top.id)
        if let task = tasks.first(where: { $0.status != .done }) ?? tasks.first { return self.task(task.id) }
        if !top.cwd.isEmpty, let key = ProjectPlace.project(holding: (top.cwd as NSString).standardizingPath, in: places) { return key }
        if let origin = top.origin, let key = ProjectPlace.project(ofRepo: origin, in: places) { return key }
        return ProjectFilter.defaultKey
    }

    /// A PR or an issue: the project with its repository, else its task's.
    func pullRequest(_ item: GitHubItem) -> String {
        if let key = ProjectPlace.project(ofRepo: item.repo, in: places) { return key }
        if let task = model.tasks.first(where: { $0.links.contains { $0.absoluteString == item.url } }) { return self.task(task.id) }
        return ProjectFilter.defaultKey
    }

    func file(_ item: FileItem) -> String { item.project.map(AppModel.projectKey) ?? task(item.tasks.first) }

    func artifact(_ item: ArtifactItem) -> String { item.project.map(AppModel.projectKey) ?? task(item.tasks.first) }

    /// A notification or a reminder: its session or PR, else the first thing it links.
    func notice(_ notice: Notice) -> String {
        if notice.kind == .session, let id = notice.source, let session = model.session(id) { return self.session(session) }
        if notice.kind == .github, let url = notice.source, let key = github(url) { return key }
        for link in notice.links {
            switch ModalRoute(noticeKey: link) {
            case .task(let id): return task(id)
            case .session(let id): if let session = model.session(id) { return self.session(session) }
            case .github(let url): if let key = github(url) { return key }
            case .file(let id): if let file = model.files.first(where: { $0.id == id }) { return self.file(file) }
            case .artifact(let url): if let artifact = model.artifacts.first(where: { $0.id == url }) { return self.artifact(artifact) }
            default: continue
            }
        }
        return ProjectFilter.defaultKey
    }

    private func github(_ url: String) -> String? {
        if let item = model.github?.items.first(where: { $0.url == url }) { return pullRequest(item) }
        let parts = URL(string: url)?.pathComponents ?? []
        return parts.count > 2 ? ProjectPlace.project(ofRepo: "\(parts[1])/\(parts[2])", in: places) : nil
    }
}

extension AppModel {
    /// Default's name in the Projects menu: what matches no project.
    static let defaultProjectName = "Default"

    /// The keys the filter knows: every project's, then Default's.
    var projectFilterKeys: [String] { allProjects.map(Self.projectKey) + [ProjectFilter.defaultKey] }

    /// The items of a list whose project the filter shows; all of them while nothing is filtered.
    func inShownProjects<Item>(_ items: [Item], _ key: (ProjectLookup, Item) -> String) -> [Item] {
        guard projectFilter.isFiltering else { return items }
        let lookup = ProjectLookup(self), filter = projectFilter
        return items.filter { filter.shows(key(lookup, $0)) }
    }

    /// The open cards the filter shows: a team with its top session.
    var shownSessions: [SessionItem] { inShownProjects(gridSessions) { $0.session($1) } }

    /// The notifications and reminders the filter shows.
    var shownNotices: [Notice] { inShownProjects(notices) { $0.notice($1) } }

    func shows(_ session: SessionItem) -> Bool {
        !projectFilter.isFiltering || projectFilter.shows(ProjectLookup(self).session(session))
    }

    /// One project in the Projects menu: shown or not, and what waits there while hidden.
    struct ProjectRow: Equatable {
        var key: String
        var name: String
        var shown: Bool
        var waiting: Int
    }

    /// Every project by name, then Default; a hidden one counts the sessions, reviews and pings that wait on the user there.
    var projectRows: [ProjectRow] {
        var waits: [String: Int] = [:]
        if projectFilter.isFiltering {
            let lookup = ProjectLookup(self)
            for session in gridSessions where session.isRunning && session.status.needsYou { waits[lookup.session(session), default: 0] += 1 }
            for item in allReviewRequests where waitsForReview(item) && !dismissed(item) { waits[lookup.pullRequest(item), default: 0] += 1 }
            for notice in notices where notice.level == .important && notice.readAt == nil && (notice.dueAt.map { $0 <= now } ?? true) {
                waits[lookup.notice(notice), default: 0] += 1
            }
        }
        let names = allProjects.map { ($0, Self.projectKey($0)) } + [(Self.defaultProjectName, ProjectFilter.defaultKey)]
        return names.map { name, key in
            let shown = projectFilter.shows(key)
            return ProjectRow(key: key, name: name, shown: shown, waiting: shown ? 0 : waits[key] ?? 0)
        }
    }

    /// The Projects button's words while filtered: the one project's name, else "3 of 7"; nil while every one shows.
    var projectFilterLabel: String? {
        guard projectFilter.isFiltering else { return nil }
        let rows = projectRows, shown = rows.filter(\.shown)
        return shown.count == 1 ? shown[0].name : "\(shown.count) of \(rows.count)"
    }

    /// A click on a project in the Projects menu: shown, it hides; hidden, it shows.
    func toggleProject(_ key: String) { projectFilter = projectFilter.toggled(key, among: projectFilterKeys) }

    /// ⌥-click: that project alone.
    func showOnlyProject(_ key: String) { projectFilter = ProjectFilter.only([key]).normalized(among: projectFilterKeys) }

    func showAllProjects() { projectFilter = .all }

    /// A project's key from what a session typed: a project's name, any case, or Default.
    func projectKey(named name: String) -> String? {
        if name.caseInsensitiveCompare(Self.defaultProjectName) == .orderedSame { return ProjectFilter.defaultKey }
        let key = Self.projectKey(name)
        return projectFilterKeys.contains(key) && !key.isEmpty ? key : nil
    }

    /// The project's name for a key.
    func projectName(ofKey key: String) -> String {
        key == ProjectFilter.defaultKey ? Self.defaultProjectName : allProjects.first { Self.projectKey($0) == key } ?? key
    }
}
