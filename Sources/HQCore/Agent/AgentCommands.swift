import Foundation
import HQKit

/// Everything an agent can do in hq. Add a command here and the CLI and `help` get it.
/// Each `run` is on the main actor with the app's model, like a button in the window.
enum AgentCommands {
    static let all: [AgentCommand] = meta + context + tasks + projects + files + notices + sessions + roles + hook
    /// What `hq help` lists: all but HQ's plumbing.
    static let listed = all.filter { !$0.internal }

    static let meta: [AgentCommand] = [
        AgentCommand(name: "status", summary: "Show whether HQ runs, which build, and what needs the user.",
                     example: "hq status --json",
                     output: "{running, version, startedAt, waiting, sessions, tasks, files, artifacts}", readOnly: true) { _, model in
            .fields(["running": true, "version": AgentVersion.atLaunch, "startedAt": JSON.date(AgentVersion.launchedAt),
             "waiting": model.waitingCount, "sessions": model.gridSessions.count,
             "tasks": model.tasks.count, "files": model.files.count, "artifacts": model.artifacts.count])
        },
    ]

    /// The Claude session that runs a command: the CLI adds it from CLAUDE_CODE_SESSION_ID.
    static let sessionArg = CommandSpec.sessionArg
    /// The directory the CLI runs in.
    static let cwdArg = CommandSpec.cwdArg

    /// `--parent`: under another task, as its last subtask, or out to the top of the list it's in.
    static func moveUnder(_ id: Int, _ ref: String, _ model: AppModel) throws {
        let tree = model.taskTree
        if ref.isEmpty || ref.lowercased() == "none" {
            guard tree.parent(of: id) != nil else { return }
            model.drop([id], into: .top, at: tree.top().count)
            return
        }
        let parent = try task(ref, model)
        guard tree.parent(of: id) != parent.id else { return }
        guard model.drop([id], into: .task(parent.id), at: tree.children(of: parent.id).count) else {
            throw AgentError.usage("\(parent.key) is \(model.task(id)?.key ?? "the task") itself or one of its subtasks")
        }
    }

    static func tags(_ text: String?) -> [String] {
        (text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "") }.filter { !$0.isEmpty }
    }

    /// `--blocked-by T-34` or `--after T-34`, with nothing else to link: the kind and the task.
    static func flowLink(_ args: Args, _ model: AppModel) throws -> (TaskFlow.Link, Int)? {
        let blockedBy = args.string("blocked-by"), after = args.string("after")
        guard blockedBy != nil || after != nil else { return nil }
        guard blockedBy == nil || after == nil, args.string("item") == nil else {
            throw AgentError.usage("one link at a time: an item, --blocked-by T-34 or --after T-34")
        }
        return (blockedBy != nil ? .blockedBy : .after, try task(blockedBy ?? after ?? "", model).id)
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
    static let noticeOutput = "{id, state (ping, read, due, later, done), level, kind, text, at, due, when, read, source, count, links: [link]}"
    static let linkOutput = "{kind, title, id | name | url, state, status, path}"
    static let artifactOutput = "{url, title, published, tasks}"
    static let prOutput = "{url, title, kind, state, repo, number, author, review, checks, reviewRequested, approved, updated, group, status, new}"
    static let projectOutput = "{name, openTasks, folder, folders | folderGuess, repos, hidden, default}"
    /// The shape each item word in an output names, as the self-test reads them.
    static let itemOutputs = ["task": taskOutput, "file": fileOutput, "notification": noticeOutput, "reminder": noticeOutput, "session": sessionOutput,
                              "link": linkOutput, "artifact": artifactOutput, "pr": prOutput, "project": projectOutput, "role": roleOutput]
    static let sessionOutput = "{id, name, state, since, cwd, branch, tasks, reason, closed, closedAt, continuedAs, role, parent, links, model, effort, context, backgroundTasks, keptRunning, thisSession}"
}
