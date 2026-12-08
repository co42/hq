import AppKit
import SwiftUI

/// A row's kind as a small tile: a white glyph on a state's color (merged, a due reminder), else on the quiet gray; a
/// toggle that is on (an open stack's base) on the solid gray of a control that is on.
struct KindTile: View {
    let icon: KitIcon
    let tint: Color?
    var size = Metric.kindTile
    var on = false

    var body: some View {
        if let tint {
            glyph
                .foregroundStyle(Ink.onTile)
                .frame(width: size, height: size)
                .tileFill(tint, radius: Radius.chip)
        } else if on {
            glyph
                .foregroundStyle(Ink.onText)
                .frame(width: size, height: size)
                .tileFill(Ink.on.color, radius: Radius.chip)
        } else {
            glyph
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .background(Ink.sectionTile, in: RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
        }
    }

    private var glyph: some View { icon.image(size * Metric.iconMark / Metric.kindTile) }
}

extension View {
    /// A tile's fill: its tint as a gradient; with richer marks (Settings › Appearance), a gloss along its top edge and a
    /// soft shadow of its color.
    func tileFill(_ tint: Color, radius: CGFloat) -> some View { modifier(TileFill(tint: tint, radius: radius)) }
}

extension NSColor {
    /// The top of a mark lit from above (richer marks): this color, lighter.
    var markTop: NSColor { blended(withFraction: 0.3, of: .white) ?? self }
}

extension Color {
    /// A mark in this color: flat; with richer marks (Settings › Appearance), lit from above.
    var markFill: AnyShapeStyle {
        Look.shared.richMarks
            ? AnyShapeStyle(LinearGradient(colors: [mix(with: .white, by: 0.3), self], startPoint: .top, endPoint: .bottom))
            : AnyShapeStyle(self)
    }
}

private struct TileFill: ViewModifier {
    let tint: Color
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if Look.shared.richMarks {
            content
                .background(LinearGradient(colors: [tint.mix(with: .white, by: 0.25), tint, tint.mix(with: .black, by: 0.12)],
                                           startPoint: .top, endPoint: .bottom), in: shape)
                .overlay {
                    shape.strokeBorder(LinearGradient(colors: [Ink.onTile.color.opacity(0.5), Ink.onTile.color.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: Metric.hairline)
                }
                .shadow(color: tint.opacity(0.35), radius: Metric.shadowNearRadius * 2, y: Metric.shadowNearY)
        } else {
            content.background(tint.gradient, in: shape)
        }
    }
}

/// A symbol on a small tile: a page section's on the one quiet gray (T-906), a role's on its color.
struct SectionTile: View {
    let icon: KitIcon
    /// The role's color; none for a page section.
    var tint: Color?
    var size = Metric.sectionTile

    var body: some View {
        let radius = Radius.tile * size / Metric.sectionTile
        let glyph = icon.image(size * Metric.iconTile / Metric.sectionTile).frame(width: size, height: size)
        Group {
            if let tint {
                glyph.foregroundStyle(Ink.onTile).tileFill(tint, radius: radius)
            } else {
                glyph.foregroundStyle(.secondary)
                    .background(Ink.sectionTile, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        }
    }
}
