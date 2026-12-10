import Foundation
import HQKit

/// One lookup per kind of reference a command takes, each with one refusal: a task, a session, the caller, and whether
/// the caller may change what it names.
extension Args {
    /// The task `name` names (`task`, `parent`, `before`…); an archived one says how to bring it back.
    func task(_ model: AppModel, _ name: String = "task") throws -> TaskItem {
        try AgentCommands.task(required(name), model)
    }

    /// The Claude session running the command, when HQ knows it; from a terminal, nil.
    func caller(_ model: AppModel) -> SessionItem? { model.session(string(AgentCommands.sessionArg)) }

    /// `task edit`'s and `file write`'s partial-edit flags.
    func partialEdit() throws -> PartialEdit.Request {
        try PartialEdit.Request(body: string("body"), section: string("section"), replace: string("replace"), with: string("with"),
                                clear: bool("clear") == true, append: bool("append") == true)
    }
}

extension AgentCommands {
    /// A live task by its key; an archived one says so, with the way back.
    static func task(_ ref: String, _ model: AppModel) throws -> TaskItem {
        if let task = model.task(TaskItem.key(ref)) { return task }
        if let id = TaskItem.key(ref), ArchiveStore.shared.isArchived(id) {
            throw AgentError.invalid("T-\(id) is archived: hq task unarchive T-\(id) first")
        }
        throw AgentError.notFound("no task \(ref). Run `hq ls tasks`")
    }

    /// A session by its id or the start of it, 6 characters or more: what a link or a list names.
    static func session(id ref: String, _ model: AppModel) -> SessionItem? {
        let ref = ref.trimmingCharacters(in: .whitespaces)
        return model.session(ref) ?? (ref.count >= 6 ? model.session(prefix: ref) : nil)
    }

    /// A session by its id, the start of it, or its name. The id of a conversation /clear ended names the session going on
    /// after it, unless `followingClear` is false. Not found: the refusal lists the open ones.
    static func session(_ raw: String, _ model: AppModel, for option: String, followingClear: Bool = true) throws -> SessionItem {
        let ref = raw.trimmingCharacters(in: .whitespaces)
        if let found = session(id: ref, model) {
            guard followingClear, let live = model.continuing(found.id) else { return found }
            AgentRouter.warn("\(found.id.prefix(8)) was cleared: “\(live.name)” goes on as \(live.id.prefix(8)), which this acts on")
            return live
        }
        let named = model.sessions.filter { $0.name.caseInsensitiveCompare(ref) == .orderedSame }
        let open = named.filter { $0.closedAt == nil }
        if open.count == 1 { return open[0] }
        if open.isEmpty, named.count == 1 { return named[0] }
        let recent = model.gridSessions.sorted { model.lastActivity($0) > model.lastActivity($1) }
        let some = recent.prefix(10).map { "\($0.id.prefix(8)) \($0.name)" }
        let more = recent.count > some.count ? ", and \(recent.count - some.count) more" : ""
        let which = named.count > 1 ? "\(named.count) sessions are named \(ref): give its id" : "no session \(ref)"
        throw AgentError.notFound("\(option): \(which). Open sessions: " + (some.isEmpty ? "none" : some.joined(separator: "; ") + more) + " (hq ls sessions --tree)")
    }

    /// The task a command changes. Any session may change any task; one it isn't on gets a note (T-1169).
    static func changedTask(_ args: Args, _ model: AppModel, _ name: String = "task", undo: Bool = true) throws -> TaskItem {
        let task = try args.task(model, name)
        noteNotOn(task, args, model, undo: undo)
        return task
    }

    /// Once the command ran, a note when the session still isn't on the task or a task above it, nor a leader up its team on
    /// the task: a first `move doing` puts it there, so it gets none. From a terminal, or a session HQ doesn't know, none.
    static func noteNotOn(_ task: TaskItem, _ args: Args, _ model: AppModel, undo: Bool = true) {
        guard let session = args.caller(model)?.id, !on(task.id, session, model) else { return }
        AgentRouter.afterward {
            guard !on(task.id, session, model) else { return }
            AgentRouter.warn(notOn(task.key, task.sessions, besides: session, model, undo: undo && model.task(task.id) != nil))
        }
    }

    /// What a session reads after changing a task it isn't on: who works on it, and what to do.
    static func notOn(_ key: String, _ sessions: [String], besides caller: String, _ model: AppModel, undo: Bool) -> String {
        let who = sessions.compactMap { model.session($0) }.filter { $0.closedAt == nil && $0.id != caller }
        let back = undo ? "; else hq task undo \(key) --yes puts it back" : ""
        guard !who.isEmpty else { return "\(key) isn't this session's task, and no session works on it. Meant it: hq task move \(key) doing takes it\(back)" }
        return "\(key) isn't this session's task: \(named(who)) work\(who.count == 1 ? "s" : "") on it. "
            + "Meant it: tell \(who.count == 1 ? "that session" : "them") or your leader\(back)"
    }

    /// `“Registry retry” (ab12cd34)`, each session so, joined.
    static func named(_ sessions: [SessionItem]) -> String {
        sessions.map { "“\($0.name)” (\($0.id.prefix(8)))" }.joined(separator: ", ")
    }

    /// The session is on the task or on a task above it, or its leader, or one up its team, is on the task.
    private static func on(_ id: Int, _ session: String, _ model: AppModel) -> Bool {
        let leaders = model.sessionTree.ancestors(of: session)
        if model.task(id)?.sessions.contains(where: leaders.contains) == true { return true }
        return ([id] + model.taskTree.ancestors(of: id)).contains { model.task($0)?.sessions.contains(session) == true }
    }
}
