import Foundation

/// When the user stopped the last turn (Esc, Ctrl+C), read best effort from the end of a transcript:
/// its last message is Claude Code's "[Request interrupted by user…]". The format is internal to Claude Code.
public enum TranscriptInterrupt {
    public static func read(_ path: String, tail: Int = 32_768) -> Date? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > UInt64(tail) ? size - UInt64(tail) : 0)
        let text = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
        for line in text.split(separator: "\n").reversed() where line.contains(#""type":"user""#) || line.contains(#""type":"assistant""#) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let type = object["type"] as? String, type == "user" || type == "assistant" else { continue }
            if object["isSidechain"] as? Bool == true || object["isMeta"] as? Bool == true { continue }
            guard type == "user", let message = object["message"] as? [String: Any] else { return nil }
            let content = message["content"]
            let first = (content as? String) ?? ((content as? [[String: Any]])?.first?["text"] as? String) ?? ""
            guard first.hasPrefix("[Request interrupted by user") else { return nil }
            return (object["timestamp"] as? String).flatMap(Self.date) ?? .now
        }
        return nil
    }

    private static func date(_ text: String) -> Date? {
        (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
    }
}

/// Claude Code's own record of a running Claude, `~/.claude/sessions/<pid>.json`, read best effort: the format is internal.
public enum ClaudeSessionFile {
    /// The session the Claude of this record runs now, or nil when the record is missing or says nothing.
    public static func sessionID(_ path: String) -> String? {
        guard let data = FileManager.default.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object["sessionId"] as? String
    }

    /// What the Claude of `sessionID` says it does ("busy", "idle", "waiting", "shell"…) and since when, or nil when its record
    /// says nothing.
    public static func status(_ path: String, sessionID: String) -> (status: String, since: Date)? {
        guard let data = FileManager.default.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = object["status"] as? String, let millis = (object["statusUpdatedAt"] as? NSNumber)?.doubleValue else { return nil }
        if let id = object["sessionId"] as? String, id != sessionID { return nil }
        return (status, Date(timeIntervalSince1970: millis / 1000))
    }
}

/// A session's titles, read best effort from its transcript: the user's /rename (`custom-title`) and Claude's own
/// (`ai-title`). The format is internal to Claude Code.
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
        guard let handle = FileHandle(forReadingAtPath: path) else { return Titles() }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > UInt64(tail) ? size - UInt64(tail) : 0)
        let text = String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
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
