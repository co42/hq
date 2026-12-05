import Foundation
import HQKit

extension SessionItem {
    func agentJSON(_ model: AppModel) -> JSONObject {
        var json: JSONObject = ["id": id, "name": name, "state": startTrouble?.title ?? status.title, "since": JSON.date(status.since),
                                "cwd": cwd, "branch": branch, "tasks": model.tasks(of: id).map(\.key)]
        if let reason { json["reason"] = reason }
        if let startTrouble { json["reason"] = "It " + startTrouble.because }
        if let closedAt {
            json["closed"] = true
            json["closedAt"] = JSON.date(closedAt)
        }
        if let live = model.continuing(id) { json["continuedAs"] = live.id }
        if let role = model.role(named: role) { json["role"] = role.name }
        if let parent = model.parentSession(of: id) { json["parent"] = parent.id }
        if !links.isEmpty { json["links"] = links }
        if isRunning {
            if let model = self.model { json["model"] = model }
            if let effort { json["effort"] = effort }
            if let contextTokens { json["context"] = contextTokens }
            if let running = model.runningBackgroundTasks(id) { json["backgroundTasks"] = running }
            if model.runtime.keptRunning.contains(id) { json["keptRunning"] = true }
        }
        return json
    }
}

extension TaskItem {
    func agentJSON(_ model: AppModel) -> JSONObject {
        var json: JSONObject = ["id": key, "title": title, "status": status.rawValue,
                                "tags": tags, "sessions": sessions,
                                "modified": JSON.date(modified)]
        if let project { json["project"] = project }
        if let parent { json["parent"] = "T-\(parent)" }
        if !links.isEmpty { json["links"] = links.map(\.absoluteString) }
        if !related.isEmpty { json["related"] = related.map { "T-\($0)" } }
        if blocked { json["blocked"] = true }
        if blocked, let blockedReason { json["blockedReason"] = blockedReason }
        if !blockedBy.isEmpty { json["blockedBy"] = blockedBy.map { "T-\($0)" } }
        if !after.isEmpty { json["after"] = after.map { "T-\($0)" } }
        json["state"] = model.taskFlow.state(id).rawValue
        if let flow = model.flowText(id) { json["flow"] = flow }
        if let path { json["path"] = path }
        return json
    }
}

extension FileItem {
    /// What `hq file show` takes: the note's file name without .md.
    var name: String { id.hasSuffix(".md") ? String(id.dropLast(3)) : id }

    var agentJSON: JSONObject {
        var json: JSONObject = ["name": name, "path": path ?? "hq/files/\(id)", "title": title, "modified": JSON.date(modified)]
        if !tasks.isEmpty { json["tasks"] = tasks.map { "T-\($0)" } }
        return json
    }
}

extension ArtifactItem {
    var agentJSON: JSONObject {
        var json: JSONObject = ["url": id.absoluteString, "title": title, "published": JSON.date(published)]
        if !tasks.isEmpty { json["tasks"] = tasks.map { "T-\($0)" } }
        return json
    }
}

extension TaskItem {
    /// A parent or a subtask in `task show`: its key, status and title.
    var briefJSON: JSONObject { ["id": key, "status": status.rawValue, "title": title] }
}

extension AppModel {
    /// What holds a task, for hq's lines: "Blocked: why", "blocked by T-285", "after T-283", "held by T-280", and "ready" when asked.
    func flowText(_ id: Int, ready: Bool = false) -> String? {
        guard let task = task(id), task.status != .done else { return nil }
        let flow = taskFlow
        var parts: [String] = []
        if task.blocked { parts.append(task.blockedReason.map { "Blocked: \($0)" } ?? "Blocked") }
        let by = flow.openBlockers(id), before = flow.openBefore(id)
        if !by.isEmpty { parts.append("blocked by " + by.map { "T-\($0)" }.joined(separator: ", ")) }
        if !before.isEmpty { parts.append("after " + before.map { "T-\($0)" }.joined(separator: ", ")) }
        if flow.state(id) == .held, let holder = flow.holder(id) { parts.append("held by T-\(holder)") }
        if flow.state(id) == .later, task.status != .backlog,
           let story = TaskStatus.backlogAncestors(of: id, parent: { self.task($0)?.parent }, status: { self.task($0)?.status }).first {
            parts.append("later: T-\(story) is in the backlog")
        }
        if ready, flow.state(id) == .ready, taskTree.children(of: id).isEmpty { parts.append("ready") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The projects a session works in: its tasks', else the ones whose folder holds its own.
    func projects(of session: SessionItem, tasks: [TaskItem]) -> Set<String> {
        let named = Set(tasks.compactMap { project(ofTask: $0.id) })
        guard named.isEmpty, !session.cwd.isEmpty else { return named }
        return Set(allProjects.filter { name in
            guard let folder = folder(of: name).map({ ($0 as NSString).expandingTildeInPath }) else { return false }
            return session.cwd == folder || session.cwd.hasPrefix(folder + "/")
        })
    }

    /// "1 of 17 done · 5 doing · 5 blocked · 1 ready", or "1/17 · 5 blocked" for a subtask's line.
    func progressText(_ tally: TaskFlow.Tally, short: Bool) -> String {
        let blocked = tally.blocked > 0 ? " · \(tally.blocked) blocked" : ""
        if short { return "\(tally.done)/\(tally.total)\(blocked)" }
        let doing = tally.doing > 0 ? " · \(tally.doing) doing" : ""
        let ready = tally.ready > 0 ? " · \(tally.ready) ready" : ""
        let later = tally.later > 0 ? " · \(tally.later) in the backlog" : ""
        return "\(tally.done) of \(tally.total) done\(doing)\(blocked)\(ready)\(later)"
    }

    /// What `task show` lists as linked: the files, artifacts, PRs, issues and tasks under the task's row.
    func linkJSON(_ route: ModalRoute) -> JSONObject {
        switch route {
        case .file(let id): ["kind": "file", "title": title(of: route), "name": file(id)?.name ?? id, "path": file(id)?.path ?? "hq/files/\(id)"]
        case .artifact(let url): ["kind": "artifact", "title": title(of: route), "url": url.absoluteString]
        case .github(let url):
            if let item = githubItem(url) {
                ["kind": item.kind == .issue ? "issue" : "pr", "title": title(of: route), "state": item.state.rawValue, "url": url]
            } else {
                ["kind": "github", "title": title(of: route), "url": url]
            }
        case .task(let id): ["kind": "task", "id": "T-\(id)", "status": task(id)?.status.rawValue ?? "", "title": title(of: route)]
        case .session(let id): ["kind": "session", "id": id, "title": title(of: route)]
        case .web(let url): ["kind": "web", "title": title(of: route), "url": url]
        case .slack(let url): ["kind": "slack", "title": title(of: route), "url": url]
        case .start, .closedSessions, .roles, .newTask, .newReminder, .newFile, .importArtifact, .archive, .archivedTask, .block: ["kind": "other", "title": title(of: route)]
        }
    }

    /// A ping or a reminder; its state: ping (unread), read, due, later (its time to come), done.
    func noticeJSON(_ row: Notice) -> JSONObject {
        let state = row.kind == .session ? (row.readAt == nil ? "ping" : "read") : row.readAt != nil ? "done" : (row.dueAt ?? .distantPast) > now ? "later" : "due"
        var json: JSONObject = ["id": row.id.uuidString, "state": state, "kind": row.kind.rawValue,
                                "text": row.text, "at": JSON.date(row.at),
                                "links": row.links.compactMap { ModalRoute(key: $0).map(linkJSON) }]
        if let source = row.source { json["source"] = source }
        if row.count > 1 { json["count"] = row.count }
        if let due = row.dueAt {
            json["due"] = JSON.date(due)
            json["when"] = ReminderTime.full(due)
        }
        if let read = row.readAt { json["read"] = JSON.date(read) }
        return json
    }
}

extension GitHubItem {
    var agentJSON: JSONObject {
        ["url": url, "title": title, "kind": kind.rawValue, "state": state.rawValue, "repo": repo, "number": number,
         "author": author, "review": review.rawValue, "checks": checks.rawValue, "reviewRequested": reviewRequested,
         "approved": approved, "updated": updatedAt.formatted(.iso8601)]
    }
}
