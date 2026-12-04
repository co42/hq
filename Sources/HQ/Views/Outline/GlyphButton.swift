import AppKit
import HQKit
import SwiftUI

/// A status glyph that opens the status menu on a click.
final class GlyphButton: TaskGlyphView {
    var onPick: (TaskStatus) -> Void = { _ in }
    /// A click: the next status, from Done back to Todo.
    var onNext: () -> Void = {}

    /// A click steps to the next status; ⌥-click picks one from the menu.
    override func mouseDown(with event: NSEvent) {
        HoverPlateView.pressing(self) {
            if event.modifierFlags.contains(.option) { showMenu() } else { onNext() }
            takeRelease()
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The statuses with their glyphs, the current one checked, under the glyph.
    func showMenu() {
        let menu = NSMenu()
        for status in TaskStatus.allCases {
            let item = NSMenuItem(title: status.title, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = status.rawValue
            item.image = TaskGlyphView.image(status)
            item.state = status == self.status ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY + Space.xs), in: self)
    }

    @objc private func pick(_ item: NSMenuItem) {
        if let raw = item.representedObject as? String, let status = TaskStatus(rawValue: raw) { onPick(status) }
    }
}
