import AppKit

/// The pull request glyph (T-868, Co): two circles on a line, a branch curving from the third back to it. Drawn on a 12
/// grid as a template, so it takes the color of where it shows: white on a kind tile, secondary in a chip.
enum PullRequestGlyph {
    private static var images: [CGFloat: NSImage] = [:]

    static func image(_ side: CGFloat) -> NSImage {
        if let image = images[side] { return image }
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            let k = rect.width / 12
            func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * k, y: y * k) }
            let path = NSBezierPath()
            for (x, y) in [(3.2, 2.6), (3.2, 9.4), (8.8, 9.4)] as [(CGFloat, CGFloat)] {
                path.appendOval(in: NSRect(x: (x - 1.3) * k, y: (y - 1.3) * k, width: 2.6 * k, height: 2.6 * k))
            }
            path.move(to: p(3.2, 4))
            path.line(to: p(3.2, 8))
            path.move(to: p(8.8, 8))
            path.line(to: p(8.8, 5.2))
            path.curve(to: p(7, 3.4), controlPoint1: p(8.8, 4), controlPoint2: p(7.6, 3.4))
            path.line(to: p(5.6, 3.4))
            path.lineWidth = 1.6 * k
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        images[side] = image
        return image
    }
}
