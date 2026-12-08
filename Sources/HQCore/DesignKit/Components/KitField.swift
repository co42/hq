import AppKit

/// AppKit's text field, set in a type role: every field and label outside DesignKit is one (`tools/lint.pl`).
class KitField: NSTextField {
    var kitType: KitType = .body { didSet { font = kitType.nsFont } }

    /// Its placeholder, in its role and `ink`.
    func placeholder(_ text: String, ink: NSColor) {
        placeholderAttributedString = NSAttributedString(string: text, attributes: [.font: kitType.nsFont, .foregroundColor: ink])
    }
}

/// A field whose text sits on its row's line in any face (`TextLine`): a task's title, its Blocked reason.
class LineField: KitField {
    override class var cellClass: AnyClass? { get { LineCell.self } set {} }
}

/// Draws a theme's face on its line, SF as AppKit does.
final class LineCell: NSTextFieldCell {
    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        // While edited, the field editor draws the text.
        guard let font, TextLine.themed(font), (controlView as? NSTextField)?.currentEditor() == nil else {
            return super.drawInterior(withFrame: cellFrame, in: controlView)
        }
        let text = stringValue.isEmpty
            ? NSAttributedString(string: placeholderString ?? "", attributes: [.font: font, .foregroundColor: NSColor.placeholderTextColor])
            : attributedStringValue
        let rect = titleRect(forBounds: cellFrame).insetBy(dx: Self.padding, dy: 0)
        TextLine.draw(text, x: rect.minX, mid: cellFrame.midY, width: rect.width)
    }

    /// The space AppKit's own cell leaves before its text.
    private static let padding: CGFloat = 2
}
