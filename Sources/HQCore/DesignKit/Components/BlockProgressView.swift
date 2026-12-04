import AppKit
import HQKit
import SwiftUI

/// A block's progress, on its header's line or a folded task's: how many are blocked, a small bar of its subtasks by
/// state, and how many are done (2026-11-10). A folded story's, under its title: a long bar, then how many are done, doing
/// and blocked; ready, the rest, needs no mark (2026-11-11).
final class BlockProgressView: NSView {
    enum Style { case block, story }

    let style: Style
    private(set) var tally = TaskFlow.Tally()
    var started: Bool { tally.total > 0 }

    init(_ style: Style = .block) {
        self.style = style
        super.init(frame: .zero)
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

    /// "2 of 5 done", its numbers bold.
    private var storyText: NSAttributedString {
        let size = KitType.callout.nsFont.pointSize
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular), .foregroundColor: Ink.secondaryText.ns]
        let strong: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold), .foregroundColor: Ink.primaryText.ns]
        let text = NSMutableAttributedString(string: "\(tally.done)", attributes: strong)
        text.append(NSAttributedString(string: " of ", attributes: plain))
        text.append(NSAttributedString(string: "\(tally.total)", attributes: strong))
        text.append(NSAttributedString(string: " done", attributes: plain))
        return text
    }

    /// Its parts' width, whole.
    var naturalWidth: CGFloat {
        let blocked = blockedText.map { ceil($0.size().width) + Space.sm } ?? 0
        return blocked + Metric.blockBar + Space.sm + ceil(countText.size().width)
    }

    override func draw(_ dirtyRect: NSRect) {
        switch style {
        case .block: drawBlock()
        case .story: drawStory()
        }
    }

    private func drawBlock() {
        var x: CGFloat = 0
        if let blocked = blockedText {
            x += draw(blocked, at: x) + Space.sm
        }
        drawBar(NSRect(x: x, y: (bounds.height - Space.xs) / 2, width: Metric.blockBar, height: Space.xs))
        x += Metric.blockBar + Space.sm
        draw(countText, at: x)
    }

    private func drawStory() {
        let height = Metric.storyBarHeight
        drawBar(NSRect(x: 0, y: (bounds.height - height) / 2, width: Metric.storyBar, height: height))
        var x = Metric.storyBar + Space.md
        x += draw(storyText, at: x)
        let meta: [NSAttributedString.Key: Any] = [.font: KitType.meta.nsFont, .foregroundColor: Ink.secondaryText.ns]
        for (count, word, color) in [(tally.doing, "doing", Ink.motion.mark.ns), (tally.blocked, "blocked", Ink.danger.mark.ns)] where count > 0 {
            x += Space.md
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: (bounds.height - Space.sm) / 2, width: Space.sm, height: Space.sm)).fill()
            x += Space.sm + Space.xs
            x += draw(NSAttributedString(string: "\(count) \(word)", attributes: meta), at: x)
        }
    }

    /// Draws a text centered on the height at `x`; its width.
    @discardableResult
    private func draw(_ text: NSAttributedString, at x: CGFloat) -> CGFloat {
        let size = text.size()
        text.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
        return ceil(size.width)
    }

    /// The subtasks by state in one capsule: done, doing, blocked, then the rest.
    private func drawBar(_ bar: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2).addClip()
        Ink.neutralFill.ns.setFill()
        bar.fill()
        let total = CGFloat(max(tally.total, 1))
        var segment = bar.minX
        let rich = Look.shared.richMarks
        for (count, color) in [(tally.done, Ink.success.mark.ns), (tally.doing, Ink.motion.mark.ns), (tally.blocked, Ink.danger.mark.ns)] where count > 0 {
            let width = bar.width * CGFloat(count) / total
            let part = NSRect(x: segment, y: bar.minY, width: width, height: bar.height)
            // Richer marks (Settings › Appearance): lit from above.
            if rich, let gradient = NSGradient(starting: color.markTop, ending: color) {
                gradient.draw(in: part, angle: 90)
            } else {
                color.setFill()
                part.fill()
            }
            segment += width
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
