import AppKit

/// HQ's mark in the menu bar (DESIGN.md §3): the app icon's ring and dot, seen from any app. While something needs the
/// user it turns orange with the count beside it (who waits and the reminders due), and blinks while a session asks until
/// they look (T-925). A click opens its menu.
@MainActor
final class MenuBarIcon: NSObject {
    static let shared = MenuBarIcon()
    private var item: NSStatusItem?
    private var shown: (needs: Int, due: Int, blinks: Bool)?

    /// A click opens `menu` (T-325).
    func show(menu: NSMenu) {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        item.button?.imagePosition = .imageLeading
        item.button?.wantsLayer = true
        self.item = item
        let last = shown ?? (0, 0, false)
        shown = nil
        update(needs: last.needs, due: last.due, blinks: last.blinks)
    }

    /// One count beside the mark: who waits and the reminders due (T-919). Kept before the mark shows, drawn once it does.
    func update(needs: Int, due: Int, blinks: Bool) {
        guard shown.map({ $0 != (needs, due, blinks) }) ?? true else { return }
        shown = (needs, due, blinks)
        guard let button = item?.button else { return }
        let count = needs + due
        button.image = Self.mark(color: count > 0 ? Ink.needsYouNS : nil)
        button.attributedTitle = Self.countTitle(count)
        let what = Self.summary(needs: needs, due: due)
        button.toolTip = what.map { "\($0): open HQ" } ?? "HQ: nothing needs you"
        button.setAccessibilityLabel(what.map { "HQ, \($0)" } ?? "HQ")
        if count > 0 && blinks && !Motion.still { blink(button) } else { button.layer?.removeAnimation(forKey: "blink") }
    }

    /// "2 need you, 1 reminder due", nil when nothing does.
    static func summary(needs: Int, due: Int) -> String? {
        let parts = [needs > 0 ? "\(needs) need\(needs == 1 ? "s" : "") you" : nil, due > 0 ? "\(due) reminder\(due == 1 ? "" : "s") due" : nil]
        let text = parts.compactMap(\.self).joined(separator: ", ")
        return text.isEmpty ? nil : text
    }

    /// On the render server, as a card breathes: from bright to faint and back while a session asks and the user hasn't
    /// looked (T-925). Never in a test copy.
    private func blink(_ button: NSView) {
        guard let layer = button.layer, layer.animation(forKey: "blink") == nil else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 1
        animation.toValue = 0.3
        animation.duration = Motion.blinkHalf
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(animation, forKey: "blink")
    }

    /// The count beside the mark, in its orange: the menu bar's own text color reads black on a dark bar (T-309).
    static func countTitle(_ count: Int) -> NSAttributedString {
        NSAttributedString(string: count > 0 ? "\(count)" : "", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .semibold),
            .foregroundColor: Ink.needsYouNS,
        ])
    }

    var blinking: Bool { item?.button?.layer?.animation(forKey: "blink") != nil }

    /// The count beside the mark, nil before it shows.
    var count: Int? { shown.map { $0.needs + $0.due } }

    /// The app icon's ring and dot (Icon/AppIcon.icon, a 1024 canvas whose shapes span 240 to 784), 16 pt in an 18 pt
    /// square: a template image that follows the menu bar, or drawn in `color`.
    static func mark(color: NSColor?) -> NSImage {
        let side: CGFloat = 18
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            let scale = (side - 2) / 544
            func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: 1 + (x - 240) * scale, y: 1 + (y - 240) * scale) }
            (color ?? .black).set()
            // The ring: from twelve o'clock clockwise round to nine, round ends; the dot sits in the gap.
            let ring = NSBezierPath()
            ring.appendArc(withCenter: point(512, 512), radius: 224 * scale, startAngle: -90, endAngle: 180, clockwise: false)
            ring.lineWidth = 96 * scale
            ring.lineCapStyle = .round
            ring.stroke()
            let corner = point(354 - 68, 354 - 68)
            NSBezierPath(ovalIn: NSRect(origin: corner, size: NSSize(width: 136 * scale, height: 136 * scale))).fill()
            return true
        }
        image.isTemplate = color == nil
        return image
    }
}
