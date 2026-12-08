import AppKit
import SwiftUI

/// How a card is painted in the look (DESIGN.md §12): one spec for `surface()` and the outline's `CardsView`.
struct CardPaint: Equatable {
    struct Shadow: Equatable {
        let color: Ink.Paint
        let opacity: Double
        let radius: CGFloat
        let y: CGFloat
    }

    let fill: Ink.Paint
    /// How much of its fill stays: below 1 while frosted, the sky through it.
    let opacity: Double
    /// Its hairline, or a selection's ring.
    let edge: Ink.Paint
    let edgeWidth: CGFloat
    /// The contact shadow: none while frosted, where it would show under the card.
    let near: Bool
    let far: Shadow?
    /// The light down its fill and along its top rim, while cards are lit.
    let light: Double?

    var frosted: Bool { opacity < 1 }

    /// A raised card or a block's tray, painted alike (2026-12-04, T-1147, Co: the nesting and the shadow show the depth),
    /// a done task's flat card, or a block's selection, its tint and ring over its tray; `lifted` under the pointer; `solid` never frosted.
    static func resolve(_ kind: CardShape.Kind = .card, ring: CardShape.Ring? = nil, tint: CardShape.Tint? = nil, lifted: Bool = false, solid: Bool = false,
                        look: Look = .shared) -> CardPaint {
        let raised = kind == .card || kind == .tray
        let lit = raised ? look.lit : nil
        let fill = ring == .drop ? Ink.dropCard : kind == .selection ? tint.map(Self.paint) ?? Ink.clear : kind == .flat ? Ink.doneCard : Ink.card
        let ringed = ring == .selected || ring == .drop
        let far = !raised ? nil : lifted ? Shadow(color: Ink.shadowLifted, opacity: 1, radius: Metric.shadowLiftRadius, y: Metric.shadowLiftY)
            : lit.map { Shadow(color: Ink.shadowLit, opacity: min(1, $0), radius: Metric.shadowLitRadius, y: Metric.shadowLitY) }
            ?? Shadow(color: Ink.shadowFar, opacity: 1, radius: Metric.shadowFarRadius, y: Metric.shadowFarY)
        let opacity = raised && !solid && ring != .drop ? look.cardOpacity : 1
        return CardPaint(fill: fill, opacity: opacity,
                         edge: ringed ? Ink.accent : ring == .kept ? Ink.keptRing : Ink.cardHairline,
                         edgeWidth: ringed ? Metric.selectionRing : ring == .kept ? Metric.keptRing : kind == .selection ? 0 : 1,
                         near: raised && opacity == 1, far: far, light: lit)
    }

    private static func paint(_ tint: CardShape.Tint) -> Ink.Paint {
        switch tint {
        case .selected: Ink.taskSelection
        case .inactive: Ink.selectionInactive
        case .focus: Ink.hover
        }
    }
}
