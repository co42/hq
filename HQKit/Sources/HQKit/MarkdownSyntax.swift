import Foundation

/// The markdown the editor styles and the viewer draws, read the same way by both: code fences, list items, task boxes,
/// task keys and highlights.
public enum MarkdownSyntax {
    /// A line's part in a code block.
    public enum FenceLine: Sendable, Equatable { case open, code, close }

    /// Follows code fences line by line, as the viewer's parser does: ```` ``` ```` or `~~~` opens one, and only a line of
    /// the same mark, at least as long, closes it.
    public struct Fences: Sendable {
        private var mark: String?

        public init() {}

        /// Inside a code block after the lines so far.
        public var inCode: Bool { mark != nil }

        /// The line's part in a code block, nil outside one.
        public mutating func line(_ line: some StringProtocol) -> FenceLine? {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let mark {
                guard let close = Self.fence(trimmed), close.first == mark.first, close.count >= mark.count,
                      trimmed.dropFirst(close.count).allSatisfy(\.isWhitespace) else { return .code }
                self.mark = nil
                return .close
            }
            mark = Self.fence(trimmed)
            return mark == nil ? nil : .open
        }

        /// A line in a code block, or one that opens or closes it.
        public mutating func isCode(_ line: some StringProtocol) -> Bool { self.line(line) != nil }

        /// The fence a trimmed line starts with: three or more of ```` ` ```` or `~`, a backtick fence's words without one.
        static func fence(_ trimmed: String) -> String? {
            guard let first = trimmed.first, first == "`" || first == "~" else { return nil }
            let run = trimmed.prefix { $0 == first }
            guard run.count >= 3, first == "~" || !trimmed.dropFirst(run.count).contains("`") else { return nil }
            return String(run)
        }
    }

    /// Each line's part in a code block, in order, with its range without and with its line break.
    public static func fenceLines(_ text: NSString) -> [(contents: NSRange, enclosing: NSRange, line: FenceLine?)] {
        var fences = Fences()
        var lines: [(NSRange, NSRange, FenceLine?)] = []
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byLines) { line, contents, enclosing, _ in
            lines.append((contents, enclosing, fences.line(line ?? "")))
        }
        return lines
    }

    /// The line at a location is inside a code block, its fences included.
    public static func inFence(_ text: NSString, at location: Int) -> Bool {
        var fences = Fences()
        var found: Bool?
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byLines) { line, _, enclosing, stop in
            let part = fences.line(line ?? "")
            guard NSMaxRange(enclosing) > location else { return }
            found = part != nil
            stop.pointee = true
        }
        // The empty line after the last line break.
        return found ?? fences.inCode
    }

    private static func pattern(_ text: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: text, options: [.anchorsMatchLines])
    }

    /// A list item's start: its indent (1), its bullet (2) or number (3) and `.` or `)` (4), the spaces after (5), and a
    /// task's box with the spaces after it (6).
    public static let listItem = pattern(#"^([ \t]*)(?:([-*+])|(\d{1,9})([.)]))([ \t]+)(\[[ xX]\][ \t]+)?"#)

    /// A quote's marks (1) and its text (2).
    public static let quote = pattern(#"^([ \t]*>[ \t]?)(.*)$"#)

    /// A task list item, also in a quote, as the viewer draws one: its marks (1), the box's one character (2) and its words
    /// (3). A box with no words after it is no task.
    public static let task = pattern(#"^((?:[ \t]*>)*[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+)\[([ xX])\][ \t]+(\S.*)$"#)

    /// The `[ ]` or `[x]` of the task on a line, outside code: nil when the line is none.
    public static func taskBox(_ text: NSString, line: NSRange) -> NSRange? {
        guard !inFence(text, at: line.location), let match = task.firstMatch(in: text as String, range: line) else { return nil }
        return NSRange(location: match.range(at: 2).location - 1, length: 3)
    }

    /// `T-12` as a word: not in an address (`/T-12`), a link's words or address (`[T-12]`, `(…T-12)`), or another word; its
    /// number (1).
    public static let taskKey = pattern(#"(?<![\w\[/#:.=-])T-(\d+)\b(?![\]\w-])"#)

    /// `owner/repo#43` as a word: not in an address or a link's words or address; its owner (1), repository (2) and number
    /// (3). GitHub sends a PR's number on to its page.
    public static let gitHubReference = pattern(#"(?<![\w\[/#:.=@-])([A-Za-z0-9][A-Za-z0-9-]*)/([A-Za-z0-9._-]+)#(\d+)\b(?![\]\w-])"#)

    /// `==words==`: the marks (1, 3) and the words (2).
    public static let highlight = pattern(#"(==)(?=\S)([^\n=]*?\S)(==)"#)
}
