import Foundation

/// What the editor's list completes: an HQ file's `[[name]]` or a task's `T-12` (T-368 item 6).
public enum MarkdownCompletion: Sendable { case note, task }

/// The markdown editor's typing rules as edits of its text: Return continues a list, Tab nests it, a mark typed over a
/// selection wraps it, ⌘B ⌘I ⌘K, an address pasted over words, and what `[[` and `T-` complete.
public enum MarkdownTyping {
    /// One change to the text: what replaces `range`, and the selection after it.
    public struct Edit: Sendable, Equatable {
        public var range: NSRange
        public var text: String
        public var selection: NSRange

        public init(range: NSRange, text: String, selection: NSRange) {
            self.range = range
            self.text = text
            self.selection = selection
        }

        /// It changes nothing.
        public var isEmpty: Bool { range.length == 0 && text.isEmpty }

        /// The text with the edit made.
        public func applied(to text: String) -> String { (text as NSString).replacingCharacters(in: range, with: self.text) }
    }

    /// Return continues the list item (`-`, `1.` counting up, `- [ ]`) or quote the caret is in; on an empty one it ends
    /// the list: its marker goes, the line stays. Nil off a list, in code, or with the caret in the marker.
    public static func newline(_ text: NSString, selection: NSRange) -> Edit? {
        guard selection.length == 0 else { return nil }
        let line = contents(text.lineRange(for: NSRange(location: selection.location, length: 0)), in: text)
        guard !MarkdownSyntax.inFence(text, at: line.location) else { return nil }
        let next: String
        let prefixEnd: Int
        if let match = MarkdownSyntax.listItem.firstMatch(in: text as String, range: line) {
            prefixEnd = NSMaxRange(match.range)
            let marker = match.range(at: 2).location != NSNotFound ? text.substring(with: match.range(at: 2))
                : "\((Int(text.substring(with: match.range(at: 3))) ?? 0) + 1)\(text.substring(with: match.range(at: 4)))"
            next = text.substring(with: match.range(at: 1)) + marker + text.substring(with: match.range(at: 5))
                + (match.range(at: 6).location != NSNotFound ? "[ ] " : "")
        } else if let match = MarkdownSyntax.quote.firstMatch(in: text as String, range: line) {
            prefixEnd = NSMaxRange(match.range(at: 1))
            next = text.substring(with: match.range(at: 1))
        } else {
            return nil
        }
        guard selection.location >= prefixEnd else { return nil }
        if text.substring(with: NSRange(location: prefixEnd, length: NSMaxRange(line) - prefixEnd)).trimmingCharacters(in: .whitespaces).isEmpty {
            return Edit(range: line, text: "", selection: NSRange(location: line.location, length: 0))
        }
        let inserted = "\n" + next
        return Edit(range: selection, text: inserted, selection: NSRange(location: selection.location + (inserted as NSString).length, length: 0))
    }

    /// Tab nests the list item the selection starts in under the one before, ⇧Tab (`out`) takes it back out, by its
    /// marker's width; the selection moves with the text. Nil off a list or in code; an empty edit when there's nothing to
    /// take out.
    public static func indent(_ text: NSString, selection: NSRange, out: Bool) -> Edit? {
        let line = contents(text.lineRange(for: NSRange(location: selection.location, length: 0)), in: text)
        guard !MarkdownSyntax.inFence(text, at: line.location),
              let match = MarkdownSyntax.listItem.firstMatch(in: text as String, range: line) else { return nil }
        let width = match.range(at: 2).location != NSNotFound ? 2 : match.range(at: 3).length + 2
        guard out else {
            return Edit(range: NSRange(location: line.location, length: 0), text: String(repeating: " ", count: width),
                        selection: NSRange(location: selection.location + width, length: selection.length))
        }
        let leading = text.substring(with: match.range(at: 1))
        let removed = leading.hasPrefix("\t") ? 1 : min(leading.prefix { $0 == " " }.count, width)
        return Edit(range: NSRange(location: line.location, length: removed), text: "",
                    selection: NSRange(location: max(selection.location - removed, line.location), length: selection.length))
    }

    /// What a typed mark wraps a selection in.
    public static let pairs = ["`": "`", "*": "*", "_": "_", "~": "~", "[": "]", "(": ")", "\"": "\""]

    /// A pair's opening mark typed over a selection wraps it, the words still selected: again doubles it, `**bold**`,
    /// `[[link]]` (T-368 item 6). Nil with nothing selected, or for any other text: what's typed is what you get.
    public static func pair(_ typed: String, _ text: NSString, selection: NSRange) -> Edit? {
        guard selection.length > 0, let close = pairs[typed] else { return nil }
        return Edit(range: selection, text: typed + text.substring(with: selection) + close,
                    selection: NSRange(location: selection.location + (typed as NSString).length, length: selection.length))
    }

    /// ⌘B, ⌘I: the selection between the marks, or out of them when they're already there; the words stay selected.
    public static func wrap(_ mark: String, _ text: NSString, selection: NSRange) -> Edit {
        let width = (mark as NSString).length
        let words = text.substring(with: selection)
        if selection.location >= width, NSMaxRange(selection) + width <= text.length,
           text.substring(with: NSRange(location: selection.location - width, length: width)) == mark,
           text.substring(with: NSRange(location: NSMaxRange(selection), length: width)) == mark {
            let outer = NSRange(location: selection.location - width, length: selection.length + width * 2)
            return Edit(range: outer, text: words, selection: NSRange(location: outer.location, length: selection.length))
        }
        return Edit(range: selection, text: mark + words + mark, selection: NSRange(location: selection.location + width, length: selection.length))
    }

    /// ⌘K: the selection as a link's words, to `url` when there's one; the caret where the rest goes: in the brackets with
    /// no words, in the parentheses with no address, else after the link.
    public static func link(_ text: NSString, selection: NSRange, url: String?) -> Edit {
        let words = text.substring(with: selection)
        let inserted = "[\(words)](\(url ?? ""))"
        let caret = words.isEmpty ? selection.location + 1 : selection.location + (inserted as NSString).length - (url == nil ? 1 : 0)
        return Edit(range: selection, text: inserted, selection: NSRange(location: caret, length: 0))
    }

    /// An address pasted over words on one line links them; nil for any other paste.
    public static func pasteLink(_ url: String?, _ text: NSString, selection: NSRange) -> Edit? {
        let words = text.substring(with: selection)
        guard let url, selection.length > 0, !words.contains("\n") else { return nil }
        let inserted = "[\(words)](\(url))"
        return Edit(range: selection, text: inserted, selection: NSRange(location: selection.location + (inserted as NSString).length, length: 0))
    }

    /// A copied text when it's one web address.
    public static func webAddress(_ copied: String?) -> String? {
        guard let text = copied?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              !text.contains(where: \.isWhitespace), let url = URL(string: text),
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return text
    }

    /// What the caret completes: the words after an open `[[` on its line, or a `T-` word, with their range.
    public static func completion(_ text: NSString, selection: NSRange) -> (MarkdownCompletion, NSRange)? {
        guard selection.length == 0 else { return nil }
        let line = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let before = text.substring(with: NSRange(location: line.location, length: selection.location - line.location)) as NSString
        let open = before.range(of: "[[", options: .backwards)
        if open.location != NSNotFound {
            let words = before.substring(from: NSMaxRange(open))
            if !words.contains("]") { return (.note, NSRange(location: line.location + NSMaxRange(open), length: (words as NSString).length)) }
        }
        let word = before.range(of: #"(?:^|(?<=[\s(]))T-\w*$"#, options: .regularExpression)
        if word.location != NSNotFound { return (.task, NSRange(location: line.location + word.location, length: word.length)) }
        return nil
    }

    /// A line's range without its line break.
    private static func contents(_ line: NSRange, in text: NSString) -> NSRange {
        var range = line
        while range.length > 0, [10, 13].contains(text.character(at: NSMaxRange(range) - 1)) { range.length -= 1 }
        return range
    }
}
