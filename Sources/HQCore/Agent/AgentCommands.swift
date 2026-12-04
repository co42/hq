import Foundation
import HQKit

/// Everything an agent can do in hq. Add a command here and the CLI and `help` get it.
/// Each `run` is on the main actor with the app's model, like a button in the window.
enum AgentCommands {
    static let all: [AgentCommand] = meta + context + tasks + projects + files + notices + sessions + roles + hook

    static let meta: [AgentCommand] = [
        AgentCommand(name: "status", summary: "Show whether HQ runs, which build, and what needs the user.",
                     example: "hq status --json",
                     output: "{running, version, startedAt, waiting, sessions, tasks, files, artifacts}", readOnly: true) { _, model in
            ["running": true, "version": AgentVersion.atLaunch, "startedAt": JSON.date(AgentVersion.launchedAt),
             "waiting": model.waitingCount, "sessions": model.gridSessions.count,
             "tasks": model.tasks.count, "files": model.files.count, "artifacts": model.artifacts.count]
        },
    ]

    /// The Claude session that runs a command: the CLI adds it from CLAUDE_CODE_SESSION_ID.
    static let sessionArg = "_session"
    /// The directory the CLI runs in.
    static let cwdArg = "_cwd"

    /// `--parent`: under another task, as its last subtask, or out to the top of the list it's in.
    static func moveUnder(_ id: Int, _ ref: String, _ model: AppModel) throws {
        let tree = model.taskTree
        if ref.isEmpty || ref.lowercased() == "none" {
            guard tree.parent(of: id) != nil else { return }
            model.drop([id], into: .top, at: tree.top().count)
            return
        }
        guard let parent = model.task(TaskItem.key(ref)) else { throw AgentError.notFound("no task \(ref). Run `hq ls tasks`") }
        guard tree.parent(of: id) != parent.id else { return }
        guard model.drop([id], into: .task(parent.id), at: tree.children(of: parent.id).count) else {
            throw AgentError.usage("\(parent.key) is \(model.task(id)?.key ?? "the task") itself or one of its subtasks")
        }
    }

    static func tags(_ text: String?) -> [String] {
        (text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "") }.filter { !$0.isEmpty }
    }

    private static func findTask(_ args: Args, _ model: AppModel) throws -> TaskItem {
        let ref = try args.required("task")
        guard let task = model.task(TaskItem.key(ref)) else { throw missing(ref) }
        return task
    }

    static let notMine = AgentCommand.Param(name: "not-mine", kind: .boolean, help: "a task this session isn't on, that the user named: changed this once")

    /// The task, when this session may change it: it's on it or on a task above it, or the user named it (--not-mine).
    /// A wrong key then fails, naming the task it hit. From a terminal, or a session HQ doesn't know, anything goes.
    static func ownTask(_ args: Args, _ model: AppModel) throws -> TaskItem {
        let task = try findTask(args, model)
        try own(task, args, model)
        return task
    }

    /// The check every command that changes a task goes through, a parent for a new subtask included; a needless --not-mine is told.
    /// --not-mine changes the task once: only starting it (`move doing`) puts the session on it, and the note says so (T-992).
    static func own(_ task: TaskItem, _ args: Args, _ model: AppModel) throws {
        guard let session = args.string(sessionArg), model.session(session) != nil else { return }
        let take = "`hq task move \(task.key) doing --not-mine` takes it"
        if try args.bool("not-mine") == true {
            if on(task.id, session, model) {
                AgentRouter.warn("done: \(task.key) is yours already, so --not-mine wasn't needed")
            } else {
                AgentRouter.afterward {
                    guard let now = model.task(task.id), now.status != .done, !on(task.id, session, model) else { return }
                    AgentRouter.warn("done, and this session still isn't on \(task.key): its next change needs --not-mine again. To work on it, \(take)")
                }
            }
            return
        }
        guard on(task.id, session, model) else {
            throw AgentError.notMine("\(task.key) is “\(task.title)”, a task this session isn't on. Check the key (`hq ls tasks`); "
                + "if it's the one the user means, run again with --not-mine. To work on it, \(take)")
        }
    }

    /// The session is on the task or on a task above it.
    private static func on(_ id: Int, _ session: String, _ model: AppModel) -> Bool {
        ([id] + model.taskTree.ancestors(of: id)).contains { model.task($0)?.sessions.contains(session) == true }
    }

    /// `--blocked-by T-34` or `--after T-34`, with nothing else to link: the kind and the task.
    static func flowLink(_ args: Args, _ model: AppModel) throws -> (TaskFlow.Link, Int)? {
        let blockedBy = args.string("blocked-by"), after = args.string("after")
        guard blockedBy != nil || after != nil else { return nil }
        guard blockedBy == nil || after == nil, args.string("item") == nil else {
            throw AgentError.usage("one link at a time: an item, --blocked-by T-34 or --after T-34")
        }
        let ref = blockedBy ?? after ?? ""
        guard let other = TaskItem.key(ref), model.task(other) != nil else { throw AgentError.notFound("no task \(ref). Run `hq ls tasks`") }
        return (blockedBy != nil ? .blockedBy : .after, other)
    }

    static func refusalText(_ refusal: TaskFlow.Refusal, _ task: String, _ link: TaskFlow.Link, _ other: String) -> String {
        switch refusal {
        case .itself: "a task can't wait for itself"
        case .done: "\(task) is done"
        case .already: "\(task) is already \(link == .blockedBy ? "blocked by" : "after") \(other)"
        case .partOf: "\(other) is part of \(task): a task already needs its subtasks"
        case .circle: "that would go in a circle: \(other) already needs \(task)"
        }
    }

    // MARK: Reading and writing descriptions

    /// The shapes `hq help` prints after JSON:, shared by the commands that return them.
    static let taskOutput = "{id, title, status, project, parent, tags, links, related, sessions, state, flow, blocked, blockedReason, blockedBy, after, modified, path}"
    static let fileOutput = "{name, title, path, modified, tasks}"
    static let noticeOutput = "{id, state (ping, read, due, later, done), level, kind, text, at, due, when, read, source, links: [{kind, title, id | name | url}]}"
    static let sessionOutput = "{id, name, state, since, cwd, branch, tasks, reason, closed, closedAt, continuedAs, role, parent, links, model, effort, context, backgroundTasks, keptRunning, thisSession}"
}
