import AppKit
import HQKit
import SwiftUI

extension MarkdownEditor {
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

        /// Leaving its window, its Undo steps go: they target its text, freed with it (T-1082).
        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if window != nil, newWindow !== window { dropUndo() }
            super.viewWillMove(toWindow: newWindow)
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
            if event.isReturn, event.chordFlags == .command {
                coordinator?.commit()
                return
            }
            super.keyDown(with: event)
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if event.isReturn, flags == .command {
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

        /// The keystroke that just went in opened a list: `[[`, or `T-` starting a word, typed at the caret; never an edit
        /// elsewhere, as a checkbox ticked, nor the list's own, as Escape putting back the `T-` it replaced.
        var justOpenedCompletion: Bool {
            guard !insertingCompletion, let change = lastChange, selectedRange() == NSRange(location: NSMaxRange(change), length: 0),
                  let (kind, range) = completionContext() else { return false }
            return range.length == (kind == .note ? 0 : 2)
        }

        /// What the last edit wrote: where, as long as its text.
        private var lastChange: NSRange?
        /// The list writes its row or puts back what was typed.
        private var insertingCompletion = false
        /// The lists the editor's text asked for.
        private(set) var completionsAsked = 0

        override func shouldChangeText(in range: NSRange, replacementString: String?) -> Bool {
            guard super.shouldChangeText(in: range, replacementString: replacementString) else { return false }
            lastChange = replacementString.map { NSRange(location: range.location, length: ($0 as NSString).length) }
            return true
        }

        /// Opens the list once the edit is done.
        func askCompletions() {
            completionsAsked += 1
            perform(#selector(openCompletions), with: nil, afterDelay: 0)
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
            insertingCompletion = true
            defer {
                insertingCompletion = false
                if flag {
                    completing = nil
                    NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(openCompletions), object: nil)
                }
            }
            guard let kind = completing, movement != NSTextMovement.cancel.rawValue else { return super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag) }
            let inserted = switch kind {
            case .task: String(word.prefix { $0 != " " })
            case .note: flag ? word + "]]" : word
            }
            super.insertCompletion(inserted, forPartialWordRange: charRange, movement: movement, isFinal: flag)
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
