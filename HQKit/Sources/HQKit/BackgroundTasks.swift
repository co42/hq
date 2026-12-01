import Foundation

/// The background tasks a session's Claude started and that haven't ended (T-830), from its transcript, best effort:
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
