import AppKit

/// AppKit text on a row's line (DESIGN.md §12, Type): SF as its line box sets it, a theme's face with its capitals on the
/// line's middle, where SF's sit.
enum TextLine {
    /// Whether `font` is one of the theme's faces, not SF.
    static func themed(_ font: NSFont) -> Bool {
        let faces = TypeFaces.current
        return [faces.text?.family, faces.mono?.family].contains(font.familyName)
    }

    /// Where a line of `font` starts, from the top, on a line whose middle is `mid` in a flipped view.
    static func top(_ font: NSFont, mid: CGFloat) -> CGFloat {
        guard themed(font) else { return mid - height(font) / 2 }
        return mid + font.capHeight / 2 - baselines.defaultBaselineOffset(for: font)
    }

    /// A line's height in `font`, as AppKit draws it.
    static func height(_ font: NSFont) -> CGFloat { NSAttributedString(string: "H", attributes: [.font: font]).size().height }

    /// Draws one line of `text` from `x` on the line whose middle is `mid`, in a flipped view.
    static func draw(_ text: NSAttributedString, x: CGFloat, mid: CGFloat) {
        guard text.length > 0, let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont else { return }
        text.draw(at: NSPoint(x: x, y: top(font, mid: mid)))
    }

    private static let baselines = NSLayoutManager()
}


/// A text field's cell that draws a theme's face on its line (`TextLine`), SF as AppKit does.
final class LineTextCell: NSTextFieldCell {
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        // While edited, the field editor draws the text.
        guard let font, TextLine.themed(font), (controlView as? NSTextField)?.currentEditor() == nil else {
            return super.drawInterior(withFrame: cellFrame, in: controlView)
        }
        let shown = stringValue.isEmpty
            ? NSAttributedString(string: placeholderString ?? "", attributes: [.font: font, .foregroundColor: NSColor.placeholderTextColor])
            : attributedStringValue
        guard shown.length > 0 else { return }
        let text = NSMutableAttributedString(attributedString: shown)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
        let rect = titleRect(forBounds: cellFrame).insetBy(dx: Self.padding, dy: 0)
        text.draw(with: NSRect(x: rect.minX, y: TextLine.top(font, mid: cellFrame.midY), width: rect.width, height: TextLine.height(font)),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// The space AppKit's own cell leaves before its text.
    private static let padding: CGFloat = 2
}

/// A label that draws its text with `LineTextCell`.
class LineField: NSTextField {
    override class var cellClass: AnyClass? { get { LineTextCell.self } set {} }
}
