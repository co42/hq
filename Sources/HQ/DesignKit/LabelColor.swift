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

    var tone: Tone {
        switch self {
        case .mint: Palette.mint
        case .teal: Palette.teal
        case .cyan: Palette.cyan
        case .blue: Palette.blue
        case .indigo: Palette.indigo
        case .purple: Palette.purple
        case .pink: Palette.pink
        case .brown: Palette.brown
        case .gray: Palette.gray
        }
    }

    var baseNS: NSColor { tone.ns }
    /// The label's text, in its hue, readable on its fill.
    var textNS: NSColor { Recipe.text(baseNS) }
    var fillNS: NSColor { Recipe.fill(baseNS) }
    var base: Color { Color(nsColor: baseNS) }
    var text: Color { Color(nsColor: textNS) }
    var fill: Color { Color(nsColor: fillNS) }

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

/// A label on a neutral capsule, its color only in its mark: a dot for `#perf`, the tinted symbol for a project.
struct LabelChip: View {
    let text: String
    let color: LabelColor
    var icon: KitIcon?

    var body: some View {
        HStack(spacing: Space.xs + 1) {
            if icon == .tag || icon == nil {
                LabelDot(color: color)
            } else if let icon {
                icon.image(Metric.iconRow).foregroundStyle(color.text)
            }
            Text(text).lineLimit(1).foregroundStyle(.secondary)
        }
        .labelCapsule()
    }
}

/// A fact on a label's capsule, without a color: a session's folder and branch, its model and context (T-446).
struct FactChip: View {
    let text: String
    var truncation: Text.TruncationMode = .tail

    var body: some View {
        Text(text).lineLimit(1).truncationMode(truncation).foregroundStyle(.secondary).monospacedDigit()
            .labelCapsule()
    }
}

private extension View {
    func labelCapsule() -> some View {
        kitType(.secondary)
            .fontWeight(.medium)
            .padding(.horizontal, Space.xs + 2)
            .frame(height: Metric.chipHeight)
            .background(Ink.labelFill, in: Capsule())
    }
}

/// A label's color as a dot: a tag's chip, a project's line in the Projects popover.
struct LabelDot: View {
    let color: LabelColor

    var body: some View {
        Circle().fill(color.base).frame(width: Metric.labelDot, height: Metric.labelDot)
    }
}
