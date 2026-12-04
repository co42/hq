import Foundation

/// A question, plan or permission a session waits on that HQ can answer: its PermissionRequest hook waits on HQ while
/// the terminal shows its own dialog, and the first answer wins (PLAN.md §6, Answers).
public struct PendingPrompt: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case question, plan, permission }

    public struct Option: Sendable, Hashable {
        public var label: String
        public var description: String
        /// Markdown Claude wrote to compare this option with the others.
        public var preview: String?
    }

    public struct Question: Sendable, Hashable {
        public var question: String
        public var header: String
        public var multiSelect: Bool
        public var options: [Option]
    }

    /// HQ's own: PermissionRequest carries no tool_use_id.
    public let id: UUID
    public var sessionID: String
    /// The subagent it came from; nil: the session's main thread.
    public var agentID: String?
    public var toolName: String
    public var kind: Kind
    public var questions: [Question] = []
    public var plan: String?
    /// A permission's input in one line, its description.
    public var summary: String?
    public var detail: String?
    /// What Always Allow allows from now on, as the terminal words it: "access to ~/src and rm -f commands".
    public var allows: String?
    /// The kinds of permission_suggestions Claude Code sent, for the log: "addDirectories", "addRules".
    public var suggested: [String] = []
    /// The session's permission mode as it asked: "default", "acceptEdits", "auto"…
    public var mode: String?
    public var since: Date
    /// The tool's input, and the suggestions Always Allow adds (addRules that allow, addDirectories), as Claude Code sent them.
    let input: Data
    let suggestions: Data?

    /// Nil for an event that isn't a PermissionRequest, or a tool HQ doesn't answer: `kinds` says which it answers.
    public init?(event json: Data, id: UUID = UUID(), now: Date = .now, kinds: Set<Kind> = [.question, .plan, .permission]) {
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              object["hook_event_name"] as? String == HookEvent.Name.permissionRequest.rawValue,
              let session = object["session_id"] as? String, !session.isEmpty,
              let tool = object["tool_name"] as? String, !tool.isEmpty else { return nil }
        let input = object["tool_input"] as? [String: Any] ?? [:]
        switch tool {
        case "AskUserQuestion": kind = .question
        case "ExitPlanMode": kind = .plan
        default: kind = .permission
        }
        guard kinds.contains(kind) else { return nil }
        self.id = id
        sessionID = session
        agentID = (object["agent_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        toolName = tool
        since = now
        self.input = (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys])) ?? Data("{}".utf8)
        mode = object["permission_mode"] as? String
        let raw = object["permission_suggestions"] as? [[String: Any]] ?? []
        suggested = raw.compactMap { $0["type"] as? String }
        let adds = raw.filter(Self.alwaysAllowAdds).filter(JSONSerialization.isValidJSONObject)
        suggestions = adds.isEmpty ? nil : try? JSONSerialization.data(withJSONObject: adds, options: [.sortedKeys])
        switch kind {
        case .question:
            questions = (input["questions"] as? [[String: Any]] ?? []).compactMap(Self.question)
            guard !questions.isEmpty else { return nil }
        case .plan:
            plan = input["plan"] as? String ?? ""
        case .permission:
            summary = HookEvent.summary(input)
            detail = (input["description"] as? String).flatMap { $0 == summary ? nil : $0 }
            allows = suggestions == nil ? nil : Self.allows(adds)
        }
    }

    private static func question(_ object: [String: Any]) -> Question? {
        guard let text = object["question"] as? String else { return nil }
        let options = (object["options"] as? [[String: Any]] ?? []).compactMap { option -> Option? in
            guard let label = option["label"] as? String else { return nil }
            return Option(label: label, description: option["description"] as? String ?? "",
                          preview: (option["preview"] as? String).flatMap { $0.isEmpty ? nil : $0 })
        }
        return Question(question: text, header: object["header"] as? String ?? "", multiSelect: object["multiSelect"] as? Bool ?? false,
                        options: options)
    }

    /// A suggestion Always Allow adds, as the terminal's "Yes, and allow …": rules that allow, and folders. A mode is its own choice.
    private static func alwaysAllowAdds(_ suggestion: [String: Any]) -> Bool {
        switch suggestion["type"] as? String {
        case "addRules": suggestion["behavior"] as? String == "allow" && !(suggestion["rules"] as? [[String: Any]] ?? []).isEmpty
        case "addDirectories": !(suggestion["directories"] as? [String] ?? []).isEmpty
        default: false
        }
    }

    /// "access to ~/src and rm -f commands": folders and Read rules as places, Bash rules as commands, other rules as written.
    static func allows(_ adds: [[String: Any]]) -> String? {
        var places: [String] = [], commands: [String] = [], others: [String] = []
        for add in adds {
            places += add["directories"] as? [String] ?? []
            for rule in add["rules"] as? [[String: Any]] ?? [] {
                guard let tool = rule["toolName"] as? String else { continue }
                let content = (rule["ruleContent"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                switch (tool, content) {
                case ("Read", let path?): places.append(path.replacing(/\/\*\*$/, with: "").replacing(/^\.\//, with: "").replacing(/^\/\//, with: "/"))
                case ("Bash", let command?): commands.append(command.replacing(/(:\*| \*)$/, with: ""))
                default: others.append(content.map { "\(tool)(\($0))" } ?? tool)
                }
            }
        }
        let parts = [places.isEmpty ? nil : "access to " + list(unique(places)), commands.isEmpty ? nil : list(unique(commands)) + " commands",
                     others.isEmpty ? nil : list(unique(others))].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " and ")
    }

    /// "a", "a and b", "a, b and c".
    private static func list(_ items: [String]) -> String {
        items.count < 2 ? items.joined() : items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }

    private static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    /// What the hook prints: Claude Code's PermissionRequest decision for `answer`. Nil when it doesn't fit this prompt.
    public func output(_ answer: PromptAnswer) -> Data? {
        var decision: [String: Any]
        switch (kind, answer) {
        case (.question, .answers(let answers)):
            guard var input = try? JSONSerialization.jsonObject(with: input) as? [String: Any] else { return nil }
            var texts: [String: String] = [:]
            var notes: [String: [String: String]] = [:]
            for question in questions {
                guard let answer = answers[question.question], !answer.isEmpty else { continue }
                texts[question.question] = answer.text
                var note: [String: String] = [:]
                if let text = answer.note?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty { note["notes"] = text }
                if !question.multiSelect, let label = answer.labels.first,
                   let preview = question.options.first(where: { $0.label == label })?.preview { note["preview"] = preview }
                if !note.isEmpty { notes[question.question] = note }
            }
            guard !texts.isEmpty else { return nil }
            input["answers"] = texts
            if !notes.isEmpty { input["annotations"] = notes }
            decision = ["behavior": "allow", "updatedInput": input]
        case (.question, .decline):
            decision = ["behavior": "deny", "message": "The user declined to answer."]
        case (.plan, .approve(let mode)):
            guard let input = try? JSONSerialization.jsonObject(with: input) else { return nil }
            decision = ["behavior": "allow", "updatedInput": input,
                        "updatedPermissions": [["type": "setMode", "mode": mode.rawValue, "destination": "session"]]]
        case (.plan, .feedback(let text)):
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            decision = ["behavior": "deny", "message": text]
        case (.permission, .allow):
            decision = ["behavior": "allow"]
        case (.permission, .allowAuto):
            decision = ["behavior": "allow", "updatedPermissions": [["type": "setMode", "mode": "auto", "destination": "session"]]]
        case (.permission, .alwaysAllow):
            guard let suggestions, let rules = try? JSONSerialization.jsonObject(with: suggestions) else { return nil }
            decision = ["behavior": "allow", "updatedPermissions": rules]
        case (.permission, .deny(let reason)):
            let reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            decision = ["behavior": "deny", "message": reason.isEmpty ? "The user denied this." : reason]
        default:
            return nil
        }
        let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": HookEvent.Name.permissionRequest.rawValue, "decision": decision]]
        return try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    /// Always Allow has rules or folders to add.
    public var canAlwaysAllow: Bool { suggestions != nil && allows != nil }

    /// Allow, Switch to Auto Mode: a permission asked outside auto mode, as the terminal offers it.
    public var canSwitchToAuto: Bool { kind == .permission && !["auto", "bypassPermissions"].contains(mode ?? "") }
}

/// What the user answers to a `PendingPrompt`.
public enum PromptAnswer: Sendable, Hashable {
    /// A question's answer: the labels picked, or the user's own text, and a note.
    public struct Answer: Sendable, Hashable {
        public var labels: [String]
        public var other: String?
        public var note: String?

        public init(labels: [String] = [], other: String? = nil, note: String? = nil) {
            self.labels = labels
            self.other = other
            self.note = note
        }

        /// What Claude reads: the labels joined by ", ", the user's own text last.
        public var text: String {
            let own = other?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (labels + (own.isEmpty ? [] : [own])).joined(separator: ", ")
        }

        public var isEmpty: Bool { text.isEmpty }
    }

    /// The mode a plan's session goes on in.
    public enum Mode: String, Sendable { case auto, `default` }

    /// By question text.
    case answers([String: Answer])
    case decline
    case approve(Mode)
    case feedback(String)
    /// Allow, Allow and switch the session to auto mode, Always Allow.
    case allow, allowAuto, alwaysAllow
    case deny(String?)
}
