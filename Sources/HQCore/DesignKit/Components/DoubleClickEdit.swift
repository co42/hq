import AppKit
import HQKit
import SwiftUI

/// A control inside rendered markdown: its clicks are its own, so two quick ones act twice and never edit the text (T-573).
struct OwnClicks: NSViewRepresentable {
    func makeNSView(context: Context) -> Mark { Mark() }
    func updateNSView(_ view: Mark, context: Context) {}

    final class Mark: NSView {
        private static let all = NSHashTable<Mark>.weakObjects()

        override init(frame: NSRect) {
            super.init(frame: frame)
            Self.all.add(self)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// A control's mark is under this point of the window.
        static func covers(_ point: NSPoint, in window: NSWindow) -> Bool {
            all.allObjects.contains { $0.window === window && !$0.isHiddenOrHasHiddenAncestor && $0.convert($0.visibleRect, to: nil).contains(point) }
        }
    }
}

extension View {
    /// Marks a control inside rendered markdown: a double-click on it is two clicks, never an edit.
    func ownsItsClicks() -> some View {
        background(OwnClicks())
    }
}

/// A double-click a monitor takes, press and release: a release left to pass reaches the view under it with no press,
/// which takes the keyboard back from the editor the press opened (T-533).
final class ClickTaker {
    private var releasing = false

    /// The event to pass on, nil for a press `take` took and the release after it.
    func pass(_ event: NSEvent, take: (NSEvent) -> NSEvent?) -> NSEvent? {
        if event.type == .leftMouseUp {
            guard releasing else { return event }
            releasing = false
            return nil
        }
        guard take(event) == nil else { return event }
        releasing = true
        return nil
    }
}

/// A double-click on rendered markdown edits it at the spot (T-368): behind the text, it hands where the double-click landed,
/// from the text's top-left, and keeps that click from selecting a word. A single click, a link or a checkbox work as before.
struct EditOnDoubleClick: NSViewRepresentable {
    let edit: (CGPoint) -> Void

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.edit = edit }

    final class CatcherView: NSView {
        var edit: ((CGPoint) -> Void)?
        private var monitor: Any?
        private let clicks = ClickTaker()

        nonisolated override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                guard let self else { return event }
                return self.clicks.pass(event) { self.take($0) }
            }
        }

        /// A press in the window: a double-click over the text edits it and goes no further; anything else goes on.
        func take(_ event: NSEvent) -> NSEvent? {
            guard let window, event.window === window, event.clickCount == 2,
                  event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty else { return event }
            let point = convert(event.locationInWindow, from: nil)
            // In its own bounds: a view SwiftUI hosts can report a visible rect far bigger than itself (T-372).
            guard bounds.contains(point) else { return event }
            // Only when its text is what's under the pointer: a task window's subtasks below its description take their own
            // double-clicks (T-372).
            let hit = window.contentView?.superview?.hitTest(event.locationInWindow)
            guard visibleRect.contains(point), !OwnClicks.Mark.covers(event.locationInWindow, in: window), let hit else {
                // Why a double-click on it edits nothing: a front run saw a role's name not edit (T-535).
                AppLog.write("a double-click on editable text passed on: visible \(visibleRect.contains(point)), marked \(OwnClicks.Mark.covers(event.locationInWindow, in: window)), hit \(hit.map { "\(type(of: $0))" } ?? "none")", to: "focus.log")
                return event
            }
            guard !Self.covered(self, by: hit) else { return event }
            edit?(point)
            return nil
        }

        /// A list is between the view under the pointer and what it shares with the catcher.
        static func covered(_ catcher: NSView, by hit: NSView) -> Bool {
            for view in sequence(first: hit, next: \.superview) {
                if catcher.isDescendant(of: view) { return false }
                if view is NSTableView, !(view is MarkdownTableView) { return true }
                // A diagram takes its own double-click: it expands (T-490).
                if view is DiagramImageView { return true }
            }
            return true
        }
    }
}
