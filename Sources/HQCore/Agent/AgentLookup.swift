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

    static let notMine = AgentCommand.Param(name: "not-mine", kind: .boolean, help: "a task this session isn't on, that the user named: changed this once")

    /// Whether the caller may change what it names: it's its own (`mine`), or the user named it (--not-mine). From a
    /// terminal, or a session HQ doesn't know, anything goes. A needless --not-mine is told; true when it let a change through.
    @discardableResult
    static func owns(_ mine: (String) -> Bool, _ what: String, refusal: String, _ args: Args, _ model: AppModel) throws -> Bool {
        guard let session = args.caller(model)?.id else { return false }
        let isMine = mine(session)
        if try args.bool("not-mine") == true {
            if isMine { AgentRouter.warn("done: \(what) already, so --not-mine wasn't needed") }
            return !isMine
        }
        guard isMine else { throw AgentError.notMine(refusal) }
        return false
    }

    /// The task, when this session may change it: it's on it or on a task above it, or the user named it (--not-mine).
    static func ownTask(_ args: Args, _ model: AppModel, _ name: String = "task") throws -> TaskItem {
        let task = try args.task(model, name)
        try own(task, args, model)
        return task
    }

    /// The check every command that changes a task goes through, a parent for a new subtask included.
    /// --not-mine changes the task once: only starting it (`move doing`) puts the session on it, and the note says so (T-992).
    static func own(_ task: TaskItem, _ args: Args, _ model: AppModel) throws {
        let take = "`hq task move \(task.key) doing --not-mine` takes it"
        let named = try owns({ on(task.id, $0, model) }, "\(task.key) is yours", refusal: "\(task.key) is “\(task.title)”, a task this session isn't on. "
                             + "Check the key (`hq ls tasks`); if it's the one the user means, run again with --not-mine. To work on it, \(take)", args, model)
        guard named, let session = args.caller(model)?.id else { return }
        AgentRouter.afterward {
            guard let now = model.task(task.id), now.status != .done, !on(task.id, session, model) else { return }
            AgentRouter.warn("done, and this session still isn't on \(task.key): its next change needs --not-mine again. To work on it, \(take)")
        }
    }

    /// The session is on the task or on a task above it.
    private static func on(_ id: Int, _ session: String, _ model: AppModel) -> Bool {
        ([id] + model.taskTree.ancestors(of: id)).contains { model.task($0)?.sessions.contains(session) == true }
    }
}
