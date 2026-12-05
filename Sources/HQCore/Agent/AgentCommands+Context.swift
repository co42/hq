import Foundation
import HQKit

extension AgentCommands {
    static let context: [AgentCommand] = [
        AgentCommand(name: "ctx", summary: "Show this session's role, the session that started it, its tasks, every session it started and theirs, closed ones too, with their role, state and task, "
                        + "what is doing in its project, recent files and artifacts, and the other open sessions.",
                     params: [.init(name: "session", help: "a session id (default: the Claude session running the command)"),
                              .init(name: "all", kind: .boolean, help: "the tasks doing in every project, not only this session's")],
                     example: "hq ctx",
                     output: "{text, session, startedBy: session, team: [session with depth], tasks: [task], overview: [task], elsewhere, files: [file], artifacts: [artifact], sessions: [session]}",
                     readOnly: true) { args, model in try contextCommand(args, model) },
        AgentCommand(name: "ls", summary: "List sessions, tasks, prs, files, artifacts, projects, reminders or roles. A list that is cut says so on its last line.",
                     params: [.init(name: "kind", positional: true, values: listKinds, help: "sessions (default), tasks, prs (what the page lists under Active, group by group: Replies, Review, Fix, Merge, Waiting for review, Drafts, each PR once, a stacked one that needs you in its own group; --all: Waiting on others and Dismissed too), files, artifacts, projects, reminders (--all: done ones too) or roles"),
                              .init(name: "here", kind: .boolean, onlyWith: ["sessions"], help: "sessions: only the ones in this repository (or this folder)"),
                              .init(name: "tree", kind: .boolean, onlyWith: ["sessions"], help: "sessions: the top-level ones, each with the sessions it started under it, indented; with --all, closed ones in their teams"),
                              .init(name: "backlog", kind: .boolean, onlyWith: ["tasks"], help: "tasks: backlog ones too, as the page's Backlog toggle shows them"),
                              .init(name: "search", onlyWith: ["tasks", "files", "artifacts"], help: "tasks: only those whose title, key, project or #tags have every word, whatever their status; files and artifacts: those whose title, project or #tags have every word"),
                              .init(name: "archived", kind: .boolean, onlyWith: ["tasks"], help: "tasks: the Archive's stories, the newest archived first; with --search, those with every word in them or in a task under them"),
                              .init(name: "parent", onlyWith: ["tasks"], help: "tasks: T-12's subtasks, the whole tree under it"),
                              .init(name: "project", onlyWith: ["tasks"], help: "tasks: only this project"),
                              .init(name: "tag", onlyWith: ["tasks"], help: "tasks: only with this tag"),
                              .init(name: "all", kind: .boolean, onlyWith: ["sessions", "tasks", "prs", "reminders"], help: "sessions: closed ones too; tasks: every status, backlog and done too; prs: as under All, and merged and closed ones; reminders: done ones too"),
                              .init(name: "limit", kind: .integer, help: "at most this many (default 50; tasks with --project, --parent or --search, files and artifacts with --search: all)"),
                              .init(name: "offset", kind: .integer, help: "skip this many, for the next page")],
                     example: "hq ls tasks --parent T-12",
                     output: "{<kind>: [item], total, nextOffset (when cut)}; an item: a task, an archived story {id, title, status, project, tags, flow, archived, tasks, found}, a session and its depth (--tree), a pr, a file, an artifact, a project, a reminder or a role",
                     readOnly: true) { args, model in try listCommand(args, model) },
    ]

    /// The repository a folder is in (the nearest folder up with a .git), else the folder itself.
    static func repository(of path: String) -> String {
        var url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        let start = url.path
        while url.path != "/" {
            if FileManager.default.fileExists(atPath: url.appending(path: ".git").path) { return url.path }
            url.deleteLastPathComponent()
        }
        return start
    }

    static func contextCommand(_ args: Args, _ model: AppModel) throws -> AgentResult {
        let session: SessionItem
        if let ref = args.string("session") {
            session = try AgentCommands.session(ref, model, for: "--session")
        } else {
            guard let caller = args.caller(model) else { throw AgentError.notFound("no session here. Run it inside a Claude session, or pass --session <id>") }
            session = caller
        }
        let key = model.projectLookup.session(session)
        if !model.settings.projectFilter.shows(key) {
            AgentRouter.warn("this session's project, \(model.projectName(ofKey: key)), is hidden in HQ: the user sees neither its card nor its pings until they show it")
        }
        let mine = model.tasks(of: session.id)
        let doing = model.taskTree.outline().compactMap { model.task($0) }
            .filter { $0.status == .doing && !mine.contains($0) }
        // This session's projects first: its tasks', else the ones whose folder it runs in. The rest only counted.
        let projects = model.projects(of: session, tasks: mine)
        let every = try args.bool("all") == true
        let overview = every ? doing : doing.filter { model.project(ofTask: $0.id).map { projects.contains($0) } ?? false }
        let elsewhere = doing.count - overview.count
        let mineIDs = Set(mine.map(\.id))
        let files = model.files.filter { file in file.sessions.contains(session.id) || file.tasks.contains(where: mineIDs.contains) }
            .sorted { $0.modified > $1.modified }
        let artifacts = model.artifacts.filter { $0.session == session.id }.sorted { $0.published > $1.published }
        let team = teamContext(session, model)
        let teamIDs = Set(model.team(of: session.id).map(\.session.id) + [model.parentSession(of: session.id)?.id].compactMap { $0 })
        let others = model.sessions.filter { $0.id != session.id && $0.closedAt == nil && !teamIDs.contains($0.id) }
        let role = model.role(named: session.role)
        var text = ["This session: \(session.name)" + (role.map { " · \($0.name), its text arrives at start, resume and compact (hq role show \($0.name))" } ?? "")]
        text += team.started
        text.append(mine.isEmpty ? "Works on: no task yet (hq task link T-n, or the user drops one on its card)" : "Works on:")
        // Open tasks in full; done ones only counted, the latest few named, so a long session's list stays short.
        let open = mine.filter { $0.status != .done }
        let done = mine.filter { $0.status == .done }.sorted { $0.modified > $1.modified }
        text += open.map { "  \($0.key) [\($0.status.rawValue)] \($0.title)\(model.flowText($0.id).map { " · " + $0 } ?? "")" }
        if !done.isEmpty {
            text.append("  \(done.count) done" + (done.count > 3 ? ", latest " : ": ") + done.prefix(3).map(\.key).joined(separator: ", "))
        }
        text += team.team
        let shown = every ? 40 : 15
        if !overview.isEmpty {
            text.append(every || projects.isEmpty ? "Doing:" : "Doing in \(projects.sorted().joined(separator: ", ")):")
            text += overview.prefix(shown).map { "  \($0.key) [\($0.status.rawValue)] \($0.title)\(model.flowText($0.id).map { " · " + $0 } ?? "")" }
            if overview.count > shown { text.append("  and \(overview.count - shown) more") }
        }
        if elsewhere > 0 {
            text.append("\(overview.isEmpty ? "" : "And ")\(elsewhere) doing in \(projects.isEmpty ? "the overview" : "other projects") (hq ctx --all)")
        }
        if !files.isEmpty {
            text.append("Recent files:")
            text += files.prefix(10).map { "  \($0.name)" }
        }
        if !artifacts.isEmpty {
            text.append("Artifacts:")
            text += artifacts.prefix(10).map { "  \($0.title) \($0.id.absoluteString)" }
        }
        if !others.isEmpty {
            text.append("Other open sessions:")
            text += others.prefix(12).map { "  \($0.name) (\($0.status.title.lowercased()))" }
        }
        var json: JSONObject = ["text": text.joined(separator: "\n"), "session": session.agentJSON(model),
                                "tasks": mine.map { $0.agentJSON(model) }, "overview": overview.prefix(shown).map { $0.agentJSON(model) }, "elsewhere": elsewhere,
                                "files": files.prefix(10).map(\.agentJSON), "artifacts": artifacts.prefix(10).map(\.agentJSON),
                                "sessions": others.map { $0.agentJSON(model) }]
        json.merge(team.json) { _, new in new }
        return AgentResult(said: json)
    }

    /// What `hq ls` lists.
    static let listKinds = ["sessions", "tasks", "prs", "files", "artifacts", "projects", "reminders", "roles"]

    static func listCommand(_ args: Args, _ model: AppModel) throws -> AgentResult {
        let kind = args.string("kind") ?? "sessions"
        guard listKinds.contains(kind) else {
            let hint = kind == "folders" ? " (a project has the folder: hq ls projects)" : ""
            throw AgentError.usage("no kind \"\(kind)\". Kinds: \(listKinds.joined(separator: ", "))\(hint)")
        }
        // Each filter applies to some kinds only: given to another, it's a mistake, not a no-op.
        for param in all.first(where: { $0.name == "ls" })?.params ?? []
        where !param.onlyWith.isEmpty && args.values[param.name] != nil && !param.onlyWith.contains(kind) {
            throw AgentError.usage("--\(param.name) is for \(param.onlyWith.joined(separator: ", ")), not \(kind)")
        }
        let all = try args.bool("all") ?? false
        var narrowed = false
        let words = (args.string("search") ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        let items: [JSONObject]
        switch kind {
        case "sessions":
            // As a tree: each top-level session, then its team, depth first.
            let tree = try args.bool("tree") == true
            var rows = tree ? treeRows(model, all: all) : (all ? model.sessions.sorted { $0.order < $1.order } : model.gridSessions).map { (session: $0, depth: 0) }
            if try args.bool("here") == true {
                let root = repository(of: args.string(cwdArg) ?? FileManager.default.currentDirectoryPath)
                rows = rows.filter { session, _ in
                    let cwd = (session.cwd as NSString).expandingTildeInPath
                    return cwd == root || cwd.hasPrefix(root + "/")
                }
            }
            let caller = args.string(sessionArg)
            items = rows.map { session, depth in
                var json = session.agentJSON(model)
                if session.id == caller { json["thisSession"] = true }
                if tree { json["depth"] = depth }
                return json
            }
        case "tasks":
            // As the page shows them at rest: todo and doing; --backlog adds the backlog, --all every status; --archived the
            // Archive (T-471).
            if try args.bool("archived") == true {
                items = archivedList(args, model)
                narrowed = args.string("search") != nil
                break
            }
            let tree = model.taskTree
            let backlog = try args.bool("backlog") ?? false
            var ids: [Int] = tree.outline()
            if let ref = args.string("parent") {
                let parent = try task(ref, model)
                ids = Array(tree.subtree(of: parent.id).dropFirst())
            }
            narrowed = !words.isEmpty || args.string("parent") != nil || args.string("project") != nil
            items = ids.compactMap { model.task($0) }.filter { task in
                (all || !words.isEmpty || task.status.isOpen || (backlog && task.status == .backlog))
                    && Self.matches(words, task.searchText)
                    && (args.string("project").map { $0.caseInsensitiveCompare(model.project(ofTask: task.id) ?? "") == .orderedSame } ?? true)
                    && (args.string("tag").map { tag in task.tags.contains(tag.replacingOccurrences(of: "#", with: "")) } ?? true)
            }.map { $0.agentJSON(model) }
        case "prs":
            // What the page lists under Active, the search aside (--all: under All), group by group in the page's order;
            // then the other linked ones.
            let grouped = AppModel.prListed(model.prInbox(searched: false), under: all ? .all : .active)
            let reminded = model.inLater
            let inboxed = Set((model.allReviewRequests.filter { !reminded.contains($0.url) } + model.allOwnPullRequests + model.prReplies).map(\.url))
            let others = (model.github?.items ?? []).filter { !inboxed.contains($0.url) && (all || $0.state == .open || $0.state == .draft) }
            @MainActor func json(_ item: GitHubItem, group: PRGroupKind?) -> JSONObject {
                var json = item.agentJSON
                json["group"] = group?.rawValue
                if group != nil { json["status"] = model.reviewText(item) }
                let new = model.newActivity(item).count
                if new > 0 { json["new"] = new }
                return json
            }
            items = grouped.map { json($0.item, group: $0.group) } + others.map { json($0, group: nil) }
        case "files":
            narrowed = !words.isEmpty
            items = model.files.filter { Self.matches(words, $0.searchText) }.sorted { $0.modified > $1.modified }.map(\.agentJSON)
        case "artifacts":
            narrowed = !words.isEmpty
            items = model.artifacts.filter { Self.matches(words, $0.searchText) }.sorted { $0.published > $1.published }.map(\.agentJSON)
        case "projects":
            items = model.projectsListJSON
        case "reminders":
            items = model.notices.filter { $0.kind == .reminder && (all || $0.readAt == nil) }
                .sorted { ($0.dueAt ?? $0.at) < ($1.dueAt ?? $1.at) }
                .map { model.noticeJSON($0) }
        case "roles":
            items = model.roles.map { $0.agentJSON(model) }
        default:
            throw AgentError.usage("no kind \"\(kind)\"")
        }
        let limit = try args.int("limit", default: narrowed ? Int.max : 50)
        let offset = try args.int("offset", default: 0)
        let line: @MainActor (JSONObject) -> String = switch kind {
        case "sessions": AgentText.session
        case "tasks": AgentText.task
        case "prs": AgentText.pullRequest
        case "files": AgentText.file
        case "artifacts": AgentText.artifact
        case "reminders": AgentText.notice
        case "roles": { AgentText.role($0) }
        default: AgentText.fields
        }
        return .list(kind, Array(items.dropFirst(offset).prefix(limit)), total: items.count, offset: offset, line: line)
    }

    /// `--search`: every word somewhere in the text, case and accents aside.
    static func matches(_ words: [String], _ text: String) -> Bool {
        words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
