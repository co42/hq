import AppKit
import HQKit
import SwiftUI

/// A task's progress, every level under it (2026-12-07, Co): one part per state, done, doing, blocked, then the rest, each as
/// wide as its count, one fixed gap between two. On a top-level task's second line, then how many are doing; in the task's
/// window, how many are blocked too. Its words are in its tooltip.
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

    /// The counts after a header's bar: doing, and in the window blocked.
    private var counts: [(state: StateCount, count: Int)] {
        switch style {
        case .meter: []
        case .root: [(.doing, tally.doing)].filter { $0.count > 0 }
        case .window: [(.doing, tally.doing), (.blocked, tally.blocked)].filter { $0.count > 0 }
        }
    }

    /// Its parts' width, whole: a subtask's column is its bar's.
    var naturalWidth: CGFloat {
        switch style {
        case .meter: Metric.meterBar
        case .root, .window: Metric.rootBar + counts.reduce(0) { $0 + Space.md + $1.state.width($1.count) }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard started else { return }
        let (width, height) = style == .meter ? (Metric.meterBar, Space.xs) : (Metric.rootBar, Metric.rootBarHeight)
        drawBar(NSRect(x: 0, y: (bounds.height - height) / 2, width: width, height: height))
        var x = width
        for (state, count) in counts {
            x += Space.md
            state.draw(count, in: NSRect(x: x, y: 0, width: state.width(count), height: bounds.height))
            x += state.width(count)
        }
    }

    /// A part per state that has tasks, as wide as its count, never thinner than its rounded ends.
    private func drawBar(_ bar: NSRect) {
        let parts = [(tally.done, Ink.success.mark.ns), (tally.doing, Ink.motion.mark.ns), (tally.blocked, Ink.danger.mark.ns),
                     (tally.rest, Ink.track.ns)].filter { $0.0 > 0 }
        let height = bar.height
        let free = max(bar.width - Metric.progressGap * CGFloat(parts.count - 1) - height * CGFloat(parts.count), 0)
        var x = bar.minX
        for (count, color) in parts {
            let width = height + free * CGFloat(count) / CGFloat(tally.total)
            fill(NSBezierPath(roundedRect: NSRect(x: x, y: bar.minY, width: width, height: height), xRadius: height / 2, yRadius: height / 2), color)
            x += width + Metric.progressGap
        }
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
