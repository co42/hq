import AppKit
import SwiftUI

/// A theme's faces (DESIGN.md §12, Type): its text face and its mono, each nil for SF.
nonisolated struct TypeFaces: Sendable {
    /// A bundled family, drawn in place of SF at the same text style.
    struct Face: Sendable {
        let family: String
        /// Its size against SF's at a text style's point size, so it reads as large.
        let scale: CGFloat
        /// What it draws for SF's semibold: a face whose semibold is its medium takes its bold.
        var semibold: Font.Weight = .semibold

        /// The weight it draws for one of SF's.
        func weight(_ weight: Font.Weight) -> Font.Weight { weight == .semibold ? semibold : weight }

        func font(size: CGFloat, weight: Font.Weight) -> Font {
            .custom(family, fixedSize: size * scale).weight(self.weight(weight))
        }

        /// The same instance SwiftUI picks for `font`: a variable face by its weight axis, a static one by its traits.
        func nsFont(size: CGFloat, weight: Font.Weight) -> NSFont? {
            let (trait, axis): (NSFont.Weight, Double) = switch self.weight(weight) {
            case .medium: (.medium, 500)
            case .semibold: (.semibold, 600)
            case .bold: (.bold, 700)
            default: (.regular, 400)
            }
            let attributes: [NSFontDescriptor.AttributeName: Any] = [
                .family: family, .traits: [NSFontDescriptor.TraitKey.weight: trait], .variation: [Self.weightAxis: axis],
            ]
            return NSFont(descriptor: NSFontDescriptor(fontAttributes: attributes), size: size * scale)
        }

        /// OpenType's `wght`.
        private static let weightAxis = 0x7767_6874
    }

    var text: Face?
    var mono: Face?

    static var current: TypeFaces { ThemeSpec.current.faces }
}

/// What sizes and fonts are made from: the zoom and the theme's faces. A root made again at either's change keys on it.
nonisolated struct TypeKey: Hashable, Sendable {
    var zoom: CGFloat
    var theme: Look.Theme

    static var current: TypeKey { TypeKey(zoom: Zoom.factor, theme: ThemeChoice.theme) }
}
