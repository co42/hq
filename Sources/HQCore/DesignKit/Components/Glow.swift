import AppKit
import SwiftUI

/// The surface at its peak glow, drawn by SwiftUI in its own view, whose opacity Core Animation moves over the surface below.
struct BreathingGlow: NSViewRepresentable {
    /// Everything `peak` is drawn from: the glow is made again only when it changes.
    let key: AnyHashable
    let peak: AnyView

    func makeNSView(context: Context) -> BreathingView { BreathingView() }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BreathingView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }

    func updateNSView(_ view: BreathingView, context: Context) {
        let scheme = context.environment.colorScheme
        // Increase Contrast turns the look's lit and frosted cards off.
        view.show([key, scheme, context.environment.colorSchemeContrast] as [AnyHashable]) { AnyView(peak.environment(\.colorScheme, scheme)) }
    }
}

final class BreathingView: NSView {
    /// How far the glow reaches past the surface.
    static var spread: CGFloat { Metric.glowRadius * 4 }
    private let host = HostedRoot()

    nonisolated override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(host)
        NotificationCenter.default.addObserver(self, selector: #selector(motionChanged), name: Motion.changed, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Drawn, and breathing.
    var breathes: Bool { host.layer?.animation(forKey: "breathe") != nil }

    /// The zoom its peak was drawn at.
    var drawnZoom: CGFloat? { host.drawnZoom }

    func show(_ key: AnyHashable, _ peak: () -> AnyView) {
        host.show(key) { AnyView(peak().padding(Self.spread)) }
    }

    override func layout() {
        super.layout()
        host.frame = bounds.insetBy(dx: -Self.spread, dy: -Self.spread)
        if !breathes, !Motion.still { breathe() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { breathe() }
    }

    @objc private func motionChanged() { breathe() }

    /// From the glow held (none of this view) to its peak and back, eased as SwiftUI eases; held still under `Motion.still`.
    private func breathe() {
        guard let layer = host.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = Motion.still ? 0 : 1
        CATransaction.commit()
        guard !Motion.still else { return layer.removeAnimation(forKey: "breathe") }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0
        animation.toValue = 1
        animation.duration = Motion.blinkHalf
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: "breathe")
    }
}
