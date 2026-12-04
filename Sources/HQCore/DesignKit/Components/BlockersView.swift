import AppKit
import HQKit
import SwiftUI

/// The tasks a task is blocked by, still open: a red capsule each, "⊘ T-268", first at its card's end; three, then "+2"
/// (2026-11-10). A click on one selects that task and brings it into view; on "+2", a menu of the others.
final class BlockersView: NSView, NSViewToolTipOwner {
    struct Chip: Equatable {
        /// The blocking tasks it stands for: one, or the rest behind "+2".
        var ids: [Int]
        var text: String
        var help: String
    }

    static let shown = 3
    private(set) var chips: [Chip] = []
    private var frames: [NSRect] = []

    nonisolated override var isFlipped: Bool { true }

    /// The blocking tasks' keys, for the UI test: "T-268, T-269".
    var keys: String { chips.flatMap(\.ids).map { "T-\($0)" }.joined(separator: ", ") }

    func show(_ blockers: [(id: Int, title: String)]) {
        var chips = blockers.prefix(blockers.count > Self.shown ? Self.shown - 1 : Self.shown).map { Chip(ids: [$0.id], text: "T-\($0.id)", help: "Blocked by T-\($0.id) \($0.title): click to show it") }
        let rest = blockers.dropFirst(chips.count)
        if !rest.isEmpty {
            chips.append(Chip(ids: rest.map(\.id), text: "+\(rest.count)", help: "Also blocked by " + rest.map { "T-\($0.id) \($0.title)" }.joined(separator: ", ")))
        }
        guard chips != self.chips else { return }
        self.chips = chips
        needsDisplay = true
        refreshHints()
    }

    private var font: NSFont { KitType.meta.nsFont }
    private var markSide: CGFloat { Metric.glyphSlot - Space.xs }

    private func width(_ chip: Chip) -> CGFloat {
        let mark = chip.ids.count == 1 ? markSide + Space.xs : 0
        return Space.sm + mark + ceil((chip.text as NSString).size(withAttributes: [.font: font]).width) + Space.sm
    }

    /// The chips' width, side by side.
    var naturalWidth: CGFloat {
        chips.isEmpty ? 0 : chips.map(width).reduce(0, +) + Space.xs * CGFloat(chips.count - 1)
    }

    private func layoutFrames() -> [NSRect] {
        var x: CGFloat = 0
        return chips.map { chip in
            let width = width(chip)
            defer { x += width + Space.xs }
            return NSRect(x: x, y: 0, width: width, height: bounds.height)
        }
    }

    /// Each chip, in this view's coordinates: their hover plates.
    var chipFrames: [NSRect] { layoutFrames() }

    /// The blocking tasks under a point in this view.
    func ids(at point: NSPoint) -> [Int]? {
        for (frame, chip) in zip(layoutFrames(), chips) where frame.contains(point) { return chip.ids }
        return nil
    }

    /// The middle of the chip that stands for a task, in window coordinates, for the UI test.
    func windowPoint(of id: Int) -> NSPoint? {
        for (frame, chip) in zip(layoutFrames(), chips) where chip.ids.contains(id) { return convert(NSPoint(x: frame.midX, y: frame.midY), to: nil) }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        for (frame, chip) in zip(layoutFrames(), chips) {
            let capsule = NSBezierPath(roundedRect: frame, xRadius: frame.height / 2, yRadius: frame.height / 2)
            Ink.neutralFill.ns.setFill()
            capsule.fill()
            var x = frame.minX + Space.sm
            if chip.ids.count == 1, let mark = KitIcon.blocked.nsImage(.mark) {
                let rect = NSRect(x: x, y: frame.midY - markSide / 2, width: markSide, height: markSide)
                mark.tinted(Ink.danger.mark.ns).drawCentered(in: rect)
                x += markSide + Space.xs
            }
            let text = NSAttributedString(string: chip.text, attributes: [.font: font, .foregroundColor: Ink.secondaryText.ns])
            text.draw(at: NSPoint(x: x, y: frame.midY - text.size().height / 2))
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshHints()
    }

    private func refreshHints() {
        removeAllToolTips()
        frames = layoutFrames()
        for frame in frames { addToolTip(frame, owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        for (frame, chip) in zip(frames, chips) where frame.contains(point) { return chip.help }
        return ""
    }

}
