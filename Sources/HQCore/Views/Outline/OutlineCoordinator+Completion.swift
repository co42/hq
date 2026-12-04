import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Completion

    /// Typing after `#` in a title lists the statuses, projects and tags that start so.
    func controlTextDidChange(_ notification: Notification) {
        guard !completing, !deleting, let control = notification.object as? NSTextField, control is TitleField,
              let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView, Self.hashWord(in: editor) != nil else {
            deleting = false
            return
        }
        completing = true
        editor.complete(nil)
        completing = false
    }

    func control(_ control: NSControl, textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange,
                 indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String] {
        guard control is TitleField, let word = Self.hashWord(in: textView), word.range == charRange else { return [] }
        index.pointee = 0
        return model.titleCompletions(word.text)
    }

    /// The word being typed right after a `#` at the caret: its text and range, without the `#`.
    static func hashWord(in editor: NSTextView) -> (text: String, range: NSRange)? {
        let text = editor.string as NSString
        let caret = editor.selectedRange().location
        guard editor.selectedRange().length == 0 || editor.selectedRange().location > 0 else { return nil }
        var start = caret
        while start > 0 {
            let character = text.substring(with: NSRange(location: start - 1, length: 1))
            guard character.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "_-/".unicodeScalars.contains($0) }) else { break }
            start -= 1
        }
        guard start > 0, caret > start, text.substring(with: NSRange(location: start - 1, length: 1)) == "#" else { return nil }
        if start > 1, !text.substring(with: NSRange(location: start - 2, length: 1)).trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        let range = NSRange(location: start, length: caret - start)
        return (text.substring(with: range), range)
    }
}
