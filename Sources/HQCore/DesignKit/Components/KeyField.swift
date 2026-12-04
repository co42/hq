import AppKit
import HQKit
import SwiftUI

/// A task's key on its quiet pill, as `KeyLabel` draws it (T-874): a click copies its line ("Task T-12: Title"), as Copy
/// does, and it turns the accent color a moment. Its frame may be wider than its pill: the list's key column.
final class KeyField: NSTextField {
    var copied = "" { didSet { if copied != oldValue, flashes == shownFlash { toolTip = help } } }
    private var flashes = 0
    private var shownFlash = 0

    override class var cellClass: AnyClass? { get { KeyCell.self } set {} }

    /// The pill around its digits, in its own coordinates.
    var pill: NSRect {
        let width = Self.width(stringValue, font: font)
        return NSRect(x: 0, y: (bounds.height - ChipStyle.height) / 2, width: min(width, bounds.width), height: ChipStyle.height)
    }

    /// A pill's width for a key.
    static func width(_ key: String, font: NSFont?) -> CGFloat {
        ceil((key as NSString).size(withAttributes: [.font: font ?? KitType.key.nsFont]).width) + 2 * ChipStyle.padding
    }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.width(stringValue, font: font), height: ChipStyle.height) }

    override func draw(_ dirtyRect: NSRect) {
        let pill = pill
        ChipStyle.fill.ns.setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        super.draw(dirtyRect)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard !copied.isEmpty else { return }
        HoverPlateView.pressing(self) { copyLine() }
    }

    private func copyLine() {
        Pasteboard.copy(copied)
        flashes += 1
        let flash = flashes
        textColor = Ink.accent.ns
        toolTip = "Copied"
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.copiedSeconds) { [weak self] in
            guard let self, self.flashes == flash else { return }
            self.textColor = Ink.secondaryText.ns
            self.shownFlash = flash
            self.toolTip = self.help
        }
        takeRelease()
    }

    var help: String { "Click to copy \u{201C}\(copied)\u{201D}" }
}

/// A key's digits inside its pill, centered on its height.
final class KeyCell: NSTextFieldCell {
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        let text = NSAttributedString(string: stringValue, attributes: [.font: font ?? KitType.key.nsFont,
                                                                         .foregroundColor: textColor ?? Ink.secondaryText.ns])
        let size = text.size()
        text.draw(at: NSPoint(x: cellFrame.minX + ChipStyle.padding, y: cellFrame.midY - size.height / 2))
    }
}
