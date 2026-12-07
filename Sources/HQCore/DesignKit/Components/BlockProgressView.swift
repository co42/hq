import AppKit
import HQKit
import SwiftUI

/// A task's progress, every level under it (2026-12-07, Co): a segment per task, done, doing, blocked, then the rest, up to
/// 10 in a subtask's column (24 on a top-level task's bar), then in proportion. In a subtask's column, then "3/7", green
/// once all are done; on a top-level task's second line, "1 of 7 done" and how many are doing; in the task's window, how
/// many are blocked too.
final class BlockProgressView: NSView {
    enum Style { case meter, root, window }

    var style: Style { didSet { if style != oldValue { needsDisplay = true } } }
    private(set) var tally = TaskFlow.Tally()
    var started: Bool { tally.total > 0 }

    init(_ style: Style = .meter) {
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
        toolTip = started ? tally.help : nil
        needsDisplay = true
    }

    /// "3/7", green once all are done.
    private var countText: NSAttributedString {
        let color = tally.done == tally.total ? Ink.success.text.ns : Ink.secondaryText.ns
        return NSAttributedString(string: "\(tally.done)/\(tally.total)", attributes: [.font: Self.digits(KitType.meta, .regular), .foregroundColor: color])
    }

    /// "2 of 5 done", its numbers strong.
    private var doneText: NSAttributedString {
        let plain: [NSAttributedString.Key: Any] = [.font: Self.digits(KitType.secondary, .regular), .foregroundColor: Ink.secondaryText.ns]
        let strong: [NSAttributedString.Key: Any] = [.font: Self.digits(KitType.secondary, .semibold), .foregroundColor: Ink.primaryText.ns]
        let text = NSMutableAttributedString(string: "\(tally.done)", attributes: strong)
        text.append(NSAttributedString(string: " of ", attributes: plain))
        text.append(NSAttributedString(string: "\(tally.total)", attributes: strong))
        text.append(NSAttributedString(string: " done", attributes: plain))
        return text
    }

    private static func digits(_ type: KitType, _ weight: NSFont.Weight) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: type.nsFont.pointSize, weight: weight)
    }

    /// "● 3 doing", and in the window "● 2 blocked".
    private var states: [(text: NSAttributedString, color: NSColor)] {
        let meta: [NSAttributedString.Key: Any] = [.font: KitType.secondary.nsFont, .foregroundColor: Ink.secondaryText.ns]
        var states = [(count: tally.doing, word: "doing", color: Ink.motion.mark.ns)]
        if style == .window { states.append((tally.blocked, "blocked", Ink.danger.mark.ns)) }
        return states.filter { $0.count > 0 }.map { (NSAttributedString(string: "\($0.count) \($0.word)", attributes: meta), $0.color) }
    }

    /// The dot before a state's count, and the room it takes with its gap.
    private static var dot: CGFloat { Space.sm - 2 }

    /// Its parts' width, whole: a subtask's column is the column's.
    var naturalWidth: CGFloat {
        switch style {
        case .meter: return Metric.meterColumn
        case .root, .window:
            return Metric.rootBar + Space.md + ceil(doneText.size().width)
                + states.reduce(0) { $0 + Space.md + Self.dot + Space.xs + ceil($1.text.size().width) }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard started else { return }
        switch style {
        case .meter:
            let bar = Space.xs
            drawBar(NSRect(x: 0, y: (bounds.height - bar) / 2, width: Metric.meterBar, height: bar), segments: 10)
            draw(countText, at: Metric.meterBar + Space.sm - 2)
        case .root, .window:
            let bar = Metric.rootBarHeight
            drawBar(NSRect(x: 0, y: (bounds.height - bar) / 2, width: Metric.rootBar, height: bar), segments: 24)
            var x = Metric.rootBar + Space.md
            x += draw(doneText, at: x)
            for (text, color) in states {
                x += Space.md
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: x, y: (bounds.height - Self.dot) / 2, width: Self.dot, height: Self.dot)).fill()
                x += Self.dot + Space.xs
                x += draw(text, at: x)
            }
        }
    }

    /// Draws a text centered on the height at `x`; its width.
    @discardableResult
    private func draw(_ text: NSAttributedString, at x: CGFloat) -> CGFloat {
        let size = text.size()
        text.draw(at: NSPoint(x: x, y: (bounds.height - size.height) / 2))
        return ceil(size.width)
    }

    /// The tasks by state: a segment each up to `segments`, else one capsule in proportion.
    private func drawBar(_ bar: NSRect, segments: Int) {
        let parts = [(tally.done, Ink.success.mark.ns), (tally.doing, Ink.motion.mark.ns), (tally.blocked, Ink.danger.mark.ns),
                     (tally.total - tally.done - tally.doing - tally.blocked, Ink.track.ns)]
        let radius = min(bar.height / 2, 2)
        if tally.total <= segments {
            let gap: CGFloat = 2
            let width = (bar.width - gap * CGFloat(tally.total - 1)) / CGFloat(tally.total)
            var x = bar.minX
            for (count, color) in parts {
                for _ in 0..<max(count, 0) {
                    fill(NSBezierPath(roundedRect: NSRect(x: x, y: bar.minY, width: width, height: bar.height), xRadius: radius, yRadius: radius), color)
                    x += width + gap
                }
            }
            return
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2).addClip()
        var x = bar.minX
        for (count, color) in parts where count > 0 {
            let width = bar.width * CGFloat(count) / CGFloat(tally.total)
            fill(NSBezierPath(rect: NSRect(x: x, y: bar.minY, width: width, height: bar.height)), color)
            x += width
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Richer marks (Settings › Appearance): lit from above; the track stays flat.
    private func fill(_ path: NSBezierPath, _ color: NSColor) {
        if Look.shared.richMarks, color != Ink.track.ns, let gradient = NSGradient(starting: color.markTop, ending: color) {
            gradient.draw(in: path, angle: 90)
        } else {
            color.setFill()
            path.fill()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
