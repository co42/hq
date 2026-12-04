import Foundation

/// One part of a markdown text changed, every other byte kept: a `##` section, an exact text, a checkbox.
public enum PartialEdit {
    /// A checklist item: its line in the text, its box, its words.
    public struct Box: Sendable {
        public var line: Int
        public var checked: Bool
        public var text: String
    }

    /// What `tick` did: the new text, the item, whether its box changed, and the tally after.
    public struct Tick: Sendable {
        public var source: String
        public var item: String
        public var changed: Bool
        public var done: Int
        public var total: Int
    }

    // MARK: Sections

    /// `task edit`'s and `file write`'s flags: a whole text, one section, one exact text, an addition at the end, or an
    /// emptying. One rule for both commands.
    public struct Request: Sendable {
        public var body: String?
        public var section: String?
        public var replace: String?
        public var with: String?
        public var clear = false
        public var append = false

        public init(body: String? = nil, section: String? = nil, replace: String? = nil, with: String? = nil, clear: Bool = false, append: Bool = false) {
            (self.body, self.section, self.replace, self.with, self.clear, self.append) = (body, section, replace, with, clear, append)
        }

        /// It writes the whole text: --body alone, or --clear without --section.
        public var isWhole: Bool { section == nil && replace == nil && !append && (body != nil || clear) }

        /// The new text, or nil when it asks for no change of the text; `what` names it in a refusal: "T-12's description".
        public func apply(to source: String, what: String) throws -> String? {
            guard section == nil || replace == nil else { throw AgentError.usage("--section or --replace: one at a time") }
            guard with == nil || replace != nil else { throw AgentError.usage("--with goes with --replace \"the text to change\"") }
            if append, section != nil || replace != nil || clear {
                throw AgentError.usage("--append adds --body at the end: leave out --section, --replace and --clear")
            }
            if clear {
                guard body == nil, replace == nil else { throw AgentError.usage("--clear empties: leave out --body and --replace") }
                return try section.map { try PartialEdit.removing($0, from: source, what: what) } ?? ""
            }
            if let section {
                guard let body else { throw AgentError.usage("--section \(section) needs --body: the section's new text (- reads stdin)") }
                return try PartialEdit.section(section, in: source, with: body)
            }
            if let replace {
                guard body == nil else { throw AgentError.usage("--replace changes one text and --body all of it: one at a time") }
                guard let with else { throw AgentError.usage("--replace needs --with: what it becomes (\"\" removes it)") }
                return try PartialEdit.replace(replace, with: with, in: source, what: what)
            }
            guard let body else {
                if append { throw AgentError.usage("--append needs --body: the text to add (- reads stdin)") }
                return nil
            }
            guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AgentError.usage("--body is empty: give the text (- reads stdin), or empty it on purpose with --clear")
            }
            if append { return source.trimmingCharacters(in: .newlines) + "\n\n" + body.trimmingCharacters(in: .newlines) + "\n" }
            return body
        }
    }

    /// The section under the heading called `name` (any level, up to the next heading as high) replaced by `text`, its
    /// heading kept; added at the end as a `##` section when there's none. An empty text is refused: `removing` takes one out.
    public static func section(_ name: String, in source: String, with text: String) throws -> String {
        let wanted = key(name)
        var body = text.trimmingCharacters(in: .newlines)
        // A text that starts with the section's own heading doesn't get it twice.
        if let first = body.components(separatedBy: "\n").first, let heading = heading(first), key(heading.title) == wanted {
            body = String(body.dropFirst(first.count)).trimmingCharacters(in: .newlines)
        }
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AgentError.usage("the text for “\(name)” is empty: give it with --body (- reads stdin), or take the section out with --clear")
        }
        var lines = source.components(separatedBy: "\n")
        let headings = headings(lines)
        guard let start = headings.first(where: { key($0.title) == wanted }) else {
            let kept = source.trimmingCharacters(in: .newlines)
            let title = name.trimmingCharacters(in: .whitespaces)
            return kept + (kept.isEmpty ? "" : "\n\n") + "## \(title)\n" + body + (source.hasSuffix("\n") ? "\n" : "")
        }
        let end = headings.first { $0.line > start.line && $0.level <= start.level }?.line
        var replacement = body.isEmpty ? [] : body.components(separatedBy: "\n")
        if end != nil { replacement.append("") }
        lines.replaceSubrange(start.line + 1 ..< (end ?? lines.count), with: replacement)
        var result = lines.joined(separator: "\n")
        if end == nil, source.hasSuffix("\n") { result += "\n" }
        return result
    }

    /// The text without the section called `name`, its heading included.
    public static func removing(_ name: String, from source: String, what: String) throws -> String {
        var lines = source.components(separatedBy: "\n")
        let headings = headings(lines)
        guard let start = headings.first(where: { key($0.title) == key(name) }) else {
            let names = headings.map(\.title).joined(separator: ", ")
            throw AgentError.notFound("\(what) has no section “\(name)”" + (names.isEmpty ? "" : ". Its sections: \(names)"))
        }
        let end = headings.first { $0.line > start.line && $0.level <= start.level }?.line ?? lines.count
        lines.removeSubrange(start.line ..< end)
        var result = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
        if source.hasSuffix("\n"), !result.isEmpty { result += "\n" }
        return result
    }

    /// The headings outside code blocks: line, level, title.
    public static func headings(_ lines: [String]) -> [(line: Int, level: Int, title: String)] {
        var found: [(line: Int, level: Int, title: String)] = []
        var fence: String?
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            for mark in ["```", "~~~"] where trimmed.hasPrefix(mark) {
                fence = fence == nil ? mark : (fence == mark ? nil : fence)
            }
            guard fence == nil, !trimmed.hasPrefix("```"), !trimmed.hasPrefix("~~~"), let heading = heading(line) else { continue }
            found.append((index, heading.level, heading.title))
        }
        return found
    }

    private static func heading(_ line: String) -> (level: Int, title: String)? {
        guard let match = line.firstMatch(of: /^(#{1,6})[ \t]+(.+?)[ \t#]*$/) else { return nil }
        return (match.output.1.count, String(match.output.2))
    }

    /// `Done when`, `done when:` and `DONE WHEN` are one section.
    private static func key(_ title: String) -> String {
        var text = title.trimmingCharacters(in: .whitespaces).lowercased()
        if text.hasSuffix(":") { text.removeLast() }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: Exact text

    /// `old` replaced by `new`, when `old` is in the text exactly once.
    public static func replace(_ old: String, with new: String, in source: String, what: String) throws -> String {
        guard !old.isEmpty else { throw AgentError.usage("--replace is empty: give the exact text to change") }
        let count = source.components(separatedBy: old).count - 1
        if count == 0 {
            throw AgentError.notFound("\(what) has no “\(short(old))”: --replace takes the text exactly as it is, marks and spaces included")
        }
        guard count == 1 else {
            throw AgentError.usage("“\(short(old))” is in \(what) \(count) times: give more of the text around it, so it matches once")
        }
        return source.replacingOccurrences(of: old, with: new)
    }

    private static func short(_ text: String) -> String {
        let line = text.replacingOccurrences(of: "\n", with: "⏎")
        return line.count > 60 ? line.prefix(60) + "…" : line
    }

    // MARK: Checkboxes

    /// The text's checklist items outside code, in order.
    public static func boxes(_ source: String) -> [Box] {
        let lines = source.components(separatedBy: "\n")
        return Markdown.taskLines(source).compactMap { index in
            guard let match = lines[index].firstMatch(of: /^(?:\s*>)*\s*(?:[-*+]|\d+[.)])[ \t]+\[([ xX])\][ \t]+(.*)$/) else { return nil }
            return Box(line: index, checked: match.output.1 != " ", text: String(match.output.2).trimmingCharacters(in: .whitespaces))
        }
    }

    /// The one item whose words start with `start` ticked, or cleared.
    public static func tick(_ start: String, in source: String, checked: Bool, what: String) throws -> Tick {
        let wanted = fold(start.replacing(/^\s*(?:[-*+]|\d+[.)])\s+\[[ xX]\]\s+/, with: ""))
        guard !wanted.isEmpty else { throw AgentError.usage("give the start of the item's text: hq task tick T-12 \"At most 3 attempts\"") }
        let all = boxes(source)
        guard !all.isEmpty else { throw AgentError.notFound("\(what) has no checklist: no `- [ ]` line in its description") }
        var found = all.filter { fold($0.text) == wanted }
        if found.isEmpty { found = all.filter { fold($0.text).hasPrefix(wanted) || fold(Markdown.firstLine($0.text)).hasPrefix(wanted) } }
        let listed = all.map { "[\($0.checked ? "x" : " ")] \($0.text)" }.joined(separator: "; ")
        guard found.count == 1, let box = found.first else {
            if found.isEmpty { throw AgentError.notFound("no item of \(what) starts with “\(start)”. Its items: \(listed)") }
            throw AgentError.usage("“\(start)” starts \(found.count) items of \(what): give more of its text. Its items: \(listed)")
        }
        var lines = source.components(separatedBy: "\n")
        let changed = box.checked != checked
        if changed, let match = lines[box.line].firstMatch(of: /\[[ xX]\]/) {
            lines[box.line].replaceSubrange(match.range, with: checked ? "[x]" : "[ ]")
        }
        let done = all.filter(\.checked).count + (changed ? (checked ? 1 : -1) : 0)
        return Tick(source: lines.joined(separator: "\n"), item: box.text, changed: changed, done: done, total: all.count)
    }

    /// Lowercased, spaces folded: what two item texts are compared on.
    private static func fold(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
