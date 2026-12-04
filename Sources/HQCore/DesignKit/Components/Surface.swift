import AppKit
import SwiftUI

/// A raised card (DESIGN.md §12): the surface fill, a hairline, a contact shadow and a soft far one.
/// `glow` makes it shine in a color instead (needs the user, failed, new), breathing while `breathing`;
/// `lifted` deepens the shadow under the pointer.
struct SurfaceModifier: ViewModifier {
    var radius: CGFloat = Radius.card
    var glow: Color?
    var breathing = false
    var lifted = false
    /// A tint over the surface: selection, a drop target.
    var tint: Color?
    /// A faint light from its leading side while state light is on (Settings › Appearance): a working session.
    var wash: Color?
    /// Never frosted: a bar that floats over rows.
    var solid = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                SurfaceBody(shape: shape, glow: glow, breathing: breathing, lifted: lifted, tint: tint, wash: wash, solid: solid)
            }
            .overlay {
                shape.strokeBorder(glow.map { AnyShapeStyle($0.opacity(Recipe.edge)) } ?? AnyShapeStyle(Ink.cardHairline.color), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

private struct SurfaceBody: View {
    let shape: RoundedRectangle
    let glow: Color?
    let breathing: Bool
    let lifted: Bool
    let tint: Color?
    let wash: Color?
    let solid: Bool

    /// The glow held once the user looked, and its peak while it breathes.
    private static let hold = 0.2
    private static let peak = 0.5

    var body: some View {
        let light = Look.shared.stateLight ? Look.shared.stateStrength : nil
        if let glow, breathing {
            // The breath crossfades on the render server from the glow held to the glow at its peak.
            ZStack {
                halo(base(glow, light), glow, Self.hold, light)
                BreathingGlow(key: [shape.cornerSize.width, glow, light, lifted, tint, wash, solid, Look.shared.cardOpacity, Look.shared.lit,
                                    Look.shared.workingLight, Look.shared.workingStrength] as [AnyHashable?],
                              peak: AnyView(halo(base(glow, light), glow, Self.peak, light)))
            }
        } else if let glow {
            halo(base(glow, light), glow, Self.hold, light)
        } else {
            base(nil, light)
        }
    }

    /// The glow around the card; with state light, stronger and fallen a little below it, as light on the page.
    private func halo(_ card: some View, _ glow: Color, _ strength: Double, _ light: Double?) -> some View {
        card.shadow(color: glow.opacity(min(1, strength * (light.map { 1.4 * $0 } ?? 1))),
                    radius: light == nil ? Metric.glowRadius : Metric.glowRadius * 1.4,
                    y: light == nil ? 0 : Metric.glowFall)
    }

    private func base(_ glow: Color?, _ light: Double?) -> some View {
        let look = Look.shared
        let opacity = solid ? 1 : look.cardOpacity
        return ZStack {
            shadows(look.lit, frosted: opacity < 1)
            if opacity < 1 { shape.fill(Ink.card.color.opacity(opacity)) }
            if let lit = look.lit {
                // The light falls down its fill, and catches its top edge just inside the hairline.
                shape.fill(LinearGradient(colors: [Ink.fallTop.color.opacity(min(1, lit)), Ink.fallBottom.color.opacity(min(1, lit))], startPoint: .top, endPoint: .bottom))
                shape.inset(by: 1).strokeBorder(LinearGradient(stops: [
                    .init(color: Ink.rim.color.opacity(min(1, 0.8 * lit)), location: 0),
                    .init(color: Ink.rim.color.opacity(0), location: 0.3),
                ], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            if let glow {
                if let light { shape.fill(Self.lit(glow, light, reach: 0.8)) } else { shape.fill(glow.opacity(Recipe.wash)) }
            } else if let wash, look.workingLight {
                // The working light: as the light of a card that needs the user, without its glow.
                shape.fill(Self.lit(wash, look.workingStrength, reach: 0.8))
            }
            if let tint { shape.fill(tint) }
        }
        .animation(Motion.lift, value: lifted)
    }

    /// The card's fill with its contact and far shadows; frosted, the shadows only, cut out under the card so the sky
    /// shows through it clean.
    @ViewBuilder private func shadows(_ lit: Double?, frosted: Bool) -> some View {
        let far = lifted ? Ink.shadowLifted.color : lit.map { Ink.shadowLit.color.opacity(min(1, $0)) } ?? Ink.shadowFar.color
        let radius = lifted ? Metric.shadowLiftRadius : lit == nil ? Metric.shadowFarRadius : Metric.shadowLitRadius
        let y = lifted ? Metric.shadowLiftY : lit == nil ? Metric.shadowFarY : Metric.shadowLitY
        let casting = shape.fill(Ink.card)
            .shadow(color: Ink.shadowNear.color, radius: Metric.shadowNearRadius, y: Metric.shadowNearY)
            .shadow(color: far, radius: radius, y: y)
            .animation(Motion.lift, value: lifted)
        if frosted {
            ZStack {
                casting
                shape.fill(.black).blendMode(.destinationOut)
            }
            .compositingGroup()
        } else {
            casting
        }
    }

    /// Light from the card's leading side, where its face is, fading across it.
    private static func lit(_ color: Color, _ strength: Double, reach: Double) -> LinearGradient {
        LinearGradient(stops: [
            .init(color: color.opacity(min(1, 0.22 * strength)), location: 0),
            .init(color: color.opacity(min(1, 0.07 * strength)), location: reach * 0.55),
            .init(color: color.opacity(0), location: reach),
        ], startPoint: .leading, endPoint: .trailing)
    }
}

extension View {
    /// Sits the view on a raised card.
    func surface(radius: CGFloat = Radius.card, glow: Color? = nil, breathing: Bool = false, lifted: Bool = false, tint: Color? = nil, wash: Color? = nil, solid: Bool = false) -> some View {
        modifier(SurfaceModifier(radius: radius, glow: glow, breathing: breathing, lifted: lifted, tint: tint, wash: wash, solid: solid))
    }

    /// A card in a list, selected as a task's card: a 2 pt accent ring and a faint accent tint while its list has the
    /// keyboard, gray without the ring otherwise (T-458).
    func listCard(selected: Bool, active: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return padding(Metric.cardPadding)
            .surface(tint: selected ? (active ? Ink.taskSelection.color : Ink.selectionInactive.color) : nil)
            .overlay { if selected && active { shape.strokeBorder(Ink.accent, lineWidth: Metric.selectionRing).allowsHitTesting(false) } }
            .contentShape(shape)
    }
}
