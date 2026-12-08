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

    /// Draws one line of `text` from `x` on the line whose middle is `mid`, in a flipped view; cut with an ellipsis at `width`.
    static func draw(_ text: NSAttributedString, x: CGFloat, mid: CGFloat, width: CGFloat? = nil) {
        guard text.length > 0, let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont else { return }
        guard let width else { return text.draw(at: NSPoint(x: x, y: top(font, mid: mid))) } // lint: ok the one draw of a line
        let cut = NSMutableAttributedString(attributedString: text), paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        cut.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: cut.length))
        cut.draw(with: NSRect(x: x, y: top(font, mid: mid), width: width, height: height(font)), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]) // lint: ok the one draw of a line
    }

    /// `font` in `color`, for AppKit's attributed text: every AppKit font outside DesignKit goes through here (`tools/lint.pl`).
    nonisolated static func attributes(_ font: NSFont, color: NSColor? = nil) -> [NSAttributedString.Key: Any] {
        color.map { [.font: font, .foregroundColor: $0] } ?? [.font: font]
    }

    private static let baselines = NSLayoutManager()
}
