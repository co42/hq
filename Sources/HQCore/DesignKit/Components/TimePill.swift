import AppKit
import SwiftUI

/// A time on a quiet pill, as a task's key is (2026-12-07, Co): Meta in secondary, its digits monospaced, on the labels'
/// fill; every one as wide as the longest, "12mo", so a column of them lines up.
final class TimePill: NSView {
    var text = "" { didSet { if text != oldValue { needsDisplay = true } } }

    static var width: CGFloat { ceil(TextMeasure.width("12mo", font: KitType.meta.nsFont)) + 2 * ChipStyle.padding }

    nonisolated override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize { NSSize(width: Self.width, height: ChipStyle.height) }

    override func draw(_ dirtyRect: NSRect) {
        guard !text.isEmpty else { return }
        ChipStyle.fill.ns.setFill()
        NSRect(x: 0, y: (bounds.height - ChipStyle.height) / 2, width: bounds.width, height: ChipStyle.height).fillCapsule()
        let attributes: [NSAttributedString.Key: Any] = [.font: KitType.meta.nsFont, .foregroundColor: ChipStyle.text.ns]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }
}
