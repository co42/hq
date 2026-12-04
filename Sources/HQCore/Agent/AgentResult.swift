import Foundation
import HQKit

/// What a command answers: its JSON for --json, the lines hq prints, and the keys -q prints (nil: -q prints the lines).
/// The lines end with the JSON's `note` and `next`, each on its own line; -q prints an item's id, name or URL unless told.
struct AgentResult {
    var json: JSONObject
    var text: String
    var keys: [String]?

    init(_ json: JSONObject, text: String, keys: [String]? = nil) {
        self.json = json
        self.text = ([text] + ["note", "next"].compactMap { json[$0] as? String }).joined(separator: "\n")
        self.keys = keys ?? AgentText.key(json).map { [$0] }
    }

    /// As the app's reply carries it to the CLI.
    init(reply: JSONObject) {
        json = reply["result"] as? JSONObject ?? [:]
        text = reply["text"] as? String ?? ""
        keys = reply["keys"] as? [String]
    }

    /// A result whose JSON says it in its own `text`: ctx, history, a delete.
    init(said json: JSONObject) {
        self.init(json, text: json["text"] as? String ?? "")
    }

    /// One item and its line.
    init(_ json: JSONObject, line: @MainActor (JSONObject) -> String) {
        self.init(json, text: line(json))
    }

    /// A list, `{<kind>: [item], total, nextOffset}`: a line per item, and a last line when it's cut; -q prints their keys.
    static func list(_ kind: String, _ items: [JSONObject], total: Int, offset: Int, line: @MainActor (JSONObject) -> String) -> AgentResult {
        var json: JSONObject = [kind: items, "total": total]
        var text = items.isEmpty ? "(none)" : items.map(line).joined(separator: "\n")
        if offset + items.count < total {
            let next = offset + items.count
            json["nextOffset"] = next
            text += "\n\(items.count) of \(total): --limit \(max(100, (total + 99) / 100 * 100)), or --offset \(next) for the next"
        }
        return AgentResult(json, text: text, keys: items.compactMap(AgentText.key))
    }
}

/// The lines hq prints for each kind of item, from the JSON the same command returns: what sessions read most, short
/// enough for a card. --json has every field.
enum AgentText {
    /// `T-4 [doing] Title #ui · HQ · blocked by T-3`.
    static func task(_ json: JSONObject) -> String {
        let id = json["id"] as? String ?? "", status = json["status"] as? String ?? "", title = json["title"] as? String ?? ""
        let project = (json["project"] as? String).map { " · \($0)" } ?? ""
        let flow = (json["flow"] as? String).map { " · \($0)" } ?? ""
        return "\(id) [\(status)] \(title)\(tags(json))\(project)\(flow)"
    }

    /// `T-62 [todo] Registry Release`: a parent or a subtask in `task show`.
    static func brief(_ json: JSONObject) -> String {
        "\(json["id"] as? String ?? "") [\(json["status"] as? String ?? "")] \(json["title"] as? String ?? "")"
    }

    /// `ef032aac [Idle] Name · Worker · claude-opus-5-5 xhigh 442k · why it waits · ~/code/repo · this session`; in a tree,
    /// indented under its parent. A closed one says so: hq session resume brings it back.
    static func session(_ json: JSONObject) -> String {
        let id = (json["id"] as? String ?? "").prefix(8), name = json["name"] as? String ?? ""
        let indent = String(repeating: "  ", count: json["depth"] as? Int ?? 0)
        let state = json["closed"] as? Bool == true ? "closed" : json["state"] as? String ?? ""
        let role = (json["role"] as? String).map { " · \($0)" } ?? ""
        let reason = (json["reason"] as? String).map { " · \($0)" } ?? ""
        let cwd = json["cwd"] as? String ?? ""
        let folder = cwd.isEmpty ? "" : " · " + (cwd as NSString).abbreviatingWithTildeInPath
        // What it runs on: "claude-opus-5-5 xhigh 442k" (T-446, T-475).
        let context: String? = (json["context"] as? Int).map(ClaudeModel.shortTokens)
        let run: [String] = [json["model"] as? String, json["effort"] as? String, context].compactMap(\.self)
        let runs = run.isEmpty ? "" : " · " + run.joined(separator: " ")
        let me = json["thisSession"] as? Bool == true ? " · this session" : ""
        return "\(indent)\(id) [\(state)] \(name)\(role)\(runs)\(reason)\(folder)\(me)"
    }

    /// `3F2A9C1B [later] Check the canary · due Saturday 7 November, 18:00`: a reminder or a ping, with the id its commands take.
    static func notice(_ json: JSONObject) -> String {
        let id = (json["id"] as? String).map { "\($0.prefix(8)) " } ?? ""
        let due = (json["when"] as? String ?? json["due"] as? String).map { " · due \($0)" } ?? ""
        return "\(id)[\(json["state"] as? String ?? "")] \(json["text"] as? String ?? "")\(due)"
    }

    /// `Leader [indigo] Leads a story… · opus xhigh · ships with HQ, changed · 2 open sessions`; without its line, the role's
    /// summary.
    static func role(_ json: JSONObject, withLine: Bool = true) -> String {
        let name = json["name"] as? String ?? "", color = json["color"] as? String ?? "", line = json["line"] as? String ?? ""
        let users = (json["sessions"] as? [Any])?.count ?? 0
        let shipped = json["builtin"] as? Bool == true ? " · ships with HQ" + (json["changed"] as? Bool == true ? ", changed" : "") : ""
        let run = [json["model"] as? String, json["effort"] as? String].compactMap(\.self).joined(separator: " ")
        let said = withLine && !line.isEmpty ? " \(line)" : ""
        let open = "\(users == 0 ? "no" : "\(users)") open session\(users == 1 ? "" : "s")"
        return "\(name) [\(color)]\(said)\(run.isEmpty ? "" : " · " + run)\(shipped) · \(open)"
    }

    /// `#418 [open] Retry budget · Reviews: Waiting for you · 2 new · https://github.com/…`.
    static func pullRequest(_ json: JSONObject) -> String {
        let number = json["number"] as? Int ?? 0, state = json["state"] as? String ?? "", title = json["title"] as? String ?? ""
        let card = (json["group"] as? String).map { " · \(PRGroupKind(rawValue: $0)?.title ?? $0): \(json["status"] as? String ?? "")" } ?? ""
        let new = (json["new"] as? Int).map { " · \($0) new" } ?? ""
        return "#\(number) [\(state)] \(title)\(card)\(new) · \(json["url"] as? String ?? "")"
    }

    /// A note's name, as `file show` takes it, and its tags.
    static func file(_ json: JSONObject) -> String {
        (json["name"] as? String ?? ((json["path"] as? String ?? "") as NSString).lastPathComponent) + tags(json)
    }

    /// `Bench speed · https://claude.ai/artifact/…`.
    static func artifact(_ json: JSONObject) -> String {
        "\(json["title"] as? String ?? json["name"] as? String ?? "")\(tags(json)) · \(json["url"] as? String ?? "")"
    }

    /// `task show`: its line, the tasks it's part of, its reminders, its text, the tree under it, what's linked. No paths.
    static func taskShow(_ json: JSONObject, several: Bool) -> String {
        var rest = json
        for key in ["body", "parents", "subtasks", "linked", "progress", "ready", "blockedTasks", "reminders", "view"] { rest[key] = nil }
        let body = json["body"] as? String ?? ""
        if json["view"] as? String == "body" { return several ? task(rest) + "\n" + body : body }
        var text = task(rest)
        for parent in json["parents"] as? [JSONObject] ?? [] { text += "\nPart of: " + brief(parent) }
        for reminder in json["reminders"] as? [JSONObject] ?? [] { text += "\nReminder: " + notice(reminder) }
        if !body.isEmpty { text += "\n\n" + body }
        let subtasks = json["subtasks"] as? [JSONObject] ?? []
        if !subtasks.isEmpty {
            // The tree under it, indented, with each block's progress and what holds each task; --deep adds open ones' text.
            text += "\n\nSubtasks" + ((json["progress"] as? String).map { " (\($0)" + ")" } ?? "") + ":\n"
            text += subtasks.map(subtask).joined(separator: "\n")
            if let ready = json["ready"] as? [String], !ready.isEmpty { text += "\n\nReady: " + ready.joined(separator: ", ") }
            if let blocked = json["blockedTasks"] as? [JSONObject], !blocked.isEmpty {
                text += "\nBlocked: " + blocked.map { "\($0["id"] as? String ?? "") (\($0["why"] as? String ?? ""))" }.joined(separator: "; ")
            }
        }
        let linked = json["linked"] as? [JSONObject] ?? []
        if !linked.isEmpty { text += "\n\nLinked:\n" + linked.map { "  " + link($0) }.joined(separator: "\n") }
        return text
    }

    /// A subtask's line in `task show`, indented by its depth, with its progress and flow; its text under it with --deep.
    private static func subtask(_ json: JSONObject) -> String {
        let indent = String(repeating: "  ", count: max(1, json["depth"] as? Int ?? 1))
        let marks = [json["progress"] as? String, json["flow"] as? String].compactMap { $0 }
        var line = indent + brief(json) + (marks.isEmpty ? "" : " · " + marks.joined(separator: " · "))
        if let body = json["body"] as? String, !body.isEmpty {
            line += "\n" + body.components(separatedBy: "\n").map { $0.isEmpty ? "" : indent + "    " + $0 }.joined(separator: "\n") + "\n"
        }
        return line
    }

    /// `pr: Retry budget [open] · https://github.com/…`, `task: T-34 [todo] Title`, `file: 2026-11-04 - Push plan`: what
    /// `task show` lists as linked, by the name or URL each command takes.
    static func link(_ json: JSONObject) -> String {
        let kind = json["kind"] as? String ?? "link"
        if kind == "task" { return "task: " + brief(json) }
        if kind == "file" { return "file: " + (json["name"] as? String ?? json["title"] as? String ?? "") }
        let title = json["title"] as? String
        let state = (json["state"] as? String).map { " [\($0)]" } ?? ""
        var place = ""
        if let url = json["url"] as? String, url != title {
            place = " · \(url)"
        } else if kind == "session", let id = json["id"] as? String {
            place = " · \(id.prefix(8))"
        }
        return "\(kind): \(title ?? "")\(state)\(place)"
    }

    /// `name: HQ  folder: ~/code/hq  openTasks: 7`: an object with no line of its own (a project, `status`), its fields.
    static func fields(_ json: JSONObject) -> String {
        let first = ["id", "title", "name"]
        let keys = json.keys.sorted { a, b in (first.firstIndex(of: a) ?? 9, a) < (first.firstIndex(of: b) ?? 9, b) }
        return keys.map { key in
            let value = json[key]
            // JSON booleans arrive as NSNumber; show them as yes and no.
            if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() { return "\(key): \(number.boolValue ? "yes" : "no")" }
            if let list = value as? [Any] { return "\(key): " + list.map { "\($0)" }.joined(separator: ", ") }
            return "\(key): \(value.map { "\($0)" } ?? "")"
        }.joined(separator: "  ")
    }

    /// ` #perf #ui`, or nothing.
    private static func tags(_ json: JSONObject) -> String {
        guard let tags = json["tags"] as? [String], !tags.isEmpty else { return "" }
        return " " + tags.map { "#\($0)" }.joined(separator: " ")
    }

    /// The key -q prints for an item: its id, else its name, else its URL.
    static func key(_ json: JSONObject) -> String? { json["id"] as? String ?? json["name"] as? String ?? json["url"] as? String }
}

extension AgentResult {
    static func task(_ json: JSONObject) -> AgentResult { AgentResult(json, line: AgentText.task) }
    static func session(_ json: JSONObject) -> AgentResult { AgentResult(json, line: AgentText.session) }
    static func notice(_ json: JSONObject) -> AgentResult { AgentResult(json, line: AgentText.notice) }
    static func fields(_ json: JSONObject) -> AgentResult { AgentResult(json, line: AgentText.fields) }
}
