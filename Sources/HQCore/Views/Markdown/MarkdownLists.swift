import AppKit
import HQKit
import SwiftUI

/// Lists as the user types them: Return continues the item (`-`, `1.`, `- [ ]`, `>`), on an empty one it ends the list;
/// Tab nests the item under the one before, ⇧Tab takes it back out.
@MainActor
enum MarkdownLists {
    static func continueList(in view: NSTextView) -> Bool {
        let text = view.string as NSString
        let caret = view.selectedRange()
        guard caret.length == 0 else { return false }
        let line = content(of: text.lineRange(for: NSRange(location: caret.location, length: 0)), in: text)
        guard !MarkdownSyntax.inFence(text, at: line.location) else { return false }
        let next: String
        let prefixEnd: Int
        if let match = MarkdownSyntax.listItem.firstMatch(in: view.string, range: line) {
            prefixEnd = NSMaxRange(match.range)
            let indent = text.substring(with: match.range(at: 1))
            let spacing = text.substring(with: match.range(at: 5))
            let marker = match.range(at: 2).location != NSNotFound ? text.substring(with: match.range(at: 2))
                : "\((Int(text.substring(with: match.range(at: 3))) ?? 0) + 1)\(text.substring(with: match.range(at: 4)))"
            next = indent + marker + spacing + (match.range(at: 6).location != NSNotFound ? "[ ] " : "")
        } else if let match = MarkdownSyntax.quote.firstMatch(in: view.string, range: line) {
            prefixEnd = NSMaxRange(match.range(at: 1))
            next = text.substring(with: match.range(at: 1))
        } else {
            return false
        }
        guard caret.location >= prefixEnd else { return false }
        if text.substring(with: NSRange(location: prefixEnd, length: NSMaxRange(line) - prefixEnd)).trimmingCharacters(in: .whitespaces).isEmpty {
            // An empty item ends the list: its marker goes, the line stays.
            view.insertText("", replacementRange: line)
            return true
        }
        view.insertText("\n" + next, replacementRange: caret)
        return true
    }

    /// Tab and ⇧Tab on a list line nest it or take it out, by its marker's width; elsewhere they do what they did.
    static func indent(in view: NSTextView, out: Bool) -> Bool {
        let text = view.string as NSString
        let selection = view.selectedRange()
        let line = content(of: text.lineRange(for: NSRange(location: selection.location, length: 0)), in: text)
        guard !MarkdownSyntax.inFence(text, at: line.location),
              let match = MarkdownSyntax.listItem.firstMatch(in: view.string, range: line) else { return false }
        let width = match.range(at: 2).location != NSNotFound ? 2 : match.range(at: 3).length + 2
        let leading = text.substring(with: match.range(at: 1))
        if out {
            let removed = leading.hasPrefix("\t") ? 1 : min(leading.prefix { $0 == " " }.count, width)
            guard removed > 0 else { return true }
            view.insertText("", replacementRange: NSRange(location: line.location, length: removed))
            view.setSelectedRange(NSRange(location: max(selection.location - removed, line.location), length: selection.length))
        } else {
            view.insertText(String(repeating: " ", count: width), replacementRange: NSRange(location: line.location, length: 0))
            view.setSelectedRange(NSRange(location: selection.location + width, length: selection.length))
        }
        return true
    }

    /// A line's range without its line break.
    private static func content(of line: NSRange, in text: NSString) -> NSRange {
        var range = line
        while range.length > 0, [10, 13].contains(text.character(at: NSMaxRange(range) - 1)) { range.length -= 1 }
        return range
    }
}
