import AppKit
import SwiftUI

/// A chip (DESIGN.md §12): a label, a fact, a task's key or the task one waits on, on a neutral capsule, its color only in
/// its mark. One spec for SwiftUI's chips and the ones the task list draws in AppKit.
enum ChipStyle {
    /// What comes before a chip's text: a tag's color dot, or a symbol in its color.
    enum Mark {
        case dot(NSColor)
        case icon(NSImage, NSColor)
    }

    static var height: CGFloat { Metric.chipHeight }
    /// Inside the capsule, on each side.
    static var padding: CGFloat { Metric.pillPadding }
    /// Between the mark and the text.
    static var gap: CGFloat { Space.xs }
    /// The width a symbol takes before the text.
    static var markSide: CGFloat { Metric.pillIcon }
    static let fill = Ink.neutralFill
    static let text = Ink.secondaryText
    /// Regular, as the task list draws it (2026-12-04, T-1077, Co).
    static var font: Font { KitType.secondary.font }
    static var nsFont: NSFont { KitType.secondary.nsFont }
    /// A symbol before the text in SwiftUI: drawn at the task list's mark size, centered in its slot.
    static func mark(_ icon: KitIcon) -> some View {
        icon.image(Metric.iconMark).frame(width: markSide, height: markSide)
    }

    /// A chip's width around text `textWidth` wide; without its capsule, its mark and text alone.
    static func width(text textWidth: CGFloat, mark: Mark?, capsule: Bool = true, padding: CGFloat = padding) -> CGFloat {
        textWidth + (mark.map { side($0) + (textWidth > 0 ? gap : 0) } ?? 0) + (capsule ? 2 * padding : 0)
    }

    /// Draws a chip in `rect`: its capsule, then its mark and its text, centered on its height.
    static func draw(_ text: String, font: NSFont, mark: Mark?, in rect: NSRect, capsule: Bool = true, padding: CGFloat = padding) {
        if capsule {
            fill.ns.setFill()
            rect.fillCapsule()
        }
        var x = rect.minX + (capsule ? padding : 0)
        if let mark {
            let side = side(mark)
            let slot = NSRect(x: x, y: rect.midY - side / 2, width: side, height: side)
            switch mark {
            case let .dot(color):
                color.setFill()
                NSBezierPath(ovalIn: slot).fill()
            case let .icon(image, color):
                image.tinted(color).drawCentered(in: slot)
            }
            x += side + gap
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Self.text.ns]
        TextLine.draw(NSAttributedString(string: text, attributes: attributes), x: x, mid: rect.midY)
    }

    private static func side(_ mark: Mark) -> CGFloat {
        if case .dot = mark { Metric.labelDot } else { markSide }
    }
}

extension View {
    /// On a chip's capsule, at its height.
    func chipCapsule(leading: CGFloat = ChipStyle.padding, trailing: CGFloat = ChipStyle.padding) -> some View {
        padding(.leading, leading)
            .padding(.trailing, trailing)
            .frame(height: ChipStyle.height)
            .background(ChipStyle.fill, in: Capsule())
    }

    /// A text field as a chip being typed, `width` wide: the chips' type and capsule, the accent edge of a field edited in place.
    func chipField(width: CGFloat) -> some View {
        textFieldStyle(.plain)
            .font(ChipStyle.font)
            .frame(width: width - 2 * ChipStyle.padding)
            .chipCapsule()
            .overlay { Capsule().strokeBorder(Ink.accent).allowsHitTesting(false) }
    }
}
