import Foundation

/// A session's transcript read on as Claude writes it (T-1074): only whole lines, each once, folded into its facts. A file
/// that shrank was rewritten: it is read again from its start. HQFiles reads it from the disk.
public struct TranscriptReader: Equatable, Sendable {
    /// The file it reads.
    public private(set) var path: String?
    public private(set) var facts = TranscriptFacts()
    /// Bytes read so far: up to the last whole line.
    public private(set) var offset: UInt64 = 0

    public init(path: String? = nil) {
        self.path = path
    }

    /// Where to read on in a transcript now `size` bytes long: from its start when it shrank, nil when it gained nothing.
    public mutating func next(size: UInt64) -> UInt64? {
        if size < offset { self = TranscriptReader(path: path) }
        return size > offset ? offset : nil
    }

    /// What the transcript holds from `offset` on: its whole lines fold in, a line cut short waits for the next read.
    public mutating func take(_ data: Data) {
        guard let last = data.lastIndex(of: 0x0A) else { return }
        let whole = data[data.startIndex...last]
        facts.fold(whole)
        offset += UInt64(whole.count)
    }

    /// Its Claude quit, which stops every background task: a resume reads on from here.
    public mutating func ended() {
        facts.tasks.endAll()
    }
}

/// What a transcript says, from its lines: titles, the last reply's model and context, an interrupt, background tasks.
/// Claude Code's format is internal: a line it can't read is skipped (PLAN.md).
public struct TranscriptFacts: Equatable, Sendable {
    /// The user's last /rename (`custom-title`), however long ago.
    public var renamed: String?
    /// Claude's own last title (`ai-title`).
    public var title: String?
    /// What the last reply of the main thread ran on, a later /effort over it, and the tokens its context holds since.
    public var usage: ClaudeModel.Usage?
    /// When the user stopped the last turn (Esc, Ctrl+C): the last message is Claude Code's "[Request interrupted by
    /// user…]". Nil when it isn't, or when that line has no time: it can't tell an old interrupt from a new one.
    public var interrupt: Date?
    public var tasks = BackgroundTasks()

    public init() {}

    /// Folds whole lines in, after those read before.
    public mutating func fold(_ lines: Data) {
        for line in Self.lines(lines, containing: Self.titleMarker) { title(line) }
        tasks.fold(lines)
        let reply = Self.lastUsage(in: lines)
        if let reply { usage = reply.usage }
        if let set = Self.lastEffortSet(in: lines), reply.map({ set.line > $0.line }) ?? true {
            var now = usage ?? ClaudeModel.Usage()
            (now.effort, now.at) = (set.effort, set.at)
            usage = now
        }
        if let turn = Self.lastTurn(in: lines) { interrupt = turn }
    }

    private static let titleMarker = Data(#"-title""#.utf8)
    private static let userMarker = Data(#""type":"user""#.utf8)
    private static let assistantMarker = Data(#""type":"assistant""#.utf8)
    private static let effortPrefix = "<local-command-stdout>Set effort level to "
    private static let effortMarker = Data(effortPrefix.utf8)

    private mutating func title(_ line: Data) {
        guard let object = Self.object(line) else { return }
        switch object["type"] as? String {
        case "custom-title": renamed = object["customTitle"] as? String ?? renamed
        case "ai-title": title = object["aiTitle"] as? String ?? title
        default: break
        }
    }

    /// The last reply of the main thread: its model, effort, and its input, cache and output tokens, which the next turn
    /// starts from. A reply Claude Code made up (an error, an interrupt) says "<synthetic>": the last real one says more.
    static func lastUsage(in lines: Data) -> (usage: ClaudeModel.Usage, line: Data.Index)? {
        var end = lines.endIndex
        while let found = lines.range(of: assistantMarker, options: .backwards, in: lines.startIndex..<end) {
            let line = Self.line(lines, around: found.lowerBound)
            end = line.startIndex
            guard let object = object(line), object["type"] as? String == "assistant", object["isSidechain"] as? Bool != true,
                  let message = object["message"] as? [String: Any],
                  let model = message["model"] as? String, model != "<synthetic>" else { continue }
            let tokens = (message["usage"] as? [String: Any]).map { usage in
                ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
                    .compactMap { usage[$0] as? Int }.reduce(0, +)
            }
            let at = (object["timestamp"] as? String).flatMap { Date(iso: $0) }
            return (ClaudeModel.Usage(model: model, effort: object["effort"] as? String, contextTokens: tokens, at: at), line.startIndex)
        }
        return nil
    }

    /// The last /effort of the main thread, from the answer Claude Code writes at once: "Set effort level to high …".
    static func lastEffortSet(in lines: Data) -> (effort: String, at: Date?, line: Data.Index)? {
        var end = lines.endIndex
        while let found = lines.range(of: effortMarker, options: .backwards, in: lines.startIndex..<end) {
            let line = Self.line(lines, around: found.lowerBound)
            end = line.startIndex
            guard let object = object(line), object["type"] as? String == "user", object["isSidechain"] as? Bool != true,
                  let content = (object["message"] as? [String: Any])?["content"] as? String, content.hasPrefix(effortPrefix),
                  let effort = content.dropFirst(effortPrefix.count).split(separator: " ").first.map(String.init),
                  ClaudeModel.efforts.contains(effort) else { continue }
            return (effort, (object["timestamp"] as? String).flatMap { Date(iso: $0) }, line.startIndex)
        }
        return nil
    }

    /// What the last message of the main thread says of an interrupt: nil when these lines hold no message, else its time
    /// when it is the user's interrupt, none when it isn't.
    static func lastTurn(in lines: Data) -> Date?? {
        var end = lines.endIndex
        while true {
            let found = [userMarker, assistantMarker].compactMap { lines.range(of: $0, options: .backwards, in: lines.startIndex..<end) }
                .max { $0.lowerBound < $1.lowerBound }
            guard let found else { return nil }
            let line = Self.line(lines, around: found.lowerBound)
            end = line.startIndex
            guard let object = object(line), let type = object["type"] as? String, type == "user" || type == "assistant" else { continue }
            if object["isSidechain"] as? Bool == true || object["isMeta"] as? Bool == true { continue }
            guard type == "user", let message = object["message"] as? [String: Any] else { return .some(nil) }
            let content = message["content"]
            let first = (content as? String) ?? ((content as? [[String: Any]])?.first?["text"] as? String) ?? ""
            guard first.hasPrefix("[Request interrupted by user") else { return .some(nil) }
            return .some((object["timestamp"] as? String).flatMap { Date(iso: $0) })
        }
    }

    /// The lines that hold `marker`, in order, each once.
    static func lines(_ lines: Data, containing marker: Data) -> [Data] {
        var found: [Data] = []
        var from = lines.startIndex
        while let hit = lines.range(of: marker, in: from..<lines.endIndex) {
            let line = Self.line(lines, around: hit.lowerBound)
            found.append(line)
            from = line.endIndex
        }
        return found
    }

    /// The line around `index`, without its newline.
    static func line(_ lines: Data, around index: Data.Index) -> Data {
        let start = lines[..<index].lastIndex(of: 0x0A).map { $0 + 1 } ?? lines.startIndex
        let end = lines[index...].firstIndex(of: 0x0A) ?? lines.endIndex
        return lines[start..<end]
    }

    static func object(_ line: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: line) as? [String: Any]
    }
}
