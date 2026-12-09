import AppKit
import HQKit
import QuartzCore
import SwiftUI

/// A face as Core Animation layers, in a flipped view. Still, it's one image; working, its head's parts sway on the
/// render server, so HQ draws nothing per frame.
@MainActor final class FaceLayer: StillLayer {
    private struct Shown: Equatable {
        var spec: FaceSpec
        var theme: Look.Theme
        var size: CGFloat
        var ended: Bool
        var working: Bool
        var scale: CGFloat
    }

    private var shown: Shown?
    private var parts: [FaceArt.Part: StillLayer] = [:]
    /// Grid units drawn around the head's parts: what the sway brings in from outside the face.
    private static let margin: CGFloat = 8
    /// Steps of the sway's keyframes, over one sway.
    private static let steps = 60

    /// A drawing: a whole face (`part` nil) or one of its parts.
    private struct Drawing: Hashable {
        var spec: FaceSpec
        var theme: Look.Theme
        var part: FaceArt.Part?
        var size: CGFloat
        var ended: Bool
        var scale: CGFloat
    }

    /// Faces already drawn: rows and cards show the same few faces again and again.
    private static var drawings: [Drawing: CGImage] = [:]
    private static let drawingsKept = 400

    nonisolated override init() { super.init() }

    nonisolated override init(layer: Any) { super.init(layer: layer) }

    nonisolated required init?(coder: NSCoder) { fatalError() }

    /// Shows the face at `size` in the theme's colors, drawn for a `scale` backing.
    func show(_ spec: FaceSpec, size: CGFloat, ended: Bool = false, working: Bool = false, scale: CGFloat) {
        let theme = ThemeChoice.theme, colors = ThemeSpec.of(theme).faceColors
        let next = Shown(spec: spec, theme: theme, size: size, ended: ended, working: working && !ended, scale: max(scale, 1))
        guard next != shown else { return }
        shown = next
        contentsScale = next.scale
        if next.working {
            contents = nil
            mask = mask ?? StillShapeLayer()
            (mask as? CAShapeLayer)?.path = FaceArt.squircle(size)
            mask?.frame = CGRect(x: 0, y: 0, width: size, height: size)
            mask?.contentsScale = next.scale
            let unit = size / FaceArt.grid
            for part in FaceArt.Part.allCases {
                let layer = parts[part] ?? StillLayer()
                if parts[part] == nil {
                    parts[part] = layer
                    addSublayer(layer)
                }
                let inset = part.sways ? Self.margin : 0
                let side = size + inset * unit * 2
                layer.frame = CGRect(x: -inset * unit, y: -inset * unit, width: side, height: side)
                layer.contentsScale = next.scale
                layer.contents = Self.drawing(Drawing(spec: spec, theme: theme, part: part, size: size, ended: false, scale: next.scale), side: side) { ctx in
                    FaceArt.draw(part, of: spec, colors: colors, size: size, in: ctx, origin: CGPoint(x: inset, y: inset))
                }
            }
            sway()
        } else {
            for layer in parts.values { layer.removeFromSuperlayer() }
            parts = [:]
            mask = nil
            contents = Self.drawing(Drawing(spec: spec, theme: theme, size: size, ended: ended, scale: next.scale), side: size) { ctx in
                FaceArt.draw(spec, colors: colors, in: ctx, rect: CGRect(x: 0, y: 0, width: size, height: size), ended: ended)
            }
        }
    }

    var isWorking: Bool { shown?.working == true }
    /// The theme whose colors it shows.
    var theme: Look.Theme? { shown?.theme }
    /// The images it shows: its own, or its parts' while it works.
    var drawn: [AnyObject] { ([contents] + parts.values.map(\.contents)).compactMap { $0.map { $0 as AnyObject } } }

    /// Each of the head's parts has its sway.
    var sways: Bool {
        let swaying = parts.filter { $0.key.sways }.values
        return !swaying.isEmpty && swaying.allSatisfy { $0.animation(forKey: "sway") != nil }
    }

    /// Starts the sway again, at the point it has reached by the clock: after the layer left a window, say.
    func resume() {
        if shown?.working == true { sway() }
    }

    /// The head's parts sway from the chin; each face starts at its own point of the sway, as `FaceArt.sway` says. Upright under `Motion.still`.
    private func sway() {
        guard let shown else { return }
        guard !Motion.still else { return parts.values.forEach { $0.removeAnimation(forKey: "sway") } }
        let unit = shown.size / FaceArt.grid
        let center = CGPoint(x: FaceArt.grid / 2, y: FaceArt.grid / 2)
        let values = (0...Self.steps).map { step in
            // The head's motion on the grid, about the layer's center instead of the grid's corner.
            let motion = FaceArt.headMotion(Double(step) / Double(Self.steps))
            let moved = center.applying(motion)
            let transform = CGAffineTransform(a: motion.a, b: motion.b, c: motion.c, d: motion.d,
                                              tx: (moved.x - center.x) * unit, ty: (moved.y - center.y) * unit)
            return NSValue(caTransform3D: CATransform3DMakeAffineTransform(transform))
        }
        for (part, layer) in parts where part.sways {
            let animation = CAKeyframeAnimation(keyPath: "transform")
            animation.values = values
            animation.duration = Motion.faceSway
            animation.repeatCount = .infinity
            animation.preferredFrameRateRange = Motion.faceFrameRate
            animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - FaceArt.sway(shown.spec, at: .now) * Motion.faceSway
            layer.add(animation, forKey: "sway")
        }
    }

    /// A `side` square drawn on a top-left origin grid, at `scale` pixels per point.
    private static func drawing(_ drawing: Drawing, side: CGFloat, draw: (CGContext) -> Void) -> CGImage? {
        if let image = drawings[drawing] { return image }
        guard let image = image(side: side, scale: drawing.scale, draw: draw) else { return nil }
        if drawings.count >= drawingsKept { drawings.removeAll(keepingCapacity: true) }
        drawings[drawing] = image
        return image
    }

    private static func image(side: CGFloat, scale: CGFloat, draw: (CGContext) -> Void) -> CGImage? {
        let pixels = Int((side * scale).rounded(.up))
        guard pixels > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(pixels))
        ctx.scaleBy(x: scale, y: -scale)
        draw(ctx)
        return ctx.makeImage()
    }
}

/// One face: a flipped view around a `FaceLayer`, with its badge on its own layers, cut into the face by a ring of the
/// content's color. Clicks go through it.
class FaceView: NSView {
    let face = FaceLayer()
    private let badgeRing = StillShapeLayer()
    private let badgeDisc = StillShapeLayer()
    private var spec: FaceSpec?
    private var ended = false
    private var working = false
    private var badge: FaceArt.Badge?
    private struct BadgeShown: Equatable {
        var size: CGFloat
        var badge: FaceArt.Badge?
        var ring: CGColor
        var disc: CGColor?
        var scale: CGFloat
    }

    /// What the badge's layers show: a view laid out again with nothing new leaves them alone.
    private var badgeShown: BadgeShown?

    nonisolated override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(face)
        for part in [badgeRing, badgeDisc] {
            part.isHidden = true
            layer?.addSublayer(part)
        }
        // The theme sets the face's colors and the badge's ring, the page's color.
        NotificationCenter.default.addObserver(self, selector: #selector(lookChanged), name: Look.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(motionChanged), name: Motion.changed, object: nil)
    }

    @objc private func lookChanged() { update() }

    @objc private func motionChanged() { face.resume() }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ spec: FaceSpec, ended: Bool, working: Bool, badge: FaceArt.Badge? = nil) {
        self.spec = spec
        self.ended = ended
        self.working = working
        self.badge = badge
        update()
    }

    override func layout() {
        super.layout()
        update()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        update()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        update()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { face.resume() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func update() {
        guard let spec, bounds.width > 0 else { return }
        let size = min(bounds.width, bounds.height)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        face.frame = bounds
        face.show(spec, size: size, ended: ended, working: working, scale: scale)
        var ring: CGColor = .clear
        var disc: CGColor?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ring = Ink.content.ns.cgColor
            disc = badge.map { ($0 == .failed ? Ink.danger.mark.ns : Ink.attention.mark.ns).cgColor }
        }
        let next = BadgeShown(size: size, badge: badge, ring: ring, disc: disc, scale: scale)
        guard next != badgeShown else { return }
        badgeShown = next
        badgeRing.isHidden = disc == nil
        badgeDisc.isHidden = disc == nil
        guard let disc else { return }
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        let side = FaceArt.badgeSide(size)
        let circle = CGRect(x: rect.maxX - side + 2, y: rect.maxY - side + 2, width: side, height: side) // grid: ok drawn mark
        badgeRing.path = CGPath(ellipseIn: circle.insetBy(dx: -2, dy: -2), transform: nil)
        badgeRing.fillColor = ring
        badgeDisc.path = CGPath(ellipseIn: circle, transform: nil)
        badgeDisc.fillColor = disc
        for part in [badgeRing, badgeDisc] {
            part.frame = rect
            part.contentsScale = scale
        }
    }
}
