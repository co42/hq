import Foundation
import HQKit

extension AgentCommands {
    static let sessions: [AgentCommand] = [
        AgentCommand(name: "session new", summary: "Start a fresh, named Claude session. Started from a session, it's yours: it sits under you, "
                        + "opens behind in your Ghostty window (Ghostty keeps the front) and reports to you. With --task it works on that task and is linked to it.",
                     params: [.init(name: "name", required: true, positional: true, help: "the session's name, short: \"T-12 Dedup layers\""),
                              .init(name: "task", help: "T-12: the task the new session works on"),
                              .init(name: "role", help: "a role's name (hq ls roles): the text the session starts with, again on resume and after a compact"),
                              .init(name: "project", help: "its project, when neither its task nor its folder says it: the Projects menu shows or hides it with that project"),
                              .init(name: "model", help: "the model it starts on: opus, sonnet, haiku, fable or a full name (default: its role's, else Claude Code's own)"),
                              .init(name: "effort", help: "low, medium, high, xhigh or max (default: its role's, else Claude Code's own)"),
                              .init(name: "parent", help: "the session it starts under: its id (6 characters or more) or name; none: the top level (default: this session)"),
                              .init(name: "beside", kind: .boolean, help: "at this session's level, under the session that started it: a handoff to a fresh session"),
                              .init(name: "history", help: "a session whose conversation it starts with: its id or name; a cleared id, the conversation before /clear"),
                              .init(name: "cwd", help: "its directory (default: the --history session's, else the --pr repository's clone, else this session's, else the current one)"),
                              .init(name: "pr", help: "a GitHub PR address: the session starts linked to it, its face on the PR's row, as Start Review Session does (default message: review it)"),
                              .init(name: "message", help: "its first message, markdown; - reads stdin (default: one that sends it to the task)")],
                     example: "hq session new \"T-12 Dedup layers\" --task T-12 --role Worker", output: sessionOutput + "; started") { args, model in
            try newSessionCommand(args, model)
        },
        AgentCommand(name: "session edit", summary: "Rename a session, or move it under another, as Rename… and Move Under do in HQ (--parent none: the top level; never under its own team). "
                        + "A running session gets /rename typed at its prompt, so Claude's title and HQ's stay one: one that works or waits on the user shows the name at once and gets /rename at its next prompt (a session may rename itself); an ended one is renamed in HQ. One whose terminal runs another session's Claude is refused: HQ types nothing there.",
                     params: [.init(name: "session", required: true, positional: true, help: "its id (6 characters or more) or name"),
                              .init(name: "name", help: "its new name"),
                              .init(name: "parent", help: "the session it goes under: its id or name; none: the top level")],
                     example: "hq session edit 41ccc6 --name \"T-14 Retry budget\"", output: sessionOutput + "; note") { args, model in
            try editSessionCommand(args, model)
        },
        AgentCommand(name: "session link", summary: "Link this session to a GitHub PR, as Link to Session… does in HQ: its face shows on the PR's row. "
                        + "--session links one you started or one of theirs. Anything but a PR address is refused.",
                     params: [.init(name: "url", required: true, positional: true, help: "the PR: https://github.com/owner/repo/pull/123"),
                              .init(name: "session", help: "its id (6 characters or more) or name: a session under this one (default: this session)")],
                     example: "hq session link https://github.com/acme/registry/pull/418", output: sessionOutput + "; note") { args, model in
            try linkSessionCommand(args, model)
        },
        AgentCommand(name: "session unlink", summary: "Take a session off a PR it is linked to, as Unlink does. A PR shown on the session from its branch has no link to take off.",
                     params: [.init(name: "url", required: true, positional: true, help: "the PR: https://github.com/owner/repo/pull/123"),
                              .init(name: "session", help: "its id (6 characters or more) or name: a session under this one (default: this session)")],
                     example: "hq session unlink https://github.com/acme/registry/pull/418", output: sessionOutput + "; note") { args, model in
            try unlinkSessionCommand(args, model)
        },
        AgentCommand(name: "session show", summary: "Show a session: its state, name, folder and the tasks it works on. Didn't start: HQ opened its tab but its Claude never reported, its command typed twice, in a minute (Not reporting: Claude runs there without HQ's hooks); hq session close removes it.",
                     params: [.init(name: "session", required: true, positional: true, help: "its id, or the start of it (6 characters or more)")],
                     example: "hq session show 5e55a1", output: sessionOutput, readOnly: true) { args, model in
            let ref = try args.required("session").trimmingCharacters(in: .whitespaces)
            guard let session = model.session(ref) ?? (ref.count >= 6 ? model.session(prefix: ref) : nil) else {
                throw AgentError.notFound("no session \(ref). Run `hq ls sessions --all`")
            }
            var json = session.agentJSON(model)
            if session.id == args.string(sessionArg) { json["thisSession"] = true }
            if let live = model.continuing(session.id) {
                AgentRouter.warn("\(session.id.prefix(8)) was cleared: “\(live.name)” goes on as \(live.id.prefix(8))")
            }
            return json
        },
        AgentCommand(name: "session close", summary: "Close a session you started, or one of theirs, as Close Session does in HQ: its input emptied, /exit typed in its "
                        + "terminal, the terminal closed once Claude quits. Its conversation stays for session resume. One that waits on the user is refused, "
                        + "and one whose Claude runs background tasks (shells, agents, monitors it started in the background) too, unless --force: "
                        + "quitting stops them. Without --force, it waits a few seconds for Claude to quit and fails if Claude asks about background work instead. One whose terminal runs another session's Claude fails at once: HQ types nothing there.",
                     params: [.init(name: "session", required: true, positional: true, help: "its id (6 characters or more) or name: a session under this one"),
                              .init(name: "force", kind: .boolean, help: "close it even with background tasks running: HQ answers Claude's question with Exit and stop tasks")],
                     example: "hq session close 41ccc6", output: sessionOutput + "; note, quitting") { args, model in
            try closeSessionCommand(args, model)
        },
        AgentCommand(name: "session clear", summary: "Clear the conversation of a session you started, or one of theirs, as Clear Conversation does in HQ: "
                        + "its input emptied and /clear typed at its prompt. It goes on under a new id on the same card, with its name, role, team and "
                        + "tasks not done: the command waits for that id (10 s at most) and prints it, and the old id still names the session going on. The conversation before stays out of Closed Sessions, where a search finds it. Only at its prompt: one that works or waits on the user is refused. One whose terminal runs another session's Claude too: HQ types nothing there.",
                     params: [.init(name: "session", required: true, positional: true, help: "its id (6 characters or more) or name: a session under this one")],
                     example: "hq session clear 41ccc6", output: sessionOutput + "; note, clearing") { args, model in
            try clearSessionCommand(args, model)
        },
        AgentCommand(name: "session resume", summary: "Resume a closed session you started, or one of theirs, as Resume does in HQ: claude --resume in a new tab of "
                        + "its parent's Ghostty window, its place in the team kept. It reports to its parent again.",
                     params: [.init(name: "session", required: true, positional: true, help: "its id (6 characters or more) or name: a closed session under this one")],
                     example: "hq session resume 41ccc6", output: sessionOutput + "; note") { args, model in
            try resumeSessionCommand(args, model)
        },
    ]
}
