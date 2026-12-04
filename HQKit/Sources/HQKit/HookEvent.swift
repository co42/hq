import Foundation

/// A Claude Code hook event, as `hq hook` forwards it: the hook's JSON plus where Claude runs.
public struct HookEvent: Sendable, Hashable {
    /// A hook event's name, as Claude Code sends it: one HQ doesn't know yet reads as itself.
    public struct Name: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public init(stringLiteral value: String) { rawValue = value }
        public var description: String { rawValue }

        public static let sessionStart: Name = "SessionStart"
        public static let userPromptSubmit: Name = "UserPromptSubmit"
        public static let preToolUse: Name = "PreToolUse"
        public static let postToolUse: Name = "PostToolUse"
        public static let postToolUseFailure: Name = "PostToolUseFailure"
        public static let permissionRequest: Name = "PermissionRequest"
        public static let elicitation: Name = "Elicitation"
        public static let notification: Name = "Notification"
        public static let stop: Name = "Stop"
        public static let stopFailure: Name = "StopFailure"
        public static let preCompact: Name = "PreCompact"
        public static let postCompact: Name = "PostCompact"
        public static let sessionEnd: Name = "SessionEnd"

        /// The events the plugin's hooks send.
        public static let all: [Name] = [.sessionStart, .userPromptSubmit, .preToolUse, .postToolUse, .postToolUseFailure,
                                          .permissionRequest, .elicitation, .notification, .stop, .stopFailure, .preCompact,
                                          .postCompact, .sessionEnd]
        /// A tool's call and its end: what a background session's spool keeps (`HookSpool`).
        public static let toolCalls: Set<Name> = [.preToolUse, .postToolUse, .postToolUseFailure]
    }

    public var name: Name
    public var sessionID: String
    public var cwd: String?
    public var transcriptPath: String?
    /// SessionStart: startup, resume, clear or compact.
    public var source: String?
    /// SessionEnd: clear, prompt_input_exit, other…
    public var reason: String?
    public var toolName: String?
    /// The tool input in one line: a command, a path, a URL.
    public var toolSummary: String?
    /// What the tool says it does, as the terminal shows it over a permission (`description`), when it isn't the summary.
    public var toolDetail: String?
    public var question: String?
    public var options: [String] = []
    /// How many questions an AskUserQuestion asks; `question` and `options` are its first one's.
    public var questionCount = 0
    public var planPath: String?
    public var notificationType: String?
    public var lastMessage: String?
    public var error: String?
    /// Claude's session title (`-n`, or its own).
    public var title: String?
    public var prompt: String?
    /// A page a session published (PostToolUse): the Artifact tool or a publishing tool of the artifacts connector.
    public var artifact: PublishedArtifact?
    /// Pull requests the session opened (`gh pr create` in a PostToolUse of Bash).
    public var pullRequests: [String] = []
    /// The subagent or teammate the event fired in (`agent_id`); nil: the session's main thread.
    public var agentID: String?
    /// Claude's process and terminal, added by `hq hook`.
    public var pid: Int32?
    public var tty: String?
    public var inGhostty: Bool?
    /// When it happened, for an event HQ replays from `HookSpool`; nil: now.
    public var at: Date?

    public init(name: Name, sessionID: String) {
        self.name = name
        self.sessionID = sessionID
    }

    /// Nil when the JSON has no event name or session id.
    public init?(json: Data, pid: Int32? = nil, tty: String? = nil, inGhostty: Bool? = nil) {
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let name = object["hook_event_name"] as? String,
              let sessionID = object["session_id"] as? String, !sessionID.isEmpty else { return nil }
        self.init(name: Name(rawValue: name), sessionID: sessionID)
        cwd = object["cwd"] as? String
        transcriptPath = object["transcript_path"] as? String
        source = object["source"] as? String
        reason = object["reason"] as? String
        toolName = object["tool_name"] as? String
        let input = object["tool_input"] as? [String: Any]
        toolSummary = Self.summary(input) ?? (object["message"] as? String).flatMap { self.name == .elicitation ? $0 : nil }
        toolDetail = (input?["description"] as? String).flatMap { $0.isEmpty || $0 == toolSummary ? nil : $0 }
        let questions = input?["questions"] as? [[String: Any]] ?? []
        questionCount = questions.count
        if let first = questions.first {
            question = first["question"] as? String
            options = (first["options"] as? [[String: Any]])?.compactMap { $0["label"] as? String } ?? []
        }
        planPath = input?["planFilePath"] as? String
        notificationType = object["notification_type"] as? String
        lastMessage = object["last_assistant_message"] as? String
        error = object["error"] as? String
        title = (object["session_title"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        prompt = object["prompt"] as? String
        agentID = (object["agent_id"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        if self.name == .postToolUse, let toolName {
            artifact = PublishedArtifact(tool: toolName, input: input ?? [:], response: object["tool_response"])
        }
        if self.name == .postToolUse, toolName == "Bash", (input?["command"] as? String)?.contains("gh pr create") == true {
            pullRequests = GitHubLinks.urls(in: Self.text(object["tool_response"])).filter { $0.contains("/pull/") }
        }
        self.pid = pid
        self.tty = tty
        self.inGhostty = inGhostty
    }

    /// A replayed event from before the session's current state: a live event already said what came after it.
    public func isStale(for status: SessionStatus) -> Bool {
        at.map { $0 < status.since } ?? false
    }

    /// A tool response as text, whatever its shape.
    static func text(_ value: Any?) -> String {
        if let string = value as? String { return string }
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else { return "" }
        return String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
    }

    /// The part of a tool's input that says what it does.
    static func summary(_ input: [String: Any]?) -> String? {
        guard let input, !input.isEmpty else { return nil }
        for key in ["command", "file_path", "notebook_path", "url", "query", "pattern", "description"] {
            if let value = input[key] as? String, !value.isEmpty { return value }
        }
        guard input["questions"] == nil, input["planFilePath"] == nil,
              let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]) else { return nil }
        return String(String(decoding: data, as: UTF8.self).prefix(500))
    }
}

/// What a session published, read best effort: the publishing tools' input and response are not a contract.
public struct PublishedArtifact: Sendable, Hashable {
    public var url: String
    public var title: String?
    /// The local page it published, to read its `<title>` from.
    public var file: String?

    public init(url: String, title: String? = nil, file: String? = nil) {
        self.url = url
        self.title = title
        self.file = file
    }

    /// Nil for any tool but one that publishes a page.
    public init?(tool: String, input: [String: Any], response: Any?) {
        if tool == "Artifact" {
            self.init(input: input, response: response)
        } else if Self.isConnectorPublish(tool) {
            self.init(connector: response, input: input)
        } else {
            return nil
        }
    }

    /// The artifacts connector's tools that make or update a page; its reads, lists, deletes, assets and database never do.
    static let connectorTools: Set<String> = ["publish_files", "publish_version", "edit_version", "create_from_type"]

    /// `mcp__claude-artifacts__publish_files`, under whatever prefix a plugin gives the server.
    static func isConnectorPublish(_ tool: String) -> Bool {
        let parts = tool.components(separatedBy: "__")
        return parts.count == 3 && parts[0] == "mcp" && parts[1].hasSuffix("artifacts") && connectorTools.contains(parts[2])
    }

    /// The connector's answer: a JSON object with the page's `url` and `title`, as the text of a content block or alone.
    init?(connector response: Any?, input: [String: Any]) {
        guard let answer = Self.objects(in: response).first(where: { $0["url"] is String }),
              let url = (answer["url"] as? String).flatMap(Self.firstURL) else { return nil }
        let title = [answer["title"], input["title"]].lazy.compactMap { $0 as? String }.first { !$0.isEmpty }
        self.init(url: url, title: title)
    }

    /// The JSON objects a response holds: itself, JSON text, or content blocks whose text is JSON.
    static func objects(in value: Any?) -> [[String: Any]] {
        switch value {
        case let object as [String: Any]:
            if let text = object["text"] as? String { return objects(in: text) }
            if let content = object["content"] as? [Any] { return objects(in: content) }
            return [object]
        case let blocks as [Any]:
            return blocks.flatMap { objects(in: $0) }
        case let text as String:
            guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return [] }
            return [object]
        default:
            return []
        }
    }

    /// The Artifact tool's publish; nil for its reads, lists, asset uploads and deletes.
    init?(input: [String: Any], response: Any?) {
        let action = input["action"] as? String ?? "publish"
        guard action == "publish", input["asset"] as? Bool != true else { return nil }
        // The page it made or updated: never one it only read from (copied files and assets, the type it starts from).
        let clean = HookEvent.text(response)
        let sources = Self.sources(in: input)
        let published = Self.publishedURL(in: clean).flatMap { sources.contains($0) ? nil : $0 }
        guard let url = published ?? (input["url"] as? String).flatMap(Self.firstURL)
                ?? Self.urls(in: clean).first(where: { !sources.contains($0) }) else { return nil }
        self.init(url: url, title: (input["title"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                  file: (input["file_path"] as? String).flatMap { $0.isEmpty ? nil : $0 })
    }

    /// Every claude.ai artifact link in a text, in order.
    static func urls(in text: String) -> [String] {
        text.matches(of: link).map { String($0.output) }
    }

    /// "Published <file> at <link>": the page a publish made or updated.
    static func publishedURL(in text: String) -> String? {
        text.matches(of: link).first { match in
            let line = text[..<match.range.lowerBound].split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
            return line.hasSuffix(" at ") && line.dropLast(4).contains("Published ")
        }.map { String($0.output) }
    }

    /// Artifacts a publish only reads from: the ones its files and assets are copied from, the type it starts from.
    static func sources(in input: [String: Any]) -> Set<String> {
        Set(urls(in: ["files", "from_url", "type_url"].compactMap { input[$0] }.map(HookEvent.text).joined(separator: " ")))
    }

    static func firstURL(in text: String) -> String? {
        text.firstMatch(of: link).map { String($0.output) }
    }

    /// claude.ai/artifact/…, claude.ai/code/artifact/…, claude.ai/public/artifacts/…
    nonisolated(unsafe) private static let link = #/https://claude\.ai/(?:[A-Za-z0-9_-]+/)*artifacts?/[A-Za-z0-9_-]+/#

    /// The page's own title, from its first 64 KB: an HTML `<title>`, or a Markdown file's first heading.
    public static func title(inPage text: String) -> String? {
        if let range = text.range(of: #"(?is)<title[^>]*>(.*?)</title>"#, options: .regularExpression) {
            let title = text[range].replacingOccurrences(of: #"(?is)</?title[^>]*>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? nil : title
        }
        let heading = text.split(separator: "\n").first { $0.hasPrefix("# ") }
        return heading.map { $0.dropFirst(2).trimmingCharacters(in: .whitespaces) }
    }
}
