import Darwin
import Foundation

// Everything HQ reads of Claude Code's own files and processes. None of it is a contract (PLAN.md): each reader is best
// effort, and a format that changes breaks only this file.

/// What the readers share.
enum ClaudeCode {
    /// The last `bytes` of a file as text; nil when it can't be opened.
    static func tail(_ path: String, bytes: Int) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > UInt64(bytes) ? size - UInt64(bytes) : 0)
        return String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
    }

    /// A JSON file's top object; nil when it is missing or isn't one.
    static func object(_ path: String) -> [String: Any]? {
        FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
}

extension Date {
    /// `2026-11-04T16:20:00Z`, with or without fractional seconds.
    init?(iso text: String) {
        guard let date = (try? Self.isoWhole.parse(text)) ?? (try? Self.isoFraction.parse(text)) else { return nil }
        self = date
    }

    private static let isoWhole = Date.ISO8601FormatStyle()
    private static let isoFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}

/// Where a Claude Code process runs, read from the kernel (no `ps`).
public enum ClaudeProcess {
    public struct Info: Sendable, Equatable {
        public var pid: Int32
        public var tty: String?
        public var inGhostty: Bool
    }

    /// The Claude that runs this hook: `CLAUDE_PID`, else the nearest ancestor that is Claude.
    public static func current(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Info? {
        let pid = environment["CLAUDE_PID"].flatMap(Int32.init) ?? ancestors(of: getpid()).first(where: isClaude)
        guard let pid else { return nil }
        return Info(pid: pid, tty: tty(of: pid),
                    inGhostty: ancestors(of: pid).contains { path(of: $0)?.contains("/Ghostty.app/") == true })
    }

    /// True while `pid` is a running Claude: a pid that was reused by something else doesn't count.
    public static func isRunningClaude(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 && isClaude(pid)
    }

    /// Claude Code installs as `…/claude/versions/<version>`, or runs as `claude`.
    static func isClaude(_ pid: Int32) -> Bool {
        guard let path = path(of: pid) else { return false }
        return path.contains("/claude/versions/") || (path as NSString).lastPathComponent == "claude"
    }

    /// Parents up to launchd. Through sysctl, as `ps` does: it also reads root's processes,
    /// like the `login` between Ghostty and the shell.
    static func ancestors(of pid: Int32) -> [Int32] {
        var chain: [Int32] = []
        var current = pid
        while let parent = kernel(current)?.kp_eproc.e_ppid, parent > 1, chain.count < 32 {
            chain.append(parent)
            current = parent
        }
        return chain
    }

    /// True when a Claude runs on `tty`.
    public static func runsClaude(tty: String) -> Bool {
        pids(onTTY: tty).contains(where: isClaude)
    }

    /// The processes whose controlling terminal is `tty` ("/dev/ttys006").
    static func pids(onTTY tty: String) -> [Int32] {
        var device = stat()
        guard stat(tty, &device) == 0 else { return [] }
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_TTY, Int32(device.st_rdev)]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 8)
        size = processes.count * stride
        guard sysctl(&mib, 4, &processes, &size, nil, 0) == 0 else { return [] }
        return processes.prefix(size / stride).map(\.kp_proc.p_pid)
    }

    public static func path(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
    }

    static func tty(of pid: Int32) -> String? {
        guard let device = kernel(pid)?.kp_eproc.e_tdev, device != -1,
              let name = devname(device, mode_t(S_IFCHR)) else { return nil }
        return "/dev/" + String(cString: name)
    }

    private static func kernel(_ pid: Int32) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }
}

/// Claude Code's version: a running Claude's, from where its executable lives (`…/claude/versions/2.1.325`), and the
/// installed one, from where `~/.local/bin/claude` points (T-454).
public enum ClaudeVersion {
    /// The version in an installed Claude's path, or nil.
    public static func inPath(_ path: String) -> String? {
        guard let range = path.range(of: "/claude/versions/") else { return nil }
        let version = path[range.upperBound...].split(separator: "/").first.map(String.init) ?? ""
        return version.first?.isNumber == true ? version : nil
    }

    /// The version a running Claude runs.
    public static func running(_ pid: Int32) -> String? {
        ClaudeProcess.path(of: pid).flatMap(inPath)
    }

    /// The version `claude` starts now: where its link points.
    public static func installed(link: String = NSHomeDirectory() + "/.local/bin/claude") -> String? {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: link) else { return nil }
        return inPath(target)
    }

    /// `a` is older than `b`, number by number: 2.1.99 < 2.1.325.
    public static func isOlder(_ a: String, than b: String) -> Bool {
        let left = a.split(separator: ".").map { Int($0) ?? 0 }, right = b.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(left.count, right.count) {
            let x = index < left.count ? left[index] : 0, y = index < right.count ? right[index] : 0
            if x != y { return x < y }
        }
        return false
    }
}

/// A Claude Code session's model and effort, as `claude --model --effort` takes them and its transcript records them
/// (T-446), and the tokens its context holds (T-475).
public enum ClaudeModel {
    /// The aliases `claude --model` takes, each the latest of its family.
    public static let aliases = ["opus", "sonnet", "haiku", "fable"]
    /// The efforts `claude --effort` takes, lowest first.
    public static let efforts = ["low", "medium", "high", "xhigh", "max"]

    /// "Opus" for an alias or a full name ("claude-opus-5-5", "claude-opus-5-5[1m]"); the name itself when unknown.
    public static func family(_ model: String) -> String {
        let name = model.lowercased()
        return aliases.first { name == $0 || name.contains("-\($0)") || name.hasPrefix($0) }.map(\.capitalized) ?? model
    }

    /// "L", "M", "H", "VH", "Max": short enough for a card.
    public static func shortEffort(_ effort: String) -> String {
        switch effort.lowercased() {
        case "low": "L"
        case "medium": "M"
        case "high": "H"
        case "xhigh": "VH"
        case "max": "Max"
        default: effort
        }
    }

    /// "Low", "Medium", "High", "Very High", "Max": in menus and tooltips.
    public static func effortTitle(_ effort: String) -> String {
        effort.lowercased() == "xhigh" ? "Very High" : effort.capitalized
    }

    /// "450k", "12k", "800": a context's size on a card.
    public static func shortTokens(_ tokens: Int) -> String {
        tokens < 1000 ? "\(tokens)" : "\(Int((Double(tokens) / 1000).rounded()))k"
    }

    /// Claude Code's user settings, where its own model and effort are.
    public static var settingsPath: String {
        (ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude") + "/settings.json"
    }

    /// Claude Code's own model and effort, what a session started without --model or --effort runs on.
    public static func defaults(settings path: String) -> (model: String?, effort: String?) {
        guard let object = ClaudeCode.object(path) else { return (nil, nil) }
        let effort = (object["effortLevel"] as? String).flatMap { efforts.contains($0) ? $0 : nil }
        return ((object["model"] as? String).flatMap { $0.isEmpty ? nil : $0 }, effort)
    }

    /// What the session's last reply ran on, and the tokens its context holds since.
    public struct Usage: Equatable, Sendable {
        public var model: String?
        public var effort: String?
        public var contextTokens: Int?
        /// When the reply was written: a change HQ made after it still holds.
        public var at: Date?

        public init(model: String? = nil, effort: String? = nil, contextTokens: Int? = nil, at: Date? = nil) {
            self.model = model
            self.effort = effort
            self.contextTokens = contextTokens
            self.at = at
        }
    }

    /// The last reply of the main thread in the end of a transcript: its model, its effort, and its input, cache and output
    /// tokens, which the next turn starts from. Nil when the tail has none.
    public static func usage(_ path: String, tail: Int = 262_144) -> Usage? {
        ClaudeCode.tail(path, bytes: tail).flatMap(usage(in:))
    }

    static func usage(in text: String) -> Usage? {
        for line in text.split(separator: "\n").reversed() where line.contains("\"type\":\"assistant\"") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  object["type"] as? String == "assistant", object["isSidechain"] as? Bool != true,
                  let message = object["message"] as? [String: Any] else { continue }
            let tokens = (message["usage"] as? [String: Any]).map { usage in
                ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
                    .compactMap { usage[$0] as? Int }.reduce(0, +)
            }
            // A reply Claude Code made up (an error, an interrupt) says "<synthetic>": the last real one says more.
            guard let model = message["model"] as? String, model != "<synthetic>" else { continue }
            let at = (object["timestamp"] as? String).flatMap { Date(iso: $0) }
            return Usage(model: model, effort: object["effort"] as? String, contextTokens: tokens, at: at)
        }
        return nil
    }
}

/// Claude Code's own record of a running Claude, `~/.claude/sessions/<pid>.json`.
public enum ClaudeSessionFile {
    /// The session the Claude of this record runs now, or nil when the record is missing or says nothing.
    public static func sessionID(_ path: String) -> String? {
        ClaudeCode.object(path)?["sessionId"] as? String
    }

    /// What the Claude of `sessionID` says it does ("busy", "idle", "waiting", "shell"…) and since when, or nil when its record
    /// says nothing.
    public static func status(_ path: String, sessionID: String) -> (status: String, since: Date)? {
        guard let object = ClaudeCode.object(path), let status = object["status"] as? String,
              let millis = (object["statusUpdatedAt"] as? NSNumber)?.doubleValue else { return nil }
        if let id = object["sessionId"] as? String, id != sessionID { return nil }
        return (status, Date(timeIntervalSince1970: millis / 1000))
    }
}

/// Claude Code's background sessions (`claude --bg`): their terminal is the claude daemon's, not Ghostty's.
/// `claude attach <handle>` shows one in a terminal, `claude stop <handle>` ends it, its conversation kept.
public enum BackgroundSession {
    private struct Entry: Decodable {
        var id: String?
        var sessionId: String?
        var kind: String?
    }

    /// The handle of `session` in `claude agents --json`, when it runs in the background.
    public static func handle(of session: String, agents json: Data) -> String? {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: json) else { return nil }
        return entries.first { $0.kind == "background" && $0.sessionId == session }?.id
    }

    public struct Terminal: Sendable, Equatable {
        public var tty: String
        public var title: String

        public init(tty: String, title: String) {
            self.tty = tty
            self.title = title
        }
    }

    /// The terminal that shows a background session: the only one titled with its name that runs Claude (Claude's agent
    /// view titles a tab after the session it shows). Nil when none, or several titled alike.
    public static func terminal(showing name: String, among terminals: [Terminal], runsClaude: (String) -> Bool) -> String? {
        let titled = terminals.filter { title($0.title) == title(name) && runsClaude($0.tty) }
        return titled.count == 1 ? titled[0].tty : nil
    }

    /// A terminal title without the status glyph Claude puts before it ("✳ HQ - Slack").
    public static func title(_ raw: String) -> String {
        String(raw.drop { !$0.isLetter && !$0.isNumber }).trimmingCharacters(in: .whitespaces)
    }
}

/// The background tasks a session's Claude started and that haven't ended (T-830), from its transcript:
/// Claude's /exit asks before it stops them. A launch leaves an id in its tool result (Bash `backgroundTaskId`, Monitor
/// `taskId`, a background Agent's `agentId`); an end leaves a `<task-notification>` with that id, or TaskStop's `task_id`.
public struct BackgroundTasks: Equatable, Sendable {
    /// Launched ids, oldest first.
    public private(set) var launched: [String] = []
    public private(set) var ended: Set<String> = []
    /// Bytes read so far: up to the last whole line.
    public private(set) var offset: UInt64 = 0

    public init() {}

    public var running: Int { launched.count { !ended.contains($0) } }

    /// Reads what the transcript gained since the last read; a file that shrank is read again from its start.
    public mutating func read(path: String) {
        guard let handle = FileHandle(forReadingAtPath: path) else { return }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < offset { self = BackgroundTasks() }
        guard size > offset else { return }
        try? handle.seek(toOffset: offset)
        guard let data = try? handle.read(upToCount: Int(size - offset)) else { return }
        offset += UInt64(read(data))
    }

    /// Reads the whole lines in `data` and returns how many bytes they take.
    @discardableResult
    public mutating func read(_ data: Data) -> Int {
        guard let last = data.lastIndex(of: 0x0A) else { return 0 }
        let whole = data[data.startIndex...last]
        var starts = Set<Int>()
        for marker in Self.markers {
            var from = whole.startIndex
            while let found = whole.range(of: marker, in: from..<whole.endIndex) {
                let start = whole[..<found.lowerBound].lastIndex(of: 0x0A).map { $0 + 1 } ?? whole.startIndex
                starts.insert(start)
                from = whole[found.upperBound...].firstIndex(of: 0x0A) ?? whole.endIndex
            }
        }
        for start in starts.sorted() {
            let end = whole[start...].firstIndex(of: 0x0A) ?? whole.endIndex
            line(whole[start..<end])
        }
        return whole.count
    }

    private static let markers = [#""backgroundTaskId":""#, #""isAsync":true"#, #""taskId":""#, #""task_id":""#, "<task-id>"].map { Data($0.utf8) }

    private mutating func line(_ bytes: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return }
        if let result = object["toolUseResult"] as? [String: Any] {
            if let id = result["backgroundTaskId"] as? String { launch(id) }
            if result["isAsync"] as? Bool == true, let id = result["agentId"] as? String { launch(id) }
            if let id = result["taskId"] as? String, result["timeoutMs"] != nil { launch(id) }
            if let id = result["task_id"] as? String, result["task_type"] != nil { ended.insert(id) }
        }
        // Claude's own words never end a task: only the notifications it receives.
        guard object["type"] as? String != "assistant", let text = String(data: bytes, encoding: .utf8), text.contains("<task-notification>") else { return }
        for piece in text.components(separatedBy: "<task-id>").dropFirst() {
            if let id = piece.components(separatedBy: "</task-id>").first, !id.isEmpty, id.count < 64 { ended.insert(id) }
        }
    }

    /// Its Claude quit, which stops them all: a resume reads on from here.
    public mutating func endAll() {
        ended.formUnion(launched)
    }

    private mutating func launch(_ id: String) {
        if !launched.contains(id) { launched.append(id) }
    }

    /// "1 background task", "2 background tasks".
    public static func phrase(_ count: Int) -> String {
        "\(count) background task\(count == 1 ? "" : "s")"
    }
}

/// When the user stopped the last turn (Esc, Ctrl+C), from the end of a transcript: its last message is Claude Code's
/// "[Request interrupted by user…]". Nil when that line has no time: it can't tell an old interrupt from a new one.
public enum TranscriptInterrupt {
    public static func read(_ path: String, tail: Int = 32_768) -> Date? {
        ClaudeCode.tail(path, bytes: tail).flatMap(read(in:))
    }

    static func read(in text: String) -> Date? {
        for line in text.split(separator: "\n").reversed() where line.contains(#""type":"user""#) || line.contains(#""type":"assistant""#) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let type = object["type"] as? String, type == "user" || type == "assistant" else { continue }
            if object["isSidechain"] as? Bool == true || object["isMeta"] as? Bool == true { continue }
            guard type == "user", let message = object["message"] as? [String: Any] else { return nil }
            let content = message["content"]
            let first = (content as? String) ?? ((content as? [[String: Any]])?.first?["text"] as? String) ?? ""
            guard first.hasPrefix("[Request interrupted by user") else { return nil }
            return (object["timestamp"] as? String).flatMap { Date(iso: $0) }
        }
        return nil
    }
}

/// A session's titles, from its transcript: the user's /rename (`custom-title`) and Claude's own (`ai-title`).
public enum TranscriptTitle {
    public struct Titles: Equatable, Sendable {
        public var renamed: String?
        public var claude: String?

        public init(renamed: String? = nil, claude: String? = nil) {
            self.renamed = renamed
            self.claude = claude
        }
    }

    /// The titles in the end of the transcript.
    public static func read(_ path: String, tail: Int = 65_536) -> Titles {
        ClaudeCode.tail(path, bytes: tail).map(read(in:)) ?? Titles()
    }

    static func read(in text: String) -> Titles {
        var titles = Titles()
        for line in text.split(separator: "\n") where line.contains("-title\"") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            switch object["type"] as? String {
            case "custom-title": titles.renamed = object["customTitle"] as? String ?? titles.renamed
            case "ai-title": titles.claude = object["aiTitle"] as? String ?? titles.claude
            default: break
            }
        }
        return titles
    }

    /// The last /rename anywhere in the transcript, however long ago.
    public static func lastRename(_ path: String) -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return nil }
        let marker = Data("\"custom-title\"".utf8)
        var end = data.endIndex
        while let found = data.range(of: marker, options: .backwards, in: data.startIndex..<end) {
            let start = data[..<found.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? data.startIndex
            let stop = data[found.upperBound...].firstIndex(of: 10) ?? data.endIndex
            if let object = try? JSONSerialization.jsonObject(with: data[start..<stop]) as? [String: Any],
               object["type"] as? String == "custom-title", let title = object["customTitle"] as? String {
                return title
            }
            end = found.lowerBound
        }
        return nil
    }
}
