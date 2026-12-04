import AppKit
import SwiftUI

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
