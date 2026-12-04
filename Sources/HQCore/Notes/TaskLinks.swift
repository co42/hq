import AppKit
import HQKit

extension AppModel {
    // MARK: Blocked, blocked by, after

    /// Each task's place in its story, worked out once per change to the tasks.
    var taskFlow: TaskFlow {
        _ = tasks.count
        if let cached = flowCache, cached.version == tasksVersion { return cached.flow }
        let flow = TaskFlow(tasks.map {
            TaskFlow.Node(id: $0.id, parent: $0.parent, done: $0.status == .done, doing: $0.status == .doing,
                          later: $0.status == .backlog, blocked: $0.blocked, blockedBy: $0.blockedBy, after: $0.after)
        }, tree: taskTree)
        flowCache = (tasksVersion, flow)
        return flow
    }

    /// Blocked: it can't be done now. The reason is optional.
    func block(_ id: Int, reason: String? = nil) {
        let reason = reason?.foldingBreaks.trimmingCharacters(in: .whitespaces)
        changeTask(id, "Block") { task in
            task.blocked = true
            task.blockedReason = reason?.isEmpty == false ? reason : nil
        }
    }

    /// A Blocked task's reason, edited: empty, it stays blocked with none.
    func setBlockedReason(_ id: Int, _ reason: String) {
        let reason = reason.foldingBreaks.trimmingCharacters(in: .whitespaces)
        guard let task = task(id), task.blocked, (task.blockedReason ?? "") != reason else { return }
        changeTask(id, "Edit Reason") { $0.blockedReason = reason.isEmpty ? nil : reason }
    }

    func unblock(_ id: Int) {
        changeTask(id, "Unblock") { task in
            task.blocked = false
            task.blockedReason = nil
        }
    }

    /// `id` is blocked by `other`, or comes after it. Nil once it's linked, else why it can't be.
    @discardableResult
    func addLink(_ id: Int, _ link: TaskFlow.Link, _ other: Int) -> TaskFlow.Refusal? {
        if let refusal = taskFlow.refusal(id, link, other) { return refusal }
        changeTask(id, link == .blockedBy ? "Blocked By" : "After") { task in
            if link == .blockedBy { task.blockedBy.append(other) } else { task.after.append(other) }
        }
        return nil
    }

    func removeLink(_ id: Int, _ link: TaskFlow.Link, _ other: Int) {
        changeTask(id, link == .blockedBy ? "Not Blocked By" : "Not After") { task in
            if link == .blockedBy { task.blockedBy.removeAll { $0 == other } } else { task.after.removeAll { $0 == other } }
        }
    }

    func unlink(task id: Int, url: URL) {
        changeTask(id, "Unlink") { $0.links.removeAll { $0 == url } }
    }

    /// A file, an artifact, a PR or issue, or a task linked to a task: it shows under the task's row. One Undo.
    func link(_ route: ModalRoute, to id: Int) {
        switch route {
        case .file(let name): changeFile(name, "Link to Task") { if !$0.tasks.contains(id) { $0.tasks.append(id) } }
        case .artifact(let url): changeArtifact(url, "Link to Task") { if !$0.tasks.contains(id) { $0.tasks.append(id) } }
        case .github(let url):
            if let address = URL(string: url) { link(task: id, url: address) }
            if GitHubLinks.isItem(url) && githubItem(url) == nil { pollGitHubSoon() }
        case .web(let url):
            // A claude.ai artifact is linked as one, recorded when HQ doesn't know it (T-1029).
            if let artifact = Self.artifactURL(url) {
                if artifacts.contains(where: { $0.id == artifact }) { link(.artifact(artifact), to: id) } else { importArtifact(artifact, title: "", task: id) }
            } else if let address = URL(string: url) {
                link(task: id, url: address)
            }
        case .slack(let url):
            if let address = URL(string: url) { link(task: id, url: address) }
            resolveSlack(url)
        case .task(let other): relate(id, to: other)
        case .session(let session): link(task: id, session: session)
        case .start, .closedSessions, .roles, .newTask, .newReminder, .newFile, .importArtifact, .archive, .archivedTask, .block: break
        }
    }

    /// Several items dropped on a task at once: one Undo, the event's.
    func link(_ routes: [ModalRoute], to id: Int) {
        for route in routes { link(route, to: id) }
    }

    func unlink(_ route: ModalRoute, from id: Int) {
        switch route {
        case .file(let name): changeFile(name, "Unlink") { $0.tasks.removeAll { $0 == id } }
        case .artifact(let url):
            changeArtifact(url, "Unlink") { $0.tasks.removeAll { $0 == id } }
            // A web link to the same page, from before HQ knew it, goes too.
            if task(id)?.links.contains(where: { Self.artifactURL($0.absoluteString) == url }) == true {
                changeTask(id, "Unlink") { $0.links.removeAll { Self.artifactURL($0.absoluteString) == url } }
            }
        case .github(let url), .web(let url), .slack(let url): if let address = URL(string: url) { unlink(task: id, url: address) }
        case .task(let other): unrelate(id, from: other)
        case .session(let session): unlink(task: id, session: session)
        case .start, .closedSessions, .roles, .newTask, .newReminder, .newFile, .importArtifact, .archive, .archivedTask, .block: break
        }
    }

    /// Linked by hand, so it can be unlinked: not a PR a session on the task opened.
    func isLinked(_ route: ModalRoute, to id: Int) -> Bool {
        switch route {
        case .file(let name): file(name)?.tasks.contains(id) ?? false
        case .artifact(let url): artifacts.first { $0.id == url }?.tasks.contains(id) ?? false
            || task(id)?.links.contains { Self.artifactURL($0.absoluteString) == url } ?? false
        case .github(let url), .web(let url), .slack(let url): task(id)?.links.contains { $0.absoluteString == url } ?? false
        case .task(let other): task(id)?.related.contains(other) == true
        case .session(let session): task(id)?.sessions.contains(session) ?? false
        case .start, .closedSessions, .roles, .newTask, .newReminder, .newFile, .importArtifact, .archive, .archivedTask, .block: false
        }
    }

    func changeArtifact(_ url: URL, _ action: String, _ change: (inout ArtifactItem) -> Void) { edit(\.artifacts, url, action, change) }
}

extension AppModel {
    /// The editor's list (T-368 item 6): HQ's files after `[[`, newest first, by any words of their name; the tasks after `T-`,
    /// doing, todo, then the backlog and done, by number or by a word of the title. Twenty at most.
    func markdownCompletions(_ kind: MarkdownCompletion, _ typed: String) -> [String] {
        switch kind {
        case .note:
            let query = typed.lowercased()
            return files.sorted { $0.modified > $1.modified }.map { ($0.id as NSString).deletingPathExtension }
                .filter { query.isEmpty || $0.lowercased().contains(query) }.prefix(20).map(\.self)
        case .task:
            let query = typed.dropFirst(2).lowercased()
            let rank: [TaskStatus: Int] = [.doing: 0, .todo: 1, .backlog: 2, .done: 3]
            return tasks.filter { query.isEmpty || String($0.id).hasPrefix(query) || $0.title.lowercased().contains(query) }
                .sorted { (rank[$0.status] ?? 4, $1.id) < (rank[$1.status] ?? 4, $0.id) }
                .prefix(20).map { "T-\($0.id) \($0.title)" }
        }
    }
}

extension AppModel {
    /// The tasks a file, an artifact, a PR or an issue is linked to, as their windows list them.
    func linkedTasks(_ route: ModalRoute) -> [TaskItem] {
        switch route {
        case .file(let name): return (file(name)?.tasks ?? []).compactMap { task($0) }
        case .artifact(let url):
            let own = artifacts.first { $0.id == url }?.tasks ?? []
            let byLink = tasks.filter { $0.links.contains { Self.artifactURL($0.absoluteString) == url } }.map(\.id)
            return (own + byLink.filter { !own.contains($0) }).compactMap { task($0) }
        case .github(let url): return tasks(linking: url)
        default: return []
        }
    }
}
