import AppKit
import HQKit
import SwiftUI

/// What the editor's list completes: an HQ file's `[[name]]` or a task's `T-12` (T-368 item 6).
enum MarkdownCompletion { case note, task }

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
    /// The text's height as it changes: the box grows with it.
    var onHeight: ((CGFloat) -> Void)?
    /// The box's tallest: up to it the box grows with its text and never scrolls inside (T-378).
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
        scroll.grows = onHeight != nil
        scroll.maxHeight = onHeight == nil ? .infinity : maxHeight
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
        (scroll as? EditorScrollView)?.maxHeight = maxHeight
        guard let editor = scroll.documentView as? NSTextView, editor.string != text, !context.coordinator.typing else { return }
        editor.string = text
        context.coordinator.restyle(editor)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        var typing = false
        private var ended = false
        /// The text's height, as last told to the box.
        private(set) var reported: CGFloat = 0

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

        /// Styles the text and tells the box its height.
        func restyle(_ editor: NSTextView) {
            if let storage = editor.textStorage { MarkdownStyle.apply(to: storage, title: parent.title) }
            editor.typingAttributes = MarkdownStyle.base
            reportHeight(editor)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            if let editor = notification.object as? NSTextView { reportHeight(editor) }
        }

        /// The text's height as the text view lays it out: the empty line after a final line break too, wherever the caret is (T-1034).
        func reportHeight(_ editor: NSTextView) {
            guard let onHeight = parent.onHeight, let layout = editor.layoutManager, let container = editor.textContainer else { return }
            layout.ensureLayout(for: container)
            let height = ceil(layout.usedRect(for: container).height + editor.textContainerInset.height * 2)
            guard abs(height - reported) >= 1 else { return }
            reported = height
            // Never while SwiftUI updates the view.
            DispatchQueue.main.async { onHeight(height) }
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
            switch selector {
            case #selector(NSResponder.cancelOperation(_:)):
                ended = true
                parent.onCancel()
                return true
            case #selector(NSResponder.insertNewline(_:)):
                return MarkdownLists.continueList(in: textView)
            case #selector(NSResponder.insertTab(_:)):
                return MarkdownLists.indent(in: textView, out: false) || tab(backward: false)
            case #selector(NSResponder.insertBacktab(_:)):
                return MarkdownLists.indent(in: textView, out: true) || tab(backward: true)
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

    /// As tall as its text, it hands the scroll wheel to the page around it.
    final class EditorScrollView: NSScrollView {
        /// Its box follows the text's height, up to `maxHeight`.
        var grows = false { didSet { scrollsInside = !(grows && maxHeight == .infinity) } }
        var maxHeight: CGFloat = .infinity { didSet { scrollsInside = !(grows && maxHeight == .infinity) } }
        /// A caret the page shows once the box has grown to its text.
        var pendingCaret: NSRange?
        /// Growing with no tallest, it never scrolls inside: no scroller, even while its height catches up with the text (T-523).
        private var scrollsInside = true { didSet { hasVerticalScroller = scrollsInside } }

        override func scrollWheel(with event: NSEvent) {
            if scrollsInside, let document = documentView, document.frame.height > contentView.bounds.height + 0.5 {
                super.scrollWheel(with: event)
            } else {
                nextResponder?.scrollWheel(with: event)
            }
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            // Grown to hold its whole text: the text sits at its top (T-1034).
            if let document = documentView, document.frame.height <= contentView.bounds.height + 0.5, contentView.bounds.origin.y != 0 {
                contentView.scroll(to: .zero)
                reflectScrolledClipView(contentView)
            }
            guard let caret = pendingCaret, let editor = documentView as? EditorTextView, editor.boxFits else { return }
            pendingCaret = nil
            editor.showInPage(caret)
        }
    }

    /// ⌘Return commits: the menu's own ⌘Return isn't bound while an editor has the keyboard. ⌘B, ⌘I and ⌘K (the app's key
    /// monitor) and Format's items mark the selection; a click on a checkbox ticks it.
    final class EditorTextView: NSTextView {
        weak var coordinator: Coordinator?
        /// Set while it waits to take the keyboard: the point to put the caret under, or nil for the end.
        private var wantsFocus: CGPoint??

        /// The menus follow the keyboard in and out of editors (Find Next and Previous, Format), once the window has it.
        override func becomeFirstResponder() -> Bool {
            let accepted = super.becomeFirstResponder()
            if accepted { DispatchQueue.main.async { NotificationCenter.default.post(name: .editorKeyboard, object: nil) } }
            return accepted
        }

        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { DispatchQueue.main.async { NotificationCenter.default.post(name: .editorKeyboard, object: nil) } }
            return resigned
        }

        /// Takes the keyboard once it's in a window: the caret at the end, or under a point of the rendered text.
        func focusWhenShown(at point: CGPoint? = nil) {
            wantsFocus = .some(point)
            if window != nil { focusSoon() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                letFocusGo()
                DispatchQueue.main.async { NotificationCenter.default.post(name: .editorKeyboard, object: nil) }
            }
            if window != nil, wantsFocus != nil { focusSoon() }
        }

        /// Watches the window's first responder until the user's first press or key: the window clearing its first focus
        /// as it shows (`noInitialFocus`) gives the keyboard back.
        private var responderWatch: NSKeyValueObservation?
        private var inputWatch: Any?
        private(set) var focusTakenBack = 0
        private var takingBack = false
        var holdsFocus: Bool { responderWatch != nil }

        /// After the update that shows it.
        private func focusSoon() {
            DispatchQueue.main.async { [weak self] in self?.takeFocus() }
        }

        private func takeFocus() {
            guard let window, let wanted = wantsFocus else { return }
            wantsFocus = nil
            window.makeFirstResponder(self)
            let length = (string as NSString).length
            var caret = length
            if let point = wanted {
                let origin = textContainerOrigin
                caret = min(characterIndexForInsertion(at: NSPoint(x: point.x + origin.x, y: point.y + origin.y)), length)
            }
            setSelectedRange(NSRange(location: caret, length: 0))
            scrollRangeToVisible(selectedRange())
            holdFocus(in: window)
        }

        private func holdFocus(in window: NSWindow) {
            letFocusGo()
            responderWatch = window.observe(\.firstResponder, options: [.new]) { [weak self] window, _ in
                MainActor.assumeIsolated {
                    guard let self, !self.takingBack, window.firstResponder == nil || window.firstResponder === window else { return }
                    self.focusTakenBack += 1
                    self.takingBack = true
                    // Once the change is done: AppKit is still inside makeFirstResponder.
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.takingBack = false
                        guard self.responderWatch != nil, self.window === window else { return }
                        window.makeFirstResponder(self)
                    }
                }
            }
            inputWatch = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { if event.window === self?.window { self?.letFocusGo() } }
                return event
            }
        }

        private func letFocusGo() {
            responderWatch = nil
            if let inputWatch { NSEvent.removeMonitor(inputWatch) }
            inputWatch = nil
        }

        /// In a page that scrolls, the page follows the caret too. Grown to its text: once the box has its new height, so the
        /// box never scrolls inside before it grows and the page never scrolls to where the caret was (T-378). A box of its own
        /// height: after it scrolls inside, so its caret's line never sits in a part the page cuts off (T-778).
        override func scrollRangeToVisible(_ range: NSRange) {
            guard let box = enclosingScrollView as? EditorScrollView, box.grows, box.enclosingScrollView != nil, let coordinator else {
                super.scrollRangeToVisible(range)
                showInPage(range)
                return
            }
            if coordinator.reported > box.maxHeight + 0.5 {
                super.scrollRangeToVisible(range)
            } else if box.contentView.bounds.origin.y != 0 {
                box.contentView.scroll(to: .zero)
                box.reflectScrolledClipView(box.contentView)
            }
            if boxFits {
                box.pendingCaret = nil
                showInPage(range)
            } else {
                box.pendingCaret = range
            }
        }

        /// The box is as tall as its text, or as its tallest.
        var boxFits: Bool {
            guard let box = enclosingScrollView as? EditorScrollView, let coordinator else { return true }
            return box.frame.height + 0.5 >= min(coordinator.reported, box.maxHeight)
        }

        /// The page around the box scrolls the caret's line into view, no further.
        func showInPage(_ range: NSRange) {
            guard let page = enclosingScrollView?.enclosingScrollView?.documentView, let layout = layoutManager else { return }
            let length = (string as NSString).length
            var rect = layout.extraLineFragmentRect
            if range.location < length || layout.extraLineFragmentTextContainer == nil {
                let glyph = layout.glyphIndexForCharacter(at: min(range.location, max(length - 1, 0)))
                rect = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
            guard rect.height > 0 else { return }
            page.scrollToVisible(convert(rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y), to: page))
        }

        /// The editor is wider or narrower: its lines wrap again, and its box follows.
        override func setFrameSize(_ newSize: NSSize) {
            let widthChanged = abs(newSize.width - frame.width) > 0.5
            var size = newSize
            // In a box that follows its text, its text's whole points: filling a box a pixel taller for a moment (a fractional
            // page offset) left it past the box once the box came back, a scroller showing (T-1080).
            if let box = enclosingScrollView as? EditorScrollView, box.grows, let layout = layoutManager, let container = textContainer {
                size.height = ceil(layout.usedRect(for: container).height + textContainerInset.height * 2)
            }
            super.setFrameSize(size)
            if widthChanged { coordinator?.reportHeight(self) }
        }

        /// At its box's top: AppKit sets it on whole pixels, a fraction of a point above, and its last line ran past the box (T-1034).
        override func setFrameOrigin(_ newOrigin: NSPoint) {
            super.setFrameOrigin(NSPoint(x: newOrigin.x, y: 0))
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 36 || event.keyCode == 76, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
                coordinator?.commit()
                return
            }
            super.keyDown(with: event)
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if event.keyCode == 36 || event.keyCode == 76, flags == .command {
                coordinator?.commit()
                return true
            }
            return super.performKeyEquivalent(with: event)
        }

        /// Format's key: ⌘B bold, ⌘I italic, ⌘K a link; false for another.
        func format(_ key: String?) -> Bool {
            switch key {
            case "b": wrap("**")
            case "i": wrap("_")
            case "k": link()
            default: return false
            }
            return true
        }

        /// A pair's opening mark typed over a selection wraps it, the words still selected: again doubles it, `**bold**`,
        /// `[[link]]` (T-368 item 6). With nothing selected, what's typed is what you get.
        override func insertText(_ string: Any, replacementRange: NSRange) {
            let range = selectedRange()
            if let typed = (string as? String) ?? (string as? NSAttributedString)?.string, let close = Self.pairs[typed], range.length > 0,
               replacementRange.location == NSNotFound || replacementRange == range {
                let words = (self.string as NSString).substring(with: range)
                super.insertText(typed + words + close, replacementRange: range)
                setSelectedRange(NSRange(location: range.location + (typed as NSString).length, length: range.length))
                return
            }
            super.insertText(string, replacementRange: replacementRange)
        }

        /// The list's kind while it shows.
        var completing: MarkdownCompletion?

        /// What the caret completes: the words after an open `[[` on its line, or a `T-` word, with their range.
        func completionContext() -> (MarkdownCompletion, NSRange)? {
            let caret = selectedRange()
            guard caret.length == 0 else { return nil }
            let text = string as NSString
            let line = text.lineRange(for: NSRange(location: caret.location, length: 0))
            let before = text.substring(with: NSRange(location: line.location, length: caret.location - line.location)) as NSString
            let open = before.range(of: "[[", options: .backwards)
            if open.location != NSNotFound {
                let words = before.substring(from: NSMaxRange(open))
                if !words.contains("]") { return (.note, NSRange(location: line.location + NSMaxRange(open), length: (words as NSString).length)) }
            }
            let word = before.range(of: #"(?:^|(?<=[\s(]))T-\w*$"#, options: .regularExpression)
            if word.location != NSNotFound { return (.task, NSRange(location: line.location + word.location, length: word.length)) }
            return nil
        }

        /// The keystroke that just went in opened a list: `[[`, or `T-` starting a word.
        var justOpenedCompletion: Bool {
            guard let (kind, range) = completionContext() else { return false }
            return range.length == (kind == .note ? 0 : 2)
        }

        override var rangeForUserCompletion: NSRange { completionContext()?.1 ?? super.rangeForUserCompletion }

        /// AppKit's list, while the user can answer it: its own event loop waits for their keys. From the run loop, never
        /// a main-queue block, so HQ's main queue keeps running while it shows.
        @objc func openCompletions() {
            guard completionContext() != nil, let window, window.isKeyWindow, window.firstResponder === self else { return }
            complete(nil)
        }

        /// A task's row puts its key in, a note's its name and the closing `]]`; Escape puts back what was typed.
        override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
            guard let kind = completing, movement != NSTextMovement.cancel.rawValue else { return super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag) }
            let inserted = switch kind {
            case .task: String(word.prefix { $0 != " " })
            case .note: flag ? word + "]]" : word
            }
            super.insertCompletion(inserted, forPartialWordRange: charRange, movement: movement, isFinal: flag)
            if flag { completing = nil }
        }

        /// What a typed mark wraps a selection in.
        static let pairs = ["`": "`", "*": "*", "_": "_", "~": "~", "[": "]", "(": ")", "\"": "\""]

        /// ⌘B, ⌘I: the selection between the marks, or out of them when they're already there.
        func wrap(_ mark: String) {
            let text = string as NSString
            let range = selectedRange()
            let width = (mark as NSString).length
            if range.location >= width, NSMaxRange(range) + width <= text.length,
               text.substring(with: NSRange(location: range.location - width, length: width)) == mark,
               text.substring(with: NSRange(location: NSMaxRange(range), length: width)) == mark {
                let outer = NSRange(location: range.location - width, length: range.length + width * 2)
                insertText(text.substring(with: range), replacementRange: outer)
                setSelectedRange(NSRange(location: outer.location, length: range.length))
                return
            }
            insertText(mark + text.substring(with: range) + mark, replacementRange: range)
            setSelectedRange(NSRange(location: range.location + width, length: range.length))
        }

        /// ⌘K: the selection as a link's words, to a copied URL when there's one; the caret where the rest goes.
        func link() {
            let range = selectedRange()
            let words = (string as NSString).substring(with: range)
            let url = Self.copiedURL()
            let inserted = "[\(words)](\(url ?? ""))"
            insertText(inserted, replacementRange: range)
            let caret = words.isEmpty ? range.location + 1 : range.location + (inserted as NSString).length - (url == nil ? 1 : 0)
            setSelectedRange(NSRange(location: caret, length: 0))
        }

        /// A URL pasted over words on one line links them.
        override func paste(_ sender: Any?) {
            let range = selectedRange()
            let words = (string as NSString).substring(with: range)
            if range.length > 0, !words.contains("\n"), let url = Self.copiedURL() {
                insertText("[\(words)](\(url))", replacementRange: range)
                return
            }
            if Pasteboard.board == .general { super.paste(sender) } else { readSelection(from: Pasteboard.board) }
        }

        // A test run copies to its own pasteboard.
        override func copy(_ sender: Any?) {
            if Pasteboard.board == .general { super.copy(sender) } else { writeSelection(to: Pasteboard.board, types: writablePasteboardTypes) }
        }

        override func cut(_ sender: Any?) {
            guard Pasteboard.board != .general else { return super.cut(sender) }
            if writeSelection(to: Pasteboard.board, types: writablePasteboardTypes) { insertText("", replacementRange: selectedRange()) }
        }

        /// The pasteboard's text when it's one web address.
        static func copiedURL() -> String? {
            guard let text = Pasteboard.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
                  !text.contains(where: \.isWhitespace), let url = URL(string: text),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            return text
        }

        // MARK: Checkboxes

        /// The `[ ]` or `[x]` of a task list item under a point in the view.
        func checkbox(at point: NSPoint) -> NSRange? {
            guard let layout = layoutManager, let container = textContainer, !string.isEmpty else { return nil }
            let origin = textContainerOrigin
            let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
            let glyph = layout.glyphIndex(for: local, in: container)
            let index = layout.characterIndexForGlyph(at: glyph)
            let text = string as NSString
            guard index < text.length else { return nil }
            let line = text.lineRange(for: NSRange(location: index, length: 0))
            guard let match = MarkdownStyle.checkbox.firstMatch(in: string, range: line) else { return nil }
            let box = match.range(at: 1)
            let glyphs = layout.glyphRange(forCharacterRange: box, actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
            return rect.insetBy(dx: -Space.xs / 2, dy: -Space.xs / 2).contains(point) ? box : nil
        }

        /// Ticks or unticks it: one Undo step, the caret where it was.
        func toggle(_ box: NSRange) {
            let mark = NSRange(location: box.location + 1, length: 1)
            let ticked = (string as NSString).substring(with: mark) != " "
            let selection = selectedRange()
            guard shouldChangeText(in: mark, replacementString: ticked ? " " : "x") else { return }
            textStorage?.replaceCharacters(in: mark, with: ticked ? " " : "x")
            didChangeText()
            undoManager?.setActionName(ticked ? "Uncheck" : "Check")
            setSelectedRange(selection)
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 1, event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty,
               let box = checkbox(at: convert(event.locationInWindow, from: nil)) {
                if window?.firstResponder !== self { window?.makeFirstResponder(self) }
                toggle(box)
                return
            }
            super.mouseDown(with: event)
        }
    }
}

extension Notification.Name {
    /// A markdown editor took or left the keyboard.
    static let editorKeyboard = Notification.Name("HQEditorKeyboard")
}
