import AppKit

/// Text widths as the task list lays out its chips and titles: rounded up, measured once per font and text.
@MainActor
enum TextMeasure {
    private static var widths: [String: CGFloat] = [:]

    static func width(_ text: String, font: NSFont) -> CGFloat {
        let key = "\(font.fontName) \(font.pointSize) \(text)"
        if let width = widths[key] { return width }
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        if widths.count >= 2000 { widths.removeAll() }
        widths[key] = width
        return width
    }
}

extension NSRect {
    /// Fills a capsule in this rect with the current fill color.
    func fillCapsule() {
        NSBezierPath(roundedRect: self, xRadius: height / 2, yRadius: height / 2).fill()
    }
}
