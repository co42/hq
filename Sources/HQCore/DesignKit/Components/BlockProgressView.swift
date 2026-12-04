import AppKit
import HQKit
import SwiftUI

/// A block's progress, on its header's line or a folded task's: how many are blocked, a small bar of its subtasks by
/// state, and how many are done (2026-11-10).
final class BlockProgressView: NSView {
    private(set) var tally = TaskFlow.Tally()
    var started: Bool { tally.total > 0 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(lookChanged), name: Look.changed, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func lookChanged() { needsDisplay = true }

    nonisolated override var isFlipped: Bool { true }

    func show(_ tally: TaskFlow.Tally) {
        guard tally != self.tally else { return }
        self.tally = tally
        toolTip = tally.help
        needsDisplay = true
    }

    private var blockedText: NSAttributedString? {
        tally.blocked > 0 ? NSAttributedString(string: "\(tally.blocked) blocked", attributes: [.font: KitType.groupLabel.nsFont, .foregroundColor: Ink.secondaryText.ns]) : nil
    }

    private var countText: NSAttributedString {
        NSAttributedString(string: "\(tally.done)/\(tally.total)", attributes: [.font: KitType.meta.nsFont, .foregroundColor: Ink.secondaryText.ns])
    }

    /// Its parts' width, whole.
    var naturalWidth: CGFloat {
        let blocked = blockedText.map { ceil($0.size().width) + Space.sm } ?? 0
        return blocked + Metric.blockBar + Space.sm + ceil(countText.size().width)
    }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        if let blocked = blockedText {
            let size = blocked.size()
            blocked.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
            x += ceil(size.width) + Space.sm
        }
        let height = Space.xs
        let bar = NSRect(x: x, y: (bounds.height - height) / 2, width: Metric.blockBar, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bar, xRadius: height / 2, yRadius: height / 2).addClip()
        Ink.neutralFill.ns.setFill()
        bar.fill()
        let total = CGFloat(max(tally.total, 1))
        var segment = bar.minX
        let rich = Look.shared.richMarks
        for (count, color) in [(tally.done, Ink.success.mark.ns), (tally.doing, Ink.motion.mark.ns), (tally.blocked, Ink.danger.mark.ns)] where count > 0 {
            let width = bar.width * CGFloat(count) / total
            let part = NSRect(x: segment, y: bar.minY, width: width, height: bar.height)
            // Richer marks (Settings › Appearance): lit from above, as the SwiftUI bar.
            if rich, let gradient = NSGradient(starting: color.markTop, ending: color) {
                gradient.draw(in: part, angle: 90)
            } else {
                color.setFill()
                part.fill()
            }
            segment += width
        }
        NSGraphicsContext.restoreGraphicsState()
        x += Metric.blockBar + Space.sm
        let count = countText
        count.draw(at: NSPoint(x: x, y: (bounds.height - count.size().height) / 2))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
