import AppKit

extension OutlineCoordinator {
    // MARK: Completion

    func controlTextDidChange(_ notification: Notification) {
        guard notification.object is TitleField else { return }
        hashtags.textChanged(notification)
    }

    func control(_ control: NSControl, textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange,
                 indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String] {
        guard control is TitleField else { return [] }
        return hashtags.completions(textView, range: charRange, index: index, model: model)
    }
}
