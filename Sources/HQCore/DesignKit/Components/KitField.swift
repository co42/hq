import AppKit

/// AppKit's text field, set in a type role: every field and label outside DesignKit is one (`tools/lint.pl`). Its text
/// and placeholder sit on its line in any face (`TextLine`).
class KitField: NSTextField {
    var kitType: KitType = .body { didSet { font = kitType.nsFont } }

    override class var cellClass: AnyClass? { get { LineCell.self } set {} }

    /// Its placeholder, in its role and `ink`.
    func placeholder(_ text: String, ink: NSColor) {
        placeholderAttributedString = NSAttributedString(string: text, attributes: [.font: kitType.nsFont, .foregroundColor: ink])
    }
}

/// Draws a theme's face on its line, SF as AppKit does.
final class LineCell: NSTextFieldCell {
    /// Its placeholder while edited in a theme's face: the field editor would set it by its own box, so the cell draws it.
    private var held: (plain: String?, attributed: NSAttributedString?)?

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        guard let font, TextLine.themed(font) else { return super.drawInterior(withFrame: cellFrame, in: controlView) }
        let text: NSAttributedString?
        if let editor = (controlView as? NSTextField)?.currentEditor() {
            // The field editor draws the text.
            text = editor.string.isEmpty ? held.flatMap { placeholder($0.plain, $0.attributed) } : nil
        } else {
            text = stringValue.isEmpty ? placeholder(placeholderString, placeholderAttributedString) : attributedStringValue
        }
        guard let text else { return }
        let rect = titleRect(forBounds: cellFrame).insetBy(dx: Self.padding, dy: 0)
        TextLine.draw(text, x: rect.minX, mid: cellFrame.midY, width: rect.width)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        hold()
        super.edit(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        hold()
        super.select(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
    }

    override func endEditing(_ textObj: NSText) {
        super.endEditing(textObj)
        guard let held else { return }
        self.held = nil
        if let attributed = held.attributed { placeholderAttributedString = attributed } else { placeholderString = held.plain }
    }

    /// Takes the placeholder from AppKit while a theme's face is edited.
    private func hold() {
        guard held == nil, let font, TextLine.themed(font), placeholderString != nil || placeholderAttributedString != nil else { return }
        held = (placeholderString, placeholderAttributedString)
        placeholderAttributedString = nil
        placeholderString = nil
    }

    /// The placeholder to draw, in the field's font.
    private func placeholder(_ plain: String?, _ attributed: NSAttributedString?) -> NSAttributedString? {
        attributed ?? plain.map { NSAttributedString(string: $0, attributes: TextLine.attributes(font ?? KitType.body.nsFont, color: .placeholderTextColor)) }
    }

    /// The space AppKit's own cell leaves before its text.
    private static let padding: CGFloat = 2
}
