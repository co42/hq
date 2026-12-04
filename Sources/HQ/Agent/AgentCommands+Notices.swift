import Foundation
import HQKit

extension AgentCommands {
    static let notices: [AgentCommand] = [
        AgentCommand(name: "ping", summary: "Tell the user this session waits on them to act: work ready to check, a PR to review or merge, an app to restart, something to try, a screen to unlock. Their banner, this session's face in who waits, its card Pinged, until they look at its terminal or answer it. A decision is a question (AskUserQuestion), not a ping; news that needs nothing from them goes in the task's Status. A new ping replaces this session's unread one: say in each everything that still holds.",
                     params: [.init(name: "text", positional: true, help: "what is ready and what to do, in a sentence or two"),
                              .init(name: "link", list: true, help: "what to open, comma-separated: T-12, a URL, a file, an artifact (default: this session's open tasks and what it made since its last ping)"),
                              .init(name: "task", list: true, help: "T-12: the task it is about, the same as --link T-12"),
                              .init(name: "clear", kind: .boolean, help: "this session's ping no longer holds: it waits on the user no more")],
                     example: "hq ping \"Retry budget ready to check: the canary is green. Merge #418 if eu-west looks fine.\" --task T-12",
                     output: noticeOutput + ", or {cleared} with --clear") { args, model in
            try ping(args, model)
        },
        AgentCommand(name: "remind", summary: "Set a reminder in HQ's Reminders: it waits with what comes later, then is due at its time, with a banner, and marks what it links.",
                     params: [.init(name: "text", required: true, positional: true, help: "what to remember, one line"),
                              .init(name: "at", required: true, help: "when: 16:00, in 2h, tomorrow at 15:00, friday 3pm, next week, 2026-11-09T09:00; a word it doesn't read is refused"),
                              .init(name: "link", list: true, help: "what to open, comma-separated: T-12, a URL, a file, an artifact"),
                              .init(name: "task", list: true, help: "T-12: the task it is about, the same as --link T-12")],
                     example: "hq remind \"Check the canary\" --at \"in 2h\" --task T-12", output: noticeOutput) { args, model in
            let text = try args.required("text").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { throw AgentError.usage("say what to remember") }
            let due = try remindTime(args.required("at"))
            let links = try linked(args, model) ?? []
            let row = model.remind(text, at: due, source: model.session(args.string(sessionArg))?.id, links: links)
            return model.noticeJSON(row)
        },
        AgentCommand(name: "reminder done", summary: "Mark a reminder this session set done: it no longer needs the user. A ping that no longer holds ends with hq ping --clear.",
                     params: [.init(name: "id", required: true, positional: true, help: "its id from hq remind or hq ls reminders; its first 8 characters do"),
                              .init(name: "not-mine", kind: .boolean, help: "one this session didn't set, that the user named")],
                     example: "hq reminder done 3F2A9C1B", output: noticeOutput) { args, model in try reminderDone(args, model) },
        AgentCommand(name: "reminder delete", summary: "Delete a reminder this session set: a follow-up done early, or one that no longer holds.",
                     params: [.init(name: "id", required: true, positional: true, help: "its id from hq remind or hq ls reminders; its first 8 characters do"),
                              .init(name: "not-mine", kind: .boolean, help: "one this session didn't set, that the user named")],
                     example: "hq reminder delete 3F2A9C1B", output: "{deleted: id, text}") { args, model in try reminderDelete(args, model) },
    ]

    /// A notification by its id or the id's first characters, when this session sent or set it, or the user named it
    /// (--not-mine). From a terminal, or a session HQ doesn't know, anything goes.
    private static func reminderDone(_ args: Args, _ model: AppModel) throws -> Any {
        let row = try ownNotice(args, model)
        model.setDone(row.id, true, by: "hq reminder done")
        return model.noticeJSON(model.notices.first { $0.id == row.id } ?? row)
    }

    private static func reminderDelete(_ args: Args, _ model: AppModel) throws -> Any {
        let row = try ownNotice(args, model)
        model.removeNotice(row.id)
        return ["deleted": row.id.uuidString, "text": row.text] as JSONObject
    }

    private static func ownNotice(_ args: Args, _ model: AppModel) throws -> Notice {
        let ref = try args.required("id").trimmingCharacters(in: .whitespaces).uppercased()
        let found = model.notices.filter { $0.id.uuidString.hasPrefix(ref) }
        guard ref.count >= 4, found.count == 1, let row = found.first else {
            throw AgentError.notFound(found.count > 1 ? "\(ref) starts several: give more of its id"
                                                      : "no ping or reminder \(ref). Run `hq ls reminders --all`")
        }
        guard let session = args.string(sessionArg), model.session(session) != nil else { return row }
        if try args.bool("not-mine") == true {
            if row.source == session { AgentRouter.warn("done: “\(row.text)” is from this session already, so --not-mine wasn't needed") }
            return row
        }
        guard row.source == session else {
            throw AgentError.notMine("“\(row.text)” isn't from this session. Check the id (`hq ls reminders --all`); "
                + "if it's the one the user means, run again with --not-mine")
        }
        return row
    }

    /// `--at` read whole, still to come; else why not, with the word it doesn't read.
    private static func remindTime(_ raw: String) throws -> Date {
        let reading = ReminderTime.read(raw)
        if case .date(let due) = reading, due > .now { return due }
        let why: String
        switch reading {
        case .date(let past): why = "is \(ReminderTime.full(past)), already past"
        case .unread(let word): why = word.isEmpty || word == raw.lowercased() ? "isn't a time HQ reads" : "has a word HQ doesn't read: \"\(word)\""
        }
        throw AgentError.usage("--at \"\(raw)\" \(why). Try 16:00, in 2h, tomorrow at 15:00, friday 3pm, next week, 2026-11-09T09:00")
    }

    /// `hq ping` (T-893): this session waits on the user, its ping on it until they look; `--clear` ends it.
    private static func ping(_ args: Args, _ model: AppModel) throws -> Any {
        let session = model.session(args.string(sessionArg))?.id
        if try args.bool("clear") == true {
            guard let session else { throw AgentError.usage("--clear ends this session's ping: run it from a Claude session") }
            let cleared = model.unreadPings(of: session).count
            model.readPings(of: session, by: "hq ping --clear")
            return ["cleared": cleared] as JSONObject
        }
        let text = (args.string("text") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AgentError.usage("say what is ready and what the user should do") }
        let links = try linked(args, model) ?? session.map { model.defaultLinks(forSession: $0) } ?? []
        let row = model.ping(text, source: session, links: links)
        // One ping per session: the session learns its last one was replaced (T-511).
        if row.count > 1, let previous = row.replaced?.first {
            let short = previous.count > 60 ? previous.prefix(60) + "…" : Substring(previous)
            AgentRouter.warn("replaced your unread ping “\(short)”: one per session, so say in it everything that still holds")
        }
        // Hidden means hidden (T-863): the session learns the user won't see it, so it can say so in its chat.
        let key = model.projectLookup.notice(row)
        if !model.projectFilter.shows(key) {
            AgentRouter.warn("\(model.projectName(ofKey: key)) is hidden in HQ's Projects menu: the user sees this once they show it")
        }
        return model.noticeJSON(row)
    }

    /// A notification's `--link` and `--task`, as selection keys; nil when neither is given.
    private static func linked(_ args: Args, _ model: AppModel) throws -> [String]? {
        let given = [args.string("link"), args.string("task")].compactMap { $0 }
        guard !given.isEmpty else { return nil }
        return try links(given.joined(separator: ","), model).map(\.selectionKey)
    }
}
