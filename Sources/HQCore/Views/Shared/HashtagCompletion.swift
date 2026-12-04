import AppKit
import HQKit

/// Lists the statuses, projects and tags that start as the word typed after `#` in a task title.
@MainActor
final class HashtagCompletion {
    private var completing = false
    private var deleting = false

    /// After each keystroke: opens the list while the caret ends a `#` word, unless the key deleted.
    func textChanged(_ notification: Notification) {
        guard !completing, !deleting, let editor = notification.userInfo?["NSFieldEditor"] as? NSTextView,
              Self.word(in: editor) != nil else {
            deleting = false
            return
        }
        completing = true
        editor.complete(nil)
        completing = false
    }

    /// Notes whether the key being handled deletes: the list stays shut then.
    func command(_ selector: Selector) {
        deleting = selector == #selector(NSResponder.deleteBackward(_:)) || selector == #selector(NSResponder.deleteForward(_:))
    }

    func completions(_ textView: NSTextView, range: NSRange, index: UnsafeMutablePointer<Int>, model: AppModel) -> [String] {
        guard let word = Self.word(in: textView), word.range == range else { return [] }
        index.pointee = 0
        return model.titleCompletions(word.text)
    }

    private static func word(in editor: NSTextView) -> (text: String, range: NSRange)? {
        HashWord.at(editor.selectedRange().location, in: editor.string)
    }
}
