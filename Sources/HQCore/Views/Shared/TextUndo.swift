import AppKit

extension NSTextView {
    /// Its text's Undo steps go: they name ranges of the text as it was, and target its storage without keeping it (T-1082).
    func dropUndo() {
        guard let textStorage else { return }
        undoManager?.removeAllActions(withTarget: textStorage)
    }

    /// Text put in from outside: its Undo steps go with the text they were for.
    func replaceText(_ text: String) {
        dropUndo()
        string = text
    }
}

extension NSTextField {
    /// Text put in from outside, while it's edited too: its editor's Undo steps go with the text they were for.
    func replaceText(_ text: String) {
        (currentEditor() as? NSTextView)?.dropUndo()
        stringValue = text
    }
}
