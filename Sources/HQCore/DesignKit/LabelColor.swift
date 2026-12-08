import AppKit
import SwiftUI

/// A tag's, a project's or a role's color: one of the label hues, which mean nothing, picked by the user or given by the name.
nonisolated enum LabelColor: String, CaseIterable, Identifiable, Sendable {
    case mint, teal, cyan, blue, indigo, purple, pink, brown, gray

    /// A stored name, the status hues labels gave up (T-1005) as the nearest one left: red as pink, orange and yellow as
    /// brown, green as mint.
    init?(stored: String) {
        let name = stored.trimmingCharacters(in: .whitespaces).lowercased()
        if let color = LabelColor(rawValue: name) {
            self = color
            return
        }
        switch name {
        case "red": self = .pink
        case "orange", "yellow": self = .brown
        case "green": self = .mint
        default: return nil
        }
    }

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// Its tone in the theme shown.
    var baseNS: NSColor { ThemeSpec.ns { [self] in $0.labels[self] } }
    /// The label's text, in its hue, readable on its fill.
    var textNS: NSColor { Recipe.text(baseNS) }
    var base: Color { Color(nsColor: baseNS) }
    var text: Color { Color(nsColor: textNS) }

    /// A filled dot, for menus.
    var swatch: NSImage {
        let side = Metric.glyph - 2
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { [baseNS] rect in
            baseNS.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    /// The color a name gets until the user picks one, the same on every launch: the old palette's places, a retired hue
    /// as its nearest (T-1005), so a name keeps its color or the one next to it.
    static func automatic(_ name: String) -> LabelColor {
        let palette: [LabelColor] = [.blue, .purple, .pink, .brown, .mint, .teal, .indigo, .pink, .mint, .cyan, .brown]
        var hash: UInt64 = 5381
        for byte in name.lowercased().utf8 { hash = hash &* 33 &+ UInt64(byte) }
        return palette[Int(hash % UInt64(palette.count))]
    }
}

/// A label's color as a dot: a tag's chip, a project's line in the Projects popover.
struct LabelDot: View {
    let color: LabelColor

    var body: some View {
        Circle().fill(color.base).frame(width: Metric.labelDot, height: Metric.labelDot)
    }
}

extension ThemeSpec.Labels {
    nonisolated subscript(color: LabelColor) -> Tone {
        switch color {
        case .mint: mint
        case .teal: teal
        case .cyan: cyan
        case .blue: blue
        case .indigo: indigo
        case .purple: purple
        case .pink: pink
        case .brown: brown
        case .gray: gray
        }
    }
}
