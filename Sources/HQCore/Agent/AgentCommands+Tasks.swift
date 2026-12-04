import Foundation
import HQKit

extension AgentCommands {
    static let tasks: [AgentCommand] = [
        AgentCommand(name: "task show", summary: "Show tasks: the tasks each is part of, its reminders, its description, the tree under it and what's linked to it.",
                     params: [.init(name: "task", required: true, positional: true, list: true, help: "T-12, or several: T-12 T-13"),
                              .init(name: "deep", kind: .boolean, help: "each open subtask's description under its line"),
                              .init(name: "brief", kind: .boolean, help: "no description: its line, the tree and the links"),
                              .init(name: "body", kind: .boolean, help: "the description only")],
                     example: "hq task show T-12 --deep",
                     output: "{id, title, status, project, parent, tags, links, state, flow, body, parents: [{id, status, title}], reminders: [notification], subtasks: [{id, status, title, depth, parent, flow, progress, body (--deep)}], progress, ready, blockedTasks: [{id, why}], linked: [{kind, title, id | name | url, state}]}; several tasks: {shown: [that]}",
                     readOnly: true) { args, model in try showCommand(args, model) },
        AgentCommand(name: "task block", summary: "Mark a task Blocked: you or the user can't do it now. The reason is optional; it holds until task unblock.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12"),
                              .init(name: "reason", positional: true, help: "why, in a few words: who or what it waits for (optional)"), notMine],
                     example: "hq task block T-12 \"Waiting on the CPU / RAM / disk decision\"", output: taskOutput) { args, model in
            let task = try ownTask(args, model)
            guard task.status != .done else { throw AgentError.invalid("\(task.key) is done: a done task can't be blocked") }
            model.block(task.id, reason: args.string("reason"))
            return model.task(task.id)?.agentJSON(model) ?? [:]
        },
        AgentCommand(name: "task unblock", summary: "Clear a task's Blocked. Links to the tasks it's blocked by stay: task unlink --blocked-by removes one.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12"), notMine],
                     example: "hq task unblock T-12", output: taskOutput) { args, model in
            let task = try ownTask(args, model)
            model.unblock(task.id)
            return model.task(task.id)?.agentJSON(model) ?? [:]
        },
        AgentCommand(name: "task add", summary: "Create a task, first in the list; in the backlog with --status backlog, only when the user asks for the Backlog or later; "
                        + "under a task with --parent, its last subtask, in its project. Its line starts with its key; -q prints the key alone.",
                     params: [.init(name: "title", required: true, positional: true, help: "what to do, short; #words set a status or a project they name, else become tags; a title starting with -- goes after a bare --"),
                              .init(name: "project", help: "the project it belongs to (default: the parent's, for a subtask)"),
                              .init(name: "tag", list: true, help: "tags, comma separated"),
                              .init(name: "parent", help: "T-12: a subtask of that task"),
                              .init(name: "status", help: "todo (default), doing, done, or backlog: only when the user says Backlog or later"),
                              .init(name: "link", list: true, help: "what to link to it, comma separated: a PR or issue URL, any web page, T-34, a file, an artifact URL"),
                              .init(name: "body", help: "the description in markdown; - reads stdin"), notMine],
                     example: "hq task add \"Dedup layers on push\" --project Registry --link https://github.com/acme/registry/pull/418 -q",
                     output: taskOutput) { args, model in try addCommand(args, model) },
        AgentCommand(name: "task archive", summary: "Archive a top-level task with every task under it, as Archive (⌃⌘A) does in HQ: out of the list and out of what HQ reads; "
                        + "hq task unarchive brings it back. Only when the user asks.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12, a top-level task"), notMine],
                     example: "hq task archive T-12", output: "{id, title, status, project, tags, archived, note}") { args, model in try archiveCommand(args, model) },
        AgentCommand(name: "task unarchive", summary: "Bring an archived story back, with its tasks, first in the list, as Unarchive does in HQ.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12, an archived story"), notMine],
                     example: "hq task unarchive T-12", output: "{id, title, status, project, tags, note}") { args, model in try unarchiveCommand(args, model) },
        AgentCommand(name: "task move", summary: "Set a task's status: backlog, todo, doing or done, at any level; a status alone moves nothing in the list. "
                        + "--before, --after, --first or --last places it in the outline instead or as well, as a drag does (hq task undo puts it back). "
                        + "When the user must check something, keep it doing and tell them with hq ping.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12"),
                              .init(name: "status", positional: true, values: TaskStatus.allCases.map(\.rawValue), help: "todo, doing (also takes the backlog tasks above it to todo), done, or backlog (later: hidden until the user shows the backlog)"),
                              .init(name: "before", help: "T-34: just above it, in its list (under its parent)"),
                              .init(name: "after", help: "T-34: just below it, in its list (under its parent)"),
                              .init(name: "first", kind: .boolean, help: "first in its own list"),
                              .init(name: "last", kind: .boolean, help: "last in its own list"),
                              notMine],
                     example: "hq task move T-12 --after T-34", output: taskOutput) { args, model in try moveCommand(args, model) },
        AgentCommand(name: "task edit", summary: "Change a task's title, description, project, tags or parent. Everything else stays. "
                        + "--section and --replace change one part of the description; --body alone replaces it all, and is refused when it changed since this session read it.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12"),
                              .init(name: "title", help: "the new title"),
                              .init(name: "body", help: "the new description in markdown, or with --section that section's; - reads stdin"),
                              .init(name: "section", help: "Status: replace the text under that heading (added at the end when there's none) with --body"),
                              .init(name: "replace", help: "an exact text of the description, found once, to change"),
                              .init(name: "with", help: "what --replace becomes (empty removes it)"),
                              .init(name: "clear", kind: .boolean, help: "with --section: take that section out, its heading too; alone: empty the description"),
                              .init(name: "force", kind: .boolean, help: "--body writes over a description that changed since this session read it"),
                              .init(name: "project", help: "the project; empty clears it"),
                              .init(name: "add-tag", list: true, help: "tags to add, comma separated"),
                              .init(name: "remove-tag", list: true, help: "tags to remove, comma separated"),
                              .init(name: "parent", help: "T-34: its last subtask, in its list; none: top level, in the list it's in"),
                              notMine],
                     example: "hq task edit T-12 --section Status --body -", output: taskOutput + "; note: what changed") { args, model in try editCommand(args, model) },
        AgentCommand(name: "task tick", summary: "Tick one checklist item of a task's description, found by the start of its text; --untick clears it. Prints how many are ticked.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12"),
                              .init(name: "item", required: true, positional: true, help: "the start of the item's text, enough to name one"),
                              .init(name: "untick", kind: .boolean, help: "clear its box instead"), notMine],
                     example: "hq task tick T-12 \"At most 3 attempts\"", output: taskOutput + "; ticked: the item, done, total, text") { args, model in try tickCommand(args, model) },
        AgentCommand(name: "task delete", summary: "Delete a task and its subtasks, as Delete does in HQ: their notes go to the Trash. A note that won't go fails it, and nothing is deleted.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12"), notMine],
                     example: "hq task delete T-12 --yes", output: "{deleted: [keys]}, or without --yes {wouldDelete: [keys]}", destructive: true) { args, model in
            let task = try ownTask(args, model)
            let keys = model.taskTree.subtree(of: task.id).compactMap { model.task($0)?.key }
            let named = keys.joined(separator: ", ")
            guard args.confirmed else { return ["wouldDelete": keys, "text": "Would delete \(named). Again with --yes to delete."] }
            if let stayed = model.deleteTasks([task.id], tell: false) {
                throw AgentError.failed("Didn't delete \(named): \(stayed.path) couldn't go to the Trash: \(stayed.reason) \(keys.count == 1 ? "The task stays" : "They all stay") in HQ.")
            }
            return ["deleted": keys, "text": "Deleted \(named): \(keys.count == 1 ? "its note is" : "their notes are") in the Trash."]
        },
        AgentCommand(name: "task history", summary: "What sessions changed in a task through hq in the last 7 days, the latest first. task undo reverts the latest.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12")],
                     example: "hq task history T-12", output: "{edits: [{at, command, by, session, changes, tasks}], text}", readOnly: true) { args, model in
            let ref = try args.required("task")
            guard let id = TaskItem.key(ref) else { throw AgentError.usage("\(ref) isn't a task key: T-12") }
            let edits = TaskEditLog.shared.edits(of: id).reversed()
            let items: [JSONObject] = edits.map { edit in
                let change = edit.changes.first { $0.id == id }
                var item: JSONObject = ["at": JSON.date(edit.at), "command": edit.command, "by": model.editor(edit),
                                        "changes": TaskEdit.fields(change?.before, change?.after), "tasks": edit.changes.map { "T-\($0.id)" }]
                if let session = edit.session { item["session"] = session }
                return item
            }
            let lines = edits.map { edit in
                let change = edit.changes.first { $0.id == id }
                let others = edit.changes.count - 1
                return "\(edit.at.formatted(date: .abbreviated, time: .shortened)) · \(model.editor(edit)) · \(edit.command): "
                    + TaskEdit.fields(change?.before, change?.after).joined(separator: ", ")
                    + (others > 0 ? " (and \(others) other task\(others == 1 ? "" : "s"))" : "")
            }
            return ["edits": items, "text": lines.isEmpty ? "No change to T-\(id) through hq in the last 7 days." : lines.joined(separator: "\n")]
        },
        AgentCommand(name: "task undo", summary: "Undo the latest change hq made to a task: every task that command changed goes back as it was. Tasks it created or deleted stay so.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12")],
                     example: "hq task undo T-12 --yes", output: "{reverted: [keys]}, or without --yes {wouldRevert: [keys]}", destructive: true) { args, model in
            let ref = try args.required("task")
            guard let id = TaskItem.key(ref) else { throw AgentError.usage("\(ref) isn't a task key: T-12") }
            guard let edit = TaskEditLog.shared.edits(of: id).last else {
                throw AgentError.notFound("no change to T-\(id) through hq in the last 7 days")
            }
            let reverted = edit.changes.filter { $0.before != nil && $0.after != nil }
            let moved = reverted.filter { change in model.task(change.id).map { !$0.sameNote(as: change.after!) } ?? true }
            guard moved.isEmpty else {
                let keys = moved.map { "T-\($0.id)" }.joined(separator: ", ")
                throw AgentError.invalid("\(keys) changed again since \(edit.command) by \(model.editor(edit)): put \(moved.count == 1 ? "it" : "them") back by hand (`hq task history`)")
            }
            var lines = reverted.map { "T-\($0.id): " + TaskEdit.fields($0.after, $0.before).joined(separator: ", ") }
            let created = edit.changes.filter { $0.before == nil }.map { "T-\($0.id)" }
            let deleted = edit.changes.filter { $0.after == nil }.map { "T-\($0.id)" }
            if !created.isEmpty { lines.append("Kept: \(created.joined(separator: ", ")), created by it (`hq task delete` removes a task)") }
            if !deleted.isEmpty { lines.append("Still deleted: \(deleted.joined(separator: ", ")), their notes are in the Trash") }
            let what = "\(edit.command) by \(model.editor(edit)), \(edit.at.formatted(date: .abbreviated, time: .shortened))"
            let keys = reverted.map { "T-\($0.id)" }
            guard args.confirmed else {
                return ["wouldRevert": keys, "text": "Would undo \(what):\n" + lines.joined(separator: "\n") + "\nAgain with --yes to undo."]
            }
            model.revert(edit)
            return ["reverted": keys, "text": "Undid \(what):\n" + lines.joined(separator: "\n")]
        },
        AgentCommand(name: "task link", summary: "Link a task to a PR or issue URL, any web page, another task, a session, a file or an artifact: it shows on the task's card. "
                        + "A claude.ai artifact HQ doesn't know yet is recorded as one. "
                        + "--blocked-by T-34: it can't go on until T-34 is done. --after T-34: it comes after T-34, the order you mean; nothing moves.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12"),
                              .init(name: "item", positional: true, help: "a URL, T-34, a session id, or a file name"),
                              .init(name: "blocked-by", help: "T-34: blocked until T-34 is done"),
                              .init(name: "after", help: "T-34: comes after T-34"), notMine],
                     example: "hq task link T-12 --blocked-by T-34", output: taskOutput) { args, model in
            let task = try ownTask(args, model)
            if let (link, other) = try flowLink(args, model) {
                if let refusal = model.addLink(task.id, link, other) { throw AgentError.invalid(refusalText(refusal, task.key, link, "T-\(other)")) }
            } else {
                try linkItem(try args.required("item"), to: task.id, model)
            }
            return model.task(task.id)?.agentJSON(model) ?? [:]
        },
        AgentCommand(name: "task unlink", summary: "Unlink what task link linked: a PR or issue URL, a task, a session, a file or an artifact; or --blocked-by T-34, --after T-34.",
                     params: [.init(name: "task", required: true, positional: true, help: "T-12"),
                              .init(name: "item", positional: true, help: "a URL, T-34, a session id, or a file name"),
                              .init(name: "blocked-by", help: "T-34: no longer blocked by T-34"),
                              .init(name: "after", help: "T-34: no longer after T-34"), notMine],
                     example: "hq task unlink T-12 T-34", output: taskOutput) { args, model in
            let task = try ownTask(args, model)
            if let (link, other) = try flowLink(args, model) {
                guard (link == .blockedBy ? task.blockedBy : task.after).contains(other) else {
                    throw AgentError.notFound("\(task.key) isn't \(link == .blockedBy ? "blocked by" : "after") T-\(other). `hq task show \(task.key)` shows its links")
                }
                model.removeLink(task.id, link, other)
                return model.task(task.id)?.agentJSON(model) ?? [:]
            }
            let ref = try args.required("item")
            let route = try item(ref, model)
            guard model.isLinked(route, to: task.id) else { throw AgentError.notFound("\(task.key) doesn't link \(ref). `hq task show \(task.key)` lists its links") }
            model.unlink(route, from: task.id)
            return model.task(task.id)?.agentJSON(model) ?? [:]
        },
    ]

    /// What each session last read of each description, as a digest: `task edit --body` refuses to write over a newer one.
    private static var reads: [String: [Int: Int]] = [:]

    /// A description's digest, blind to trailing spaces and blank lines the vault may add or drop.
    private static func digest(_ body: String) -> Int {
        body.replacing(/[ \t]+\n/, with: "\n").trimmingCharacters(in: .whitespacesAndNewlines).hashValue
    }

    /// The session has read this description.
    private static func noteRead(_ body: String, of id: Int, _ args: Args) {
        guard let session = args.string(sessionArg) else { return }
        reads[session, default: [:]][id] = digest(body)
    }

    /// The session wrote a description: it knows the new one when it wrote all of it, or when it had read the old one.
    private static func wrote(_ new: String, over old: String, of id: Int, whole: Bool, _ args: Args) {
        guard let session = args.string(sessionArg), whole || reads[session]?[id] == digest(old) else { return }
        reads[session, default: [:]][id] = digest(new)
    }

    /// The description `task edit` writes, or nil; all of it is refused when it changed since this session read it.
    private static func newBody(of task: TaskItem, _ args: Args, _ model: AppModel) throws -> String? {
        let body = args.string("body"), section = args.string("section"), old = args.string("replace")
        guard section == nil || old == nil else { throw AgentError.usage("--section or --replace: one at a time") }
        let clear = try args.bool("clear") == true
        if clear {
            guard body == nil, old == nil else { throw AgentError.usage("--clear empties: leave out --body and --replace") }
            if let section { return try PartialEdit.removing(section, from: task.body, what: "\(task.key)'s description") }
        }
        if let section {
            guard let body else { throw AgentError.usage("--section \(section) needs --body: the section's new text (- reads stdin)") }
            return try PartialEdit.section(section, in: task.body, with: body).trimmingCharacters(in: .newlines)
        }
        if let old {
            guard body == nil else { throw AgentError.usage("--replace changes one text and --body all of it: one at a time") }
            guard let new = args.string("with") else { throw AgentError.usage("--replace needs --with: what it becomes (\"\" removes it)") }
            return try PartialEdit.replace(old, with: new, in: task.body, what: "\(task.key)'s description").trimmingCharacters(in: .newlines)
        }
        guard args.string("with") == nil else { throw AgentError.usage("--with goes with --replace \"the text to change\"") }
        guard let body = clear ? "" : body else { return nil }
        let new = body.trimmingCharacters(in: .newlines)
        guard clear || !new.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw AgentError.usage("--body is empty: give the description (- reads stdin), or empty it on purpose with --clear")
        }
        if digest(new) != digest(task.body), try args.bool("force") != true, let session = args.string(sessionArg),
           let seen = reads[session]?[task.id], seen != digest(task.body) {
            throw AgentError.stale("\(task.key)'s description changed since this session read it: the user or another session edited it. "
                + "Read it again (hq task show \(task.key) --body) and make your change on that text, or change one part with --section or --replace. "
                + "--force writes over it")
        }
        return new
    }

    /// One task as `task show` gives it, in the view asked for. A description shown counts as read.
    private static func show(_ task: TaskItem, view: String?, _ args: Args, _ model: AppModel) -> JSONObject {
        if view == "body" {
            noteRead(task.body, of: task.id, args)
            return ["id": task.key, "title": task.title, "status": task.status.rawValue, "body": task.body, "view": "body"]
        }
        let tree = model.taskTree
        let flow = model.taskFlow
        var json = task.agentJSON(model)
        if view != "brief" {
            json["body"] = task.body
            noteRead(task.body, of: task.id, args)
        }
        if let view { json["view"] = view }
        json["parents"] = tree.ancestors(of: task.id).compactMap { model.task($0) }.map(\.briefJSON)
        // The reminders that link it, the one due first first.
        let key = ModalRoute.task(task.id).selectionKey
        let reminders = model.notices.filter { $0.kind == .reminder && $0.readAt == nil && $0.links.contains(key) }
            .sorted { ($0.dueAt ?? $0.at) < ($1.dueAt ?? $1.at) }
        if !reminders.isEmpty { json["reminders"] = reminders.map { model.noticeJSON($0) } }
        // The whole tree under it, in the outline's order, with what holds each task.
        let depth = tree.depth(of: task.id)
        let subtree = tree.subtree(of: task.id).dropFirst().compactMap { model.task($0) }
        json["subtasks"] = subtree.map { sub -> JSONObject in
            var line = sub.briefJSON
            line["depth"] = tree.depth(of: sub.id) - depth
            if let parent = sub.parent { line["parent"] = "T-\(parent)" }
            if let text = model.flowText(sub.id, ready: true) { line["flow"] = text }
            if !tree.children(of: sub.id).isEmpty { line["progress"] = model.progressText(flow.tally(of: sub.id), short: true) }
            if view == "deep", sub.status != .done, !sub.body.isEmpty {
                line["body"] = sub.body
                noteRead(sub.body, of: sub.id, args)
            }
            return line
        }
        if !subtree.isEmpty {
            let tally = flow.tally(of: task.id)
            json["progress"] = model.progressText(tally, short: false)
            let leaves = subtree.filter { tree.children(of: $0.id).isEmpty }
            json["ready"] = leaves.filter { flow.state($0.id) == .ready }.map(\.key)
            json["blockedTasks"] = leaves.filter { flow.state($0.id).isBlocked }.map { ["id": $0.key, "why": model.flowText($0.id) ?? "blocked"] }
        }
        json["linked"] = model.outputs(ofTask: task.id).map { model.linkJSON($0) }
        return json
    }

    static func showCommand(_ args: Args, _ model: AppModel) throws -> Any {
        let refs = try args.required("task").split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
        let (body, brief, deep) = (try args.bool("body") == true, try args.bool("brief") == true, try args.bool("deep") == true)
        let view: String? = body ? "body" : brief ? "brief" : deep ? "deep" : nil
        let shown = try refs.map { ref -> JSONObject in
            guard let task = model.task(TaskItem.key(ref)) else {
                // An archived task shows from the Archive, read only (T-471).
                if let id = TaskItem.key(ref), let archived = archivedShow(id, view: view) { return archived }
                throw missing(ref)
            }
            return show(task, view: view, args, model)
        }
        if shown.count == 1 { return shown[0] }
        return ["shown": shown] as JSONObject
    }

    static func addCommand(_ args: Args, _ model: AppModel) throws -> Any {
        let titled = TitleTags.split((try? args.required("title")) ?? "").tags.compactMap { word -> TaskStatus? in
            if case .status(let status) = model.titleWord(word) { status } else { nil }
        }.last
        let status = try args.string("status").map { raw in
            try refuseReview(raw, args)
            guard let status = TaskStatus(parsing: raw) else { throw AgentError.usage("no status \"\(raw)\". Statuses: backlog, todo, doing, done") }
            return status
        } ?? titled ?? .todo
        // Every link resolves before the task exists: a wrong one creates nothing.
        let routes = try args.string("link").map { try links($0, model) } ?? []
        let session = model.session(args.string(sessionArg))
        let tree = model.taskTree
        let placed: (TaskTree.Placement, changes: [Int: TaskTree.Placement])?
        var project = args.string("project")
        if let ref = args.string("parent") {
            guard let parent = model.task(TaskItem.key(ref)) else { throw missing(ref) }
            try own(parent, args, model)
            placed = tree.placeNew(in: .task(parent.id))
            // As in HQ: a subtask is written in the project in effect there.
            project = project ?? model.project(ofTask: parent.id)
        } else {
            placed = tree.placeNew(in: .top, at: 0)
        }
        guard let (placement, renumber) = placed,
              let task = model.addTask(title: try args.required("title"), placement: placement, status: status,
                                       project: project.flatMap { $0.isEmpty ? nil : $0 },
                                       tags: tags(args.string("tag")), body: args.string("body") ?? "", session: session?.id, renumber: renumber) else {
            throw AgentError.invalid("could not create the task. Check that the vault is reachable")
        }
        for route in routes { model.link(route, to: task.id) }
        noteRead(task.body, of: task.id, args)
        return model.task(task.id)?.agentJSON(model) ?? task.agentJSON(model)
    }

    static func moveCommand(_ args: Args, _ model: AppModel) throws -> Any {
        let raw = args.string("status")?.lowercased()
        try raw.map { try refuseReview($0, args) }
        let task = try ownTask(args, model)
        let status = try raw.map { raw in
            guard let status = TaskStatus(rawValue: raw) else { throw AgentError.usage("no status \"\(raw)\". Statuses: backlog, todo, doing, done") }
            return status
        }
        let place = try placement(of: task, args, model)
        guard status != nil || place != nil else {
            throw AgentError.usage("give a status (backlog, todo, doing, done) or a place (--before T-34, --after T-34, --first, --last). Example: \(args.example)")
        }
        if let place { model.drop([task.id], into: place.container, at: place.index) }
        if let status {
            // Doing takes the backlog tasks above it to todo; a status alone moves nothing in the list.
            model.setStatus(task.id, status)
            // The session works on it.
            if status == .doing { link(task.id, args, model) }
        }
        var result = model.task(task.id)?.agentJSON(model) ?? [:]
        // The parent in doing doesn't move its subtasks: say which still read todo.
        let todo = model.taskTree.subtree(of: task.id).dropFirst().compactMap { model.task($0) }.filter { $0.status == .todo }
        if status == .doing, let first = todo.first {
            result["next"] = "Still todo under \(task.key): " + todo.prefix(8).map { "\($0.key) \($0.title)" }.joined(separator: "; ")
                + (todo.count > 8 ? "; and \(todo.count - 8) more" : "")
                + ". Move each to doing as you start it: hq task move \(first.key) doing"
        }
        return result
    }

    /// `review`, a status HQ doesn't have: the session keeps the task doing and pings.
    private static func refuseReview(_ raw: String, _ args: Args) throws {
        guard raw.trimmingCharacters(in: .whitespaces).lowercased() == "review" else { return }
        throw AgentError.usage("there is no review status. Keep the task doing and tell the user what to check: "
                               + "hq ping \"PR #418 is ready to merge\" --task \(args.string("task") ?? args.string("parent") ?? "T-12")")
    }

    /// `--before`, `--after`, `--first`, `--last`: where `task move` drops the task. Beside another task, it goes into that task's list.
    private static func placement(of task: TaskItem, _ args: Args, _ model: AppModel) throws -> (container: TaskTree.Container, index: Int)? {
        let tree = model.taskTree
        let given = try ["before", "after"].filter { args.string($0) != nil } + ["first", "last"].filter { try args.bool($0) == true }
        guard given.count <= 1 else {
            throw AgentError.usage(given.map { "--\($0)" }.joined(separator: " and ") + " both place it: give one")
        }
        guard let name = given.first, let own = tree.container(of: task.id) else { return nil }
        switch name {
        case "first": return (own, 0)
        case "last": return (own, tree.children(of: own).count)
        default:
            let ref = try args.required(name)
            guard let other = model.task(TaskItem.key(ref)), let container = tree.container(of: other.id), let index = tree.index(of: other.id) else {
                throw missing(ref)
            }
            guard other.id != task.id else { throw AgentError.usage("\(task.key) can't go \(name) itself") }
            guard tree.canMove([task.id], to: container) else {
                throw AgentError.usage("\(other.key) is under \(task.key): it can't go into its own subtasks")
            }
            return (container, name == "before" ? index : index + 1)
        }
    }

    static func editCommand(_ args: Args, _ model: AppModel) throws -> Any {
        let task = try ownTask(args, model)
        let body = try newBody(of: task, args, model)
        if let ref = args.string("parent")?.trimmingCharacters(in: .whitespaces) {
            try moveUnder(task.id, ref, model)
        }
        let added = tags(args.string("add-tag"))
        let removed = Set(tags(args.string("remove-tag")))
        // As read before any change: --parent has moved it already.
        let before = task
        model.changeTask(task.id, "Edit Task") { task in
            if let body { task.body = body }
            if let project = args.string("project") { task.project = project.isEmpty ? nil : project }
            task.tags = task.tags.filter { !removed.contains($0) } + added.filter { !task.tags.contains($0) }
        }
        if let title = args.string("title"), !title.isEmpty { model.setTitle(task.id, title) }
        guard let after = model.task(task.id) else { return [:] }
        if let body { wrote(body, over: before.body, of: task.id, whole: args.string("section") == nil && args.string("replace") == nil, args) }
        var result = after.agentJSON(model)
        let changed = TaskEdit.fields(before, after)
        result["note"] = changed.isEmpty ? "Nothing changed: \(task.key) already reads so" : "Changed: " + changed.joined(separator: ", ")
        return result
    }

    static func tickCommand(_ args: Args, _ model: AppModel) throws -> Any {
        let task = try ownTask(args, model)
        let tick = try PartialEdit.tick(try args.required("item"), in: task.body, checked: try args.bool("untick") != true, what: task.key)
        if tick.changed {
            model.changeTask(task.id, "Edit Task") { $0.body = tick.source }
            wrote(tick.source, over: task.body, of: task.id, whole: false, args)
        }
        var result = model.task(task.id)?.agentJSON(model) ?? [:]
        let verb = try args.bool("untick") == true ? "cleared" : "ticked"
        result["ticked"] = ["item": tick.item, "done": tick.done, "total": tick.total] as JSONObject
        result["text"] = "\(task.key) \(tick.changed ? verb : "already \(verb)") “\(tick.item)”: \(tick.done) of \(tick.total) ticked"
        return result
    }
}
