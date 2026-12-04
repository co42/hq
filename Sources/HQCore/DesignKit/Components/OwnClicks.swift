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
