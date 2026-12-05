import AppKit
import HQKit
import SwiftUI

/// A markdown editor (DESIGN.md §9) that looks like the rendered note: its fonts, heading sizes and line height, marks
/// dimmed, mono only in code. Return continues a list, Tab nests it; ⌘B, ⌘I, ⌘K; a URL pasted over words links them; a
/// click ticks a checkbox. Undo, Find, no spell check. ⌘Return commits, Escape cancels, leaving it ends the edit; Tab can
/// leave it too. Descriptions, notes and first messages share it.
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var focusOnAppear = false
    /// A double-click on the rendered text, from its top-left: the caret goes to the source under it.
    var caretPoint: CGPoint?
    /// A note's: its first line `# Title` in Title 1, as the viewer draws it.
    var title = false
    /// Around the text: none where it replaces rendered markdown in place, a box's padding elsewhere.
    var inset: CGFloat = 0
    /// The box follows its text, up to `maxHeight`, and never scrolls inside before (T-378): SwiftUI takes its height from
    /// the editor. Else its frame sizes it, a form's field.
    var grows = false
    /// The width it opens at, the rendered text's: its first height is its text's (T-1045).
    var width: CGFloat = 0
    /// The box's height as its text changes, for a row that sizes itself by it.
    var onHeight: ((CGFloat) -> Void)?
    /// The box's tallest.
    var maxHeight: CGFloat = .infinity
    var onCommit: () -> Void = {}
    var onCancel: () -> Void = {}
    var onEnd: () -> Void = {}
    /// Tab and ⇧Tab (true) leave the editor instead of typing a tab, off a list line.
    var onTab: ((Bool) -> Void)?
    /// What `[[` and `T-` complete to: rows to show for a query (T-368 item 6); nil, no list.
    var completions: ((MarkdownCompletion, String) -> [String])?

    /// A box in a row: as tall as its text, then it scrolls.
    static func box(_ height: CGFloat) -> CGFloat { min(max(height, MarkdownStyle.lineHeight(.body)), Metric.editorMaximum) }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1: its layout answers where a checkbox is and how tall the text is.
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        let editor = EditorTextView(frame: .zero, textContainer: container)
        editor.autoresizingMask = [.width]
        editor.minSize = .zero
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        let scroll = EditorScrollView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = editor
        scroll.grows = grows
        scroll.maxHeight = maxHeight
        scroll.onHeight = onHeight
        if width > 0 { scroll.setFrameSize(NSSize(width: width, height: 0)) }
        editor.delegate = context.coordinator
        editor.coordinator = context.coordinator
        editor.isRichText = false
        editor.allowsUndo = true
        editor.usesFindBar = true
        editor.isIncrementalSearchingEnabled = true
        editor.isContinuousSpellCheckingEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.drawsBackground = false
        editor.font = MarkdownStyle.body
        editor.textColor = Ink.primaryText.ns
        editor.textContainerInset = NSSize(width: inset, height: inset)
        editor.defaultParagraphStyle = MarkdownStyle.paragraph
        editor.typingAttributes = MarkdownStyle.base
        editor.string = text
        context.coordinator.restyle(editor)
        if focusOnAppear { editor.focusWhenShown(at: caretPoint) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        if let box = scroll as? EditorScrollView {
            box.maxHeight = maxHeight
            box.onHeight = onHeight
        }
        guard let editor = scroll.documentView as? NSTextView, editor.string != text, !context.coordinator.typing else { return }
        editor.replaceText(text)
        context.coordinator.restyle(editor)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        var typing = false
        private var ended = false

        init(_ parent: MarkdownEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView else { return }
            typing = true
            parent.text = editor.string
            typing = false
            restyle(editor)
            // `[[` or a word's `T-` just typed: the list of what it can be shows once the edit is done (T-368 item 6).
            if parent.completions != nil, let editor = editor as? EditorTextView, editor.justOpenedCompletion {
                editor.perform(#selector(EditorTextView.openCompletions), with: nil, afterDelay: 0)
            }
        }

        /// The list's rows: HQ's files after `[[`, the tasks after `T-`.
        func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange charRange: NSRange,
                      indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
            guard let editor = textView as? EditorTextView, let (kind, _) = editor.completionContext(), let source = parent.completions else { return [] }
            editor.completing = kind
            index?.pointee = 0
            return source(kind, (textView.string as NSString).substring(with: charRange))
        }

        /// Styles the text; its box takes its new height.
        func restyle(_ editor: NSTextView) {
            if let storage = editor.textStorage { MarkdownStyle.apply(to: storage, title: parent.title) }
            editor.typingAttributes = MarkdownStyle.base
            (editor.enclosingScrollView as? EditorScrollView)?.measure()
        }

        func textDidEndEditing(_ notification: Notification) {
            guard !ended, let editor = notification.object as? NSTextView else { return }
            DispatchQueue.main.async { [weak self, weak editor] in
                guard let self, !self.ended else { return }
                // Its own find bar keeps the edit open.
                if let scroll = editor?.enclosingScrollView, let responder = editor?.window?.firstResponder as? NSView,
                   responder.isDescendant(of: scroll) { return }
                // The window clearing its first focus as it shows ends nothing: the editor takes the keyboard back.
                if let editor = editor as? EditorTextView, editor.holdsFocus, editor.window?.firstResponder === editor.window { return }
                self.ended = true
                self.parent.onEnd()
            }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let editor = textView as? EditorTextView
            let text = textView.string as NSString, selection = textView.selectedRange()
            switch selector {
            case #selector(NSResponder.cancelOperation(_:)):
                ended = true
                parent.onCancel()
                return true
            case #selector(NSResponder.insertNewline(_:)):
                return editor?.type(MarkdownTyping.newline(text, selection: selection)) == true
            case #selector(NSResponder.insertTab(_:)):
                return editor?.type(MarkdownTyping.indent(text, selection: selection, out: false)) == true || tab(backward: false)
            case #selector(NSResponder.insertBacktab(_:)):
                return editor?.type(MarkdownTyping.indent(text, selection: selection, out: true)) == true || tab(backward: true)
            default:
                return false
            }
        }

        func commit() {
            ended = true
            parent.onCommit()
        }

        func tab(backward: Bool) -> Bool {
            guard let onTab = parent.onTab else { return false }
            ended = true
            onTab(backward)
            return true
        }
    }
}

extension Notification.Name {
    /// A markdown editor took or left the keyboard.
    static let editorKeyboard = Notification.Name("HQEditorKeyboard")
}
