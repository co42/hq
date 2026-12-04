import HQKit
import SwiftUI

extension AppModel {
    /// The window with the keyboard: the key window; in a background run, the main window's sheet or the window.
    var keyboardWindow: NSWindow? { NSApp.keyWindow ?? window?.attachedSheet ?? window }

    /// The markdown editor that has the keyboard, for Format's items.
    func keyboardEditor() -> MarkdownEditor.EditorTextView? { keyboardWindow?.firstResponder as? MarkdownEditor.EditorTextView }

    /// The markdown editor that has the keyboard, itself or through its find bar.
    func findEditor() -> NSTextView? {
        guard let responder = keyboardWindow?.firstResponder as? NSView else { return nil }
        if let editor = responder as? NSTextView, editor.usesFindBar { return editor }
        if let editor = responder.enclosingScrollView?.documentView as? NSTextView, editor.usesFindBar,
           responder.enclosingScrollView?.isFindBarVisible == true { return editor }
        return nil
    }

    /// Find Next and Previous (⌘G, ⇧⌘G) in an editor's find bar, else in the page shown (T-876, T-922).
    func findInEditor(_ action: NSTextFinder.Action) {
        guard let editor = findEditor() else {
            if action == .nextMatch { pageFind?.next() } else { pageFind?.previous() }
            return
        }
        let item = NSMenuItem()
        item.tag = action.rawValue
        editor.performTextFinderAction(item)
    }

    /// Find (⌘F): an editor's find bar while one has the keyboard, else the page's while one shows (T-876, T-922), else the
    /// toolbar's search field.
    func focusSearch() {
        if let editor = findEditor() {
            let item = NSMenuItem()
            item.tag = NSTextFinder.Action.showFindInterface.rawValue
            editor.performTextFinderAction(item)
            return
        }
        if let pageFind, modal != nil {
            pageFind.show()
            return
        }
        focusToolbarSearch()
    }

    /// Jump to Search Field (⌥⌘F): the toolbar's search field, wherever the keyboard is.
    func focusToolbarSearch() {
        showWindow()
        guard let toolbar = window?.toolbar,
              let item = toolbar.items.first(where: { $0 is NSSearchToolbarItem }) as? NSSearchToolbarItem else { return }
        item.beginSearchInteraction()
    }
}
