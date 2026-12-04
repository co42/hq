import AppKit
import HQKit
import SwiftUI

/// The project and tags after a title: colored chips, whole, as many as fit.
class LabelStripView: NSView {
    /// A chip; no color and no text: the icon alone, quiet.
    struct Label: Equatable {
        let text: String
        let color: LabelColor?
        let icon: NSImage?
    }

    var labels: [Label] = [] { didSet { if labels != oldValue { needsDisplay = true } } }
    /// One image each, so labels compare equal from one refresh to the next.
    static let projectIcon = KitIcon.project.nsImage(.mark)
    static let tagIcon = KitIcon.tag.nsImage(.mark)

    nonisolated override var isFlipped: Bool { true }

    private let font = KitType.secondary.nsFont

    /// A tag shows its color as a dot; a project as its tinted symbol.
    private func isTag(_ label: Label) -> Bool { label.icon === Self.tagIcon && label.color != nil }

    private func width(_ label: Label) -> CGFloat {
        ChipStyle.width(text: textWidth(label.text), mark: mark(label), capsule: label.color != nil)
    }

    private func mark(_ label: Label) -> ChipStyle.Mark? {
        if isTag(label), let color = label.color { return .dot(color.baseNS) }
        return label.icon.map { .icon($0, label.color?.textNS ?? Ink.quietMark.ns) }
    }

    /// Text widths by font size, measured once: rows lay out and draw their chips on every update.
    private static var textWidths: [String: CGFloat] = [:]

    private func textWidth(_ text: String) -> CGFloat {
        let key = "\(font.pointSize) \(text)"
        if let width = Self.textWidths[key] { return width }
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        if Self.textWidths.count >= 2000 { Self.textWidths.removeAll() }
        Self.textWidths[key] = width
        return width
    }

    /// Every chip, side by side.
    var naturalWidth: CGFloat { labels.isEmpty ? 0 : labels.map(width).reduce(0, +) + CGFloat(labels.count - 1) * Space.xs }
    var firstWidth: CGFloat { labels.first.map(width) ?? 0 }

    /// How many chips its width shows whole, as drawn.
    var shownCount: Int {
        var x: CGFloat = 0
        for (index, label) in labels.enumerated() {
            x += width(label)
            if x > bounds.width + 0.5 { return index }
            x += Space.xs
        }
        return labels.count
    }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        for label in labels {
            let chip = width(label)
            guard x + chip <= bounds.width + 0.5 else { break }
            // A neutral capsule; the label's color is only in its mark, so a row stays calm.
            ChipStyle.draw(label.text, font: font, mark: mark(label), in: NSRect(x: x, y: 0, width: chip, height: bounds.height),
                           capsule: label.color != nil)
            x += chip + Space.xs
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
