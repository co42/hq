import AppKit
import HQKit
import SwiftUI

// Status glyphs: Phosphor icons drawn so their ring is 14 pt in a 16 pt slot (T-869); plan and ping are drawn discs, as
// Phosphor has none. Marks inside discs are cut out, so they show the row behind them: white on a light row, dark on a
// dark row, the accent on a selected row.

/// A session's state as a glyph.
enum SessionGlyphKind: String, CaseIterable, Identifiable {
    case permission, question, plan, failed, unread, working, compacting, idle, ended
    /// A ping, on a face in the toolbar's who waits (T-655).
    case ping

    var id: String { rawValue }

    init(_ status: SessionStatus) {
        switch status.state {
        case .waiting(.permission): self = .permission
        case .waiting(.question): self = .question
        case .waiting(.plan): self = .plan
        case .failed: self = .failed
        case .done: self = status.unread ? .unread : .idle
        case .working: self = .working
        case .compacting: self = .compacting
        case .idle: self = .idle
        case .ended: self = .ended
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .permission: "Needs you: permission"
        case .question: "Needs you: question"
        case .plan: "Needs you: plan"
        case .ping: "Needs you: ping"
        case .failed: "Failed"
        case .unread: "Done, unread"
        case .working: "Working"
        case .compacting: "Compacting"
        case .idle: "Idle"
        case .ended: "Ended"
        }
    }
}

struct SessionGlyph: View {
    let kind: SessionGlyphKind
    @Environment(\.backgroundProminence) private var prominence
    @Environment(\.forcedPartState) private var forced

    private var onSelection: Bool { forced.map { $0 == .selected } ?? (prominence == .increased) }

    var body: some View {
        GlyphSlot {
            switch kind {
            case .permission: KitIcon.permission.image(Metric.glyphBox).foregroundStyle(fill(Ink.needsYou))
            case .question: KitIcon.question.image(Metric.glyphBox).foregroundStyle(fill(Ink.needsYou))
            case .plan: Disc(fill: fill(Ink.needsYou), mark: .lines)
            case .failed: KitIcon.checkFailed.image(Metric.glyphBox).foregroundStyle(fill(Ink.failed))
            case .ping: Disc(fill: fill(Ink.needsYou), mark: .bell)
            case .unread:
                Circle().fill(fill(Ink.accent)).frame(width: Metric.unreadDot, height: Metric.unreadDot)
            // Turns as running checks do (T-978), on Core Animation: no redraw of the capsule.
            case .working: SpinningIcon(icon: .workingRing, box: Metric.glyphBox, color: onSelection ? Ink.onAccentNS : Ink.motionNS)
            case .compacting: KitIcon.pending.image(Metric.glyphBox).foregroundStyle(fill(Ink.motion.mark))
            case .idle: KitIcon.ring.image(Metric.glyphBox).foregroundStyle(onSelection ? AnyShapeStyle(Ink.onAccent) : AnyShapeStyle(Ink.quiet))
            case .ended: KitIcon.pending.image(Metric.glyphBox).foregroundStyle(onSelection ? AnyShapeStyle(Ink.onAccent) : AnyShapeStyle(Ink.quieter))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(kind.accessibilityLabel)
    }

    private func fill(_ color: Color) -> AnyShapeStyle {
        onSelection ? AnyShapeStyle(Ink.onAccent) : AnyShapeStyle(color)
    }
}

/// A task's status as a glyph.
struct TaskGlyph: View {
    let status: TaskStatus
    @Environment(\.backgroundProminence) private var prominence
    @Environment(\.forcedPartState) private var forced

    private var onSelection: Bool { forced.map { $0 == .selected } ?? (prominence == .increased) }

    var body: some View {
        GlyphSlot {
            switch status {
            case .backlog: KitIcon.pending.image(Metric.glyphBox).foregroundStyle(style(AnyShapeStyle(Ink.quiet)))
            case .todo: KitIcon.ring.image(Metric.glyphBox).foregroundStyle(style(AnyShapeStyle(Ink.quiet)))
            case .doing: KitIcon.halfRing.image(Metric.glyphBox).foregroundStyle(style(AnyShapeStyle(Ink.doing)))
            case .done: KitIcon.checkPassed.image(Metric.glyphBox).foregroundStyle(style(AnyShapeStyle(Ink.done)))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(status.title)
    }

    private func style(_ color: AnyShapeStyle) -> AnyShapeStyle {
        onSelection ? AnyShapeStyle(Ink.onAccent) : color
    }
}

/// The 16 pt slot that centers a 14 pt glyph; a click anywhere in it lands, not only on a ring's stroke.
private struct GlyphSlot<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: Metric.glyph, height: Metric.glyph)
            .frame(width: Metric.glyphSlot, height: Metric.glyphSlot)
            .contentShape(Rectangle())
    }
}

private struct Disc<S: ShapeStyle>: View {
    let fill: S
    let mark: GlyphMark.Kind

    var body: some View {
        ZStack {
            Circle().fill(fill)
            if mark == .bell {
                GlyphMark(kind: mark).fill(.black).blendMode(.destinationOut)
            } else {
                GlyphMark(kind: mark)
                    .stroke(.black, style: StrokeStyle(lineWidth: Metric.glyphStroke, lineCap: .round, lineJoin: .round))
                    .blendMode(.destinationOut)
            }
            if let dot = mark.dot {
                Circle()
                    .fill(.black)
                    .frame(width: Metric.glyphStroke * 1.3, height: Metric.glyphStroke * 1.3) // grid: ok drawn mark
                    .position(x: dot.x * GlyphMark.scale, y: dot.y * GlyphMark.scale) // grid: ok drawn mark
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
    }
}

/// Marks drawn on a 14 × 14 box.
nonisolated private struct GlyphMark: Shape {
    /// The box the marks are drawn on, and its scale at the current zoom.
    static let box: CGFloat = 14
    static var scale: CGFloat { Metric.glyph / box }

    enum Kind {
        case lines, bell

        var dot: CGPoint? { self == .bell ? CGPoint(x: 7, y: 10.7) : nil }
    }

    let kind: Kind

    func path(in rect: CGRect) -> Path {
        var p = Path()
        switch kind {
        case .lines:
            for (y, end) in [(4.5, 9.75), (7.0, 9.75), (9.5, 7.75)] {
                p.move(to: CGPoint(x: 4.25, y: y))
                p.addLine(to: CGPoint(x: end, y: y))
            }
        case .bell:
            p.move(to: CGPoint(x: 7, y: 3.4))
            p.addCurve(to: CGPoint(x: 4.7, y: 8.2), control1: CGPoint(x: 5.2, y: 3.4), control2: CGPoint(x: 4.7, y: 5.2))
            p.addLine(to: CGPoint(x: 4, y: 9.2))
            p.addLine(to: CGPoint(x: 10, y: 9.2))
            p.addLine(to: CGPoint(x: 9.3, y: 8.2))
            p.addCurve(to: CGPoint(x: 7, y: 3.4), control1: CGPoint(x: 9.3, y: 5.2), control2: CGPoint(x: 8.8, y: 3.4))
            p.closeSubpath()
        }
        let scale = rect.width / Self.box
        return p.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: scale, y: scale))
    }
}

/// The task glyph for AppKit rows: the same Phosphor icons, tinted.
class TaskGlyphView: NSView {
    var status = TaskStatus.todo { didSet { needsDisplay = true; setAccessibilityLabel(status.title) } }
    /// Blocked shows over the status: a red disc with a bar; blocked by a task, a red ring with one.
    var hold: TaskFlow.State? { didSet { if hold != oldValue { needsDisplay = true } } }
    /// White on a selected row.
    var onSelection = false { didSet { needsDisplay = true } }

    nonisolated override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Metric.glyphSlot, height: Metric.glyphSlot) }

    /// A short spring around its center when the user changes the status: the change is felt, as Things' checkbox.
    func pop() {
        wantsLayer = true
        guard let layer, !Motion.still else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        func scaled(_ scale: CGFloat) -> NSValue {
            var transform = CATransform3DMakeTranslation(center.x, center.y, 0)
            transform = CATransform3DScale(transform, scale, scale, 1)
            return NSValue(caTransform3D: CATransform3DTranslate(transform, -center.x, -center.y, 0))
        }
        let pop = CAKeyframeAnimation(keyPath: "transform")
        pop.values = [scaled(0.55), scaled(1.22), scaled(0.94), scaled(1)]
        pop.keyTimes = [0, 0.45, 0.75, 1]
        pop.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        pop.duration = Motion.popSeconds
        layer.add(pop, forKey: "pop")
    }

    /// A status's glyph as an image, for menus.
    static func image(_ status: TaskStatus) -> NSImage {
        let side = Metric.glyphSlot
        return NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            let view = TaskGlyphView(frame: rect)
            view.status = status
            view.draw(rect)
            return true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let blocked = status != .done && (hold == .blocked || hold == .blockedBy)
        let icon: KitIcon, color: NSColor
        if blocked {
            (icon, color) = (hold == .blocked ? .blockedOn : .blocked, Ink.blockedNS)
        } else {
            switch status {
            case .backlog: (icon, color) = (.pending, .secondaryLabelColor)
            case .todo: (icon, color) = (.ring, .secondaryLabelColor)
            case .doing: (icon, color) = (.halfRing, Ink.doingNS)
            case .done: (icon, color) = (.checkPassed, Ink.doneNS)
            }
        }
        icon.nsImage(box: Metric.glyphBox)?.tinted(onSelection ? .alternateSelectedControlTextColor : color).drawCentered(in: bounds)
    }
}
