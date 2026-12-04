import AppKit
import SwiftUI

/// One shape behind the outline's rows: a raised card, a done task's flat card, or a block's tray.
struct CardShape: Equatable {
    enum Kind: Equatable { case card, flat, tray }
    /// A selected card's accent ring, as a session card's, thinner and lighter among several
    /// when the focus is elsewhere (`kept`, 2026-11-20, T-708); the card a dragged task would drop onto (2026-11-10).
    enum Ring: Equatable { case selected, kept, drop }

    var rect: CGRect
    var radius: CGFloat
    var kind: Kind = .card
    var ring: Ring?
    /// What its layers are kept by: a card that moves keeps its own and slides, no other card takes them.
    var key = ""
    /// Unrelated to the selected tasks: faded (2026-11-10).
    var dimmed = false
}

/// Raised cards in AppKit, as Core Animation layers (DESIGN.md §12): the surface, its hairline, a contact and a far
/// shadow, the same as `surface()`; and the outline's trays and flat cards. The GPU draws them, so a view that scrolls
/// over them redraws nothing (T-337).
final class CardsView: NSView {
    /// One card's layers: its far shadow, its body (fill, hairline, contact shadow), and the light on it while lit.
    private final class Card {
        /// The far shadow, over the page's own color while the card isn't frosted: a done or faded card shows that
        /// through it, never the sky. Fading dims its shadow only.
        let far = CALayer()
        let body = CALayer()
        /// The far shadow's strength, and the card's fade (1, or `Motion.dimmedOpacity`): the shadow shows their product.
        var farShadow: Float = 0
        var fade: Float = 1
        /// Frosted: the far shadow cut out under the card, so the sky shows through it clean.
        let cut = CAShapeLayer()
        /// Lit: the light down its fill, and its rim along the top edge.
        let fall = CAGradientLayer()
        let rim = CAShapeLayer()
        let rimFade = CAGradientLayer()

        init() {
            cut.fillRule = .evenOdd
            rim.fillColor = nil
            rim.lineWidth = 1
            rimFade.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
            rimFade.locations = [0, 0.3]
            rim.mask = rimFade
            body.addSublayer(fall)
            body.addSublayer(rim)
        }

        /// Its light's and its cut's shapes, for a card of this size.
        func shape(_ size: CGSize, radius: CGFloat) {
            let bounds = CGRect(origin: .zero, size: size)
            fall.frame = bounds
            fall.cornerRadius = radius
            fall.cornerCurve = .continuous
            rim.frame = bounds
            rim.path = CGPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), cornerWidth: radius - 1.5, cornerHeight: radius - 1.5, transform: nil)
            rimFade.frame = bounds
            let reach = Metric.shadowLitRadius * 3
            cut.frame = bounds.insetBy(dx: -reach, dy: -reach)
            let path = CGMutablePath()
            path.addRect(CGRect(origin: .zero, size: cut.frame.size))
            path.addRoundedRect(in: bounds.offsetBy(dx: reach, dy: reach), cornerWidth: radius, cornerHeight: radius)
            cut.path = path
        }
    }

    private var cards: [String: Card] = [:]
    private(set) var shapes: [CardShape] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        NotificationCenter.default.addObserver(self, selector: #selector(lookChanged), name: Look.changed, object: nil)
    }

    @objc private func lookChanged() { paint() }

    /// Each raised card's fill alpha and whether its rim shows: the UI test reads them.
    var raised: [(alpha: CGFloat, rim: Bool)] {
        shapes.enumerated().filter { $0.element.kind == .card }.compactMap { index, shape in
            cards[shape.key.isEmpty ? "#\(index)" : shape.key].map { ($0.body.backgroundColor?.alpha ?? 0, !$0.rim.isHidden) }
        }
    }

    /// The cards, trays aside, whose layers let what's under them through while they aren't frosted: the UI test reads them.
    var seeThrough: [String] {
        guard Look.shared.cardOpacity == 1 else { return [] }
        return shapes.enumerated().filter { $0.element.kind != .tray }.compactMap { index, shape in
            let key = shape.key.isEmpty ? "#\(index)" : shape.key
            guard let card = cards[key] else { return nil }
            let ground = card.far.opacity == 1 && card.far.backgroundColor?.alpha == 1
            let body = card.body.opacity == 1 && card.body.backgroundColor?.alpha == 1
            return ground || body ? nil : "\(key) \(shape.kind) body \(card.body.opacity)×\(card.body.backgroundColor?.alpha ?? 0)"
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The shapes, each on the layers it had: `animated`, they slide and fade with the rows around them; new ones fade in.
    func show(_ shapes: [CardShape], animated: Bool = false) {
        let keyed = shapes.enumerated().map { index, shape in shape.key.isEmpty ? "#\(index)" : shape.key }
        guard shapes != self.shapes || Set(keyed) != Set(cards.keys) else { return }
        self.shapes = shapes
        CATransaction.begin()
        if animated, !Motion.still {
            CATransaction.setAnimationDuration(Motion.rowsSeconds)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        for (index, (key, shape)) in zip(keyed, shapes).enumerated() {
            let fresh = cards[key] == nil
            let card = cards[key] ?? Card()
            if fresh {
                cards[key] = card
                layer?.addSublayer(card.far)
                layer?.addSublayer(card.body)
            }
            let path = CGPath(roundedRect: CGRect(origin: .zero, size: shape.rect.size), cornerWidth: shape.radius, cornerHeight: shape.radius, transform: nil)
            CATransaction.begin()
            // A new card starts where it lands; only its fade shows.
            if fresh { CATransaction.setDisableActions(true) }
            for (offset, part) in [card.far, card.body].enumerated() {
                part.zPosition = CGFloat(index * 2 + offset)
                part.frame = shape.rect
                part.shadowPath = path
                part.cornerRadius = shape.radius
                part.cornerCurve = .continuous
                if fresh, animated { part.opacity = 0 }
            }
            card.shape(shape.rect.size, radius: shape.radius)
            card.body.shadowRadius = Metric.shadowNearRadius
            card.body.shadowOffset = CGSize(width: 0, height: Metric.shadowNearY)
            card.body.borderWidth = shape.ring == .selected || shape.ring == .drop ? Metric.selectionRing : shape.ring == .kept ? Metric.keptRing : 1
            CATransaction.commit()
            let opacity: Float = shape.dimmed ? Float(Motion.dimmedOpacity) : 1
            if card.body.opacity != opacity || fresh {
                // Dimming fades on its own, also when the rows don't move.
                CATransaction.begin()
                // A card that just came in without the rows moving shows at once.
                CATransaction.setDisableActions((fresh && !animated) || Motion.still)
                if !animated { CATransaction.setAnimationDuration(Motion.appearSeconds) }
                card.body.opacity = opacity
                // The far layer fades in with a new card and never dims, its ground showing through a faded card.
                card.far.opacity = 1
                card.fade = opacity
                card.far.shadowOpacity = card.farShadow * opacity
                CATransaction.commit()
            }
        }
        let kept = Set(keyed)
        for (key, card) in cards where !kept.contains(key) {
            card.body.removeFromSuperlayer()
            card.far.removeFromSuperlayer()
            cards[key] = nil
            painted[key] = nil
        }
        CATransaction.commit()
        paint()
    }

    /// Where a dragged task would land between cards: an accent line with a ring at its start, over the cards
    /// (2026-11-10: the cards hold still under a drag). Nil hides it.
    private(set) var dropLine: CGRect?
    private lazy var dropLayer: DropLineLayer = {
        let line = DropLineLayer()
        layer?.addSublayer(line)
        return line
    }()

    func showDropLine(_ rect: CGRect?) {
        guard rect != dropLine else { return }
        dropLine = rect
        dropLayer.show(rect.map(DropLine.init(across:)), in: effectiveAppearance)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        painted = [:]
        paint()
    }

    /// What each card was painted with: a card resized, moved or unchanged keeps its colors (T-891).
    private struct Paint: Equatable {
        var kind: CardShape.Kind
        var ring: CardShape.Ring?
        var lit: Double?
        var opacity: Double
        /// The accent the rings take: Settings › Appearance may change it.
        var accent: NSColor
    }

    private var painted: [String: Paint] = [:]

    /// A color, resolved in the current appearance, its alpha scaled.
    private static func scaled(_ color: NSColor, _ factor: Double) -> CGColor {
        guard let rgb = color.usingColorSpace(.sRGB) else { return color.cgColor }
        return rgb.withAlphaComponent(min(1, rgb.alphaComponent * factor)).cgColor
    }

    /// The colors in this view's appearance.
    private func paint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let look = Look.shared
        let lit = look.lit
        let opacity = look.cardOpacity
        let accent = Ink.accent.ns
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for (index, shape) in shapes.enumerated() {
                let key = shape.key.isEmpty ? "#\(index)" : shape.key
                guard let card = cards[key] else { continue }
                let paint = Paint(kind: shape.kind, ring: shape.ring, lit: lit, opacity: opacity, accent: accent)
                guard painted[key] != paint else { continue }
                painted[key] = paint
                let raised = shape.kind == .card
                let frosted = raised && opacity < 1 && shape.ring != .drop
                card.far.shadowColor = (lit == nil ? Ink.shadowFar.ns : Ink.shadowLit.ns).cgColor
                card.farShadow = raised ? Float(min(1, lit ?? 1)) : 0
                card.far.shadowOpacity = card.farShadow * card.fade
                card.far.shadowRadius = lit == nil ? Metric.shadowFarRadius : Metric.shadowLitRadius
                card.far.shadowOffset = CGSize(width: 0, height: lit == nil ? Metric.shadowFarY : Metric.shadowLitY)
                card.far.mask = frosted ? card.cut : nil
                // The ground: frosted cards let the sky through, and a tray is a shade of what's under it.
                card.far.backgroundColor = shape.kind == .tray || opacity < 1 ? nil : Ink.content.ns.cgColor
                let fill = shape.ring == .drop ? Ink.dropCard.ns : shape.kind == .tray ? (opacity < 1 ? Ink.trayFrosted.ns : Ink.tray.ns)
                    : shape.kind == .flat ? Ink.doneCard.ns : Ink.card.ns
                card.body.backgroundColor = frosted ? Self.scaled(fill, opacity) : fill.cgColor
                card.body.borderColor = (shape.ring == .selected || shape.ring == .drop ? Ink.accent.ns : shape.ring == .kept ? Ink.keptRing.ns : Ink.cardHairline.ns).cgColor
                card.body.shadowColor = Ink.shadowNear.ns.cgColor
                // A see-through card would show its contact shadow under it.
                card.body.shadowOpacity = raised && !frosted ? 1 : 0
                let light = raised ? lit : nil
                card.fall.isHidden = light == nil
                card.rim.isHidden = light == nil
                if let light {
                    card.fall.colors = [Self.scaled(Ink.fallTop.ns, light),
                                        Self.scaled(Ink.fallBottom.ns, light)]
                    card.rim.strokeColor = Self.scaled(Ink.rim.ns, 0.8 * light)
                }
            }
        }
        CATransaction.commit()
    }
}
