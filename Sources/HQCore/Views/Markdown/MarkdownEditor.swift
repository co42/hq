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
        editor.string = text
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

    /// The editor's box: it owns the text's height and, growing, is as tall as its text up to its tallest, with no scroller
    /// until the text is taller (T-523, T-1045); it hands the scroll wheel to the page around it.
    final class EditorScrollView: NSScrollView {
        var grows = false { didSet { showScroller() } }
        var maxHeight: CGFloat = .infinity { didSet { if maxHeight != oldValue { showScroller(); invalidateIntrinsicContentSize() } } }
        /// The text's height, as the text view last laid it out.
        private(set) var textHeight: CGFloat = 0
        /// Told the box's new height, a pass later: a row that sizes itself by it.
        var onHeight: ((CGFloat) -> Void)?
        /// A caret the page shows once the box has grown to its text.
        var pendingCaret: NSRange?

        /// The box for its text: a line at least, its tallest at most.
        var fittingHeight: CGFloat { min(max(textHeight, MarkdownStyle.lineHeight(.body)), maxHeight) }

        override var intrinsicContentSize: NSSize {
            grows ? NSSize(width: NSView.noIntrinsicMetric, height: fittingHeight) : super.intrinsicContentSize
        }

        /// Measures the text again, once it has a width; a new height resizes the box.
        func measure() {
            guard grows, let editor = documentView as? EditorTextView, editor.frame.width > 0, let container = editor.textContainer else { return }
            editor.layoutManager?.ensureLayout(for: container)
            let height = editor.textHeight
            guard height != textHeight else { return }
            textHeight = height
            showScroller()
            invalidateIntrinsicContentSize()
            // Never while SwiftUI updates the view.
            if let onHeight { DispatchQueue.main.async { [fittingHeight] in onHeight(fittingHeight) } }
        }

        private func showScroller() {
            let shows = !grows || textHeight > maxHeight + 0.5
            if hasVerticalScroller != shows { hasVerticalScroller = shows }
        }

        override func scrollWheel(with event: NSEvent) {
            if hasVerticalScroller, let document = documentView, document.frame.height > contentView.bounds.height + 0.5 {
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
            guard let box = enclosingScrollView as? EditorScrollView, box.grows, box.enclosingScrollView != nil else {
                super.scrollRangeToVisible(range)
                showInPage(range)
                return
            }
            if box.textHeight > box.maxHeight + 0.5 {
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
            guard let box = enclosingScrollView as? EditorScrollView else { return true }
            return box.frame.height + 0.5 >= min(box.textHeight, box.maxHeight)
        }

        /// Its text's height as laid out, in whole points: the empty line after a final line break too (T-1034).
        var textHeight: CGFloat {
            guard let layout = layoutManager, let container = textContainer else { return 0 }
            return ceil(layout.usedRect(for: container).height + textContainerInset.height * 2)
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
            let box = enclosingScrollView as? EditorScrollView
            // In a box that follows its text, its text's whole points: filling a box a pixel taller for a moment (a fractional
            // page offset) left it past the box once the box came back, a scroller showing (T-1080).
            super.setFrameSize(box?.grows == true ? NSSize(width: newSize.width, height: textHeight) : newSize)
            if widthChanged { box?.measure() }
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

        /// Format › Bold and Italic: the selection between the marks, or out of them.
        func wrap(_ mark: String) { type(MarkdownTyping.wrap(mark, string as NSString, selection: selectedRange())) }

        /// Format › Add Link: the selection as a link's words, to a copied address when there's one.
        func link() { type(MarkdownTyping.link(string as NSString, selection: selectedRange(), url: Self.copiedURL())) }

        /// Makes a typing rule's edit, one Undo step; true when there was one, even one that changes nothing.
        @discardableResult
        func type(_ edit: MarkdownTyping.Edit?) -> Bool {
            guard let edit else { return false }
            guard !edit.isEmpty else { return true }
            super.insertText(edit.text, replacementRange: edit.range)
            setSelectedRange(edit.selection)
            return true
        }

        /// A pair's opening mark typed over a selection wraps it (`MarkdownTyping.pair`).
        override func insertText(_ string: Any, replacementRange: NSRange) {
            let range = selectedRange()
            if let typed = (string as? String) ?? (string as? NSAttributedString)?.string, replacementRange.location == NSNotFound || replacementRange == range,
               type(MarkdownTyping.pair(typed, self.string as NSString, selection: range)) {
                return
            }
            super.insertText(string, replacementRange: replacementRange)
        }

        /// The list's kind while it shows.
        var completing: MarkdownCompletion?

        /// What the caret completes: the words after an open `[[` on its line, or a `T-` word, with their range.
        func completionContext() -> (MarkdownCompletion, NSRange)? { MarkdownTyping.completion(string as NSString, selection: selectedRange()) }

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

        /// A URL pasted over words on one line links them.
        override func paste(_ sender: Any?) {
            if type(MarkdownTyping.pasteLink(Self.copiedURL(), string as NSString, selection: selectedRange())) { return }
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
        static func copiedURL() -> String? { MarkdownTyping.webAddress(Pasteboard.text) }

        // MARK: Checkboxes

        /// The `[ ]` or `[x]` of a task under a point in the view, as the viewer draws its checkbox.
        func checkbox(at point: NSPoint) -> NSRange? {
            guard let layout = layoutManager, let container = textContainer, !string.isEmpty else { return nil }
            let origin = textContainerOrigin
            let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
            let glyph = layout.glyphIndex(for: local, in: container)
            let index = layout.characterIndexForGlyph(at: glyph)
            let text = string as NSString
            guard index < text.length,
                  let box = MarkdownSyntax.taskBox(text, line: text.lineRange(for: NSRange(location: index, length: 0))) else { return nil }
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
