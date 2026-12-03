import AppKit
import HQKit
import SwiftUI

/// A PR's checks as one glyph (T-870): a green check disc once passed, a red x disc and how many failed, an accent ring
/// that turns while they run. Its tooltip counts them and names each failing one's CI and job.
struct ChecksGlyph: View {
    let item: GitHubItem
    /// Its failing checks, once read.
    var failing: [GitHubItem.Check]?
    /// Its tooltip, when it says more than its checks: a PR row's gives its review too (T-945).
    var help: String? = nil

    /// Failing checks the tooltip names, then "and 3 more".
    static let named = 12

    var body: some View {
        HStack(spacing: Space.xs) {
            switch item.checks {
            case .passed: KitIcon.checkPassed.image(Metric.iconRow).foregroundStyle(Ink.done).frame(width: Metric.glyphSlot)
            case .failed:
                KitIcon.checkFailed.image(Metric.iconRow).foregroundStyle(Ink.failed).frame(width: Metric.glyphSlot)
                if let count = item.checkCount?.failed, count > 0 {
                    Text("\(count)").monospacedDigit().foregroundStyle(Ink.failedText).fixedSize()
                }
            case .running: SpinningIcon(icon: .workingRing, color: Ink.motionNS).frame(width: Metric.glyphSlot)
            case .none: EmptyView()
            }
        }
        .kitType(.meta)
        .frame(height: Metric.glyphSlot)
        // On a title line, centered on its text.
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + Space.xs }
        .help(help ?? Self.help(item, failing: failing))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.summary(item))
        .uiTestAnchor("checks:\(item.url)")
    }

    /// "Checks failed: 3 of 92", "Checks running: 4 of 92", "Checks passed: 92".
    static func summary(_ item: GitHubItem) -> String {
        let count = item.checkCount
        switch item.checks {
        case .passed: return count.map { "Checks passed: \($0.total)" } ?? "Checks passed"
        case .failed: return count.map { "Checks failed: \($0.failed) of \($0.total)" } ?? "Checks failed"
        case .running: return count.map { "Checks running: \($0.running) of \($0.total)" } ?? "Checks running"
        case .none: return "No checks"
        }
    }

    /// The summary, then each failing check's CI and job, a line each.
    static func help(_ item: GitHubItem, failing: [GitHubItem.Check]?) -> String {
        guard item.checks == .failed, let failing, !failing.isEmpty else { return summary(item) }
        let lines = failing.prefix(named).map { check in LineCut.line(check.workflow.map { "\($0) · \(check.name)" } ?? check.name) }
        // Past the named ones, and past the first 100 checks GitHub sends.
        let more = max(failing.count, item.checkCount?.failed ?? 0) - lines.count
        return ([summary(item)] + lines + (more > 0 ? ["and \(more) more"] : [])).joined(separator: "\n")
    }
}

/// An icon that turns on Core Animation while `spinning`: running checks, Refresh and Reload while they load. Still in
/// test copies (`Motion.still`).
struct SpinningIcon: NSViewRepresentable {
    let icon: KitIcon
    var box: CGFloat = Metric.iconRow
    let color: NSColor
    var spinning = true

    func makeNSView(context: Context) -> SpinningIconView { SpinningIconView() }

    func updateNSView(_ view: SpinningIconView, context: Context) {
        view.show(icon, box: box, color: color, spinning: spinning)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SpinningIconView, context: Context) -> CGSize? {
        CGSize(width: box, height: box)
    }
}

/// The icon as a mask over its color, in a layer that turns about its center.
final class SpinningIconView: NSView {
    private let tint = StillLayer()
    private let shape = StillLayer()
    private var icon: KitIcon?
    private var box: CGFloat = 0
    private var color = NSColor.secondaryLabelColor
    private var spinning = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(tint)
        tint.mask = shape
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Turning now, on the render server.
    var spins: Bool { tint.animation(forKey: "spin") != nil }

    func show(_ icon: KitIcon, box: CGFloat, color: NSColor, spinning: Bool) {
        if icon != self.icon || box != self.box {
            self.icon = icon
            self.box = box
            needsLayout = true
        }
        if color != self.color {
            self.color = color
            needsDisplay = true
        }
        self.spinning = spinning
        spin()
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance { tint.backgroundColor = color.cgColor }
    }

    override func layout() {
        super.layout()
        let side = min(box, bounds.width, bounds.height)
        tint.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        shape.frame = tint.bounds
        let scale = window?.backingScaleFactor ?? 2
        shape.contentsScale = scale
        shape.contents = icon?.nsImage(box: box)?.layerContents(forContentsScale: scale)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
        spin()
    }

    /// Clockwise, a turn per `Motion.spinTurn`; a layer that left its window starts again.
    private func spin() {
        guard spinning, !Motion.still, window != nil else {
            tint.removeAnimation(forKey: "spin")
            return
        }
        guard !spins else { return }
        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = 0
        animation.toValue = -2 * Double.pi
        animation.duration = Motion.spinTurn
        animation.repeatCount = .infinity
        animation.preferredFrameRateRange = Motion.faceFrameRate
        tint.add(animation, forKey: "spin")
    }
}
