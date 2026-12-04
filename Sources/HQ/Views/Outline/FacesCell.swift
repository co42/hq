import AppKit
import HQKit
import SwiftUI

// MARK: Faces column

/// The face of the session that matters most on the task, in its slot at the card's left (2026-11-10), its parent's
/// session too (T-452); a plain avatar when no session works on it. A click shows its
/// session's menu, or offers to start one.
final class FacesCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("faces-cell")
    private let face = TaskFace()
    let noSession = NoSessionFace()
    /// The face's plate under the pointer (DESIGN.md §12, Hover).
    let plate = HoverPlateView()
    private var start: () -> Void = {}
    /// The session whose face shows.
    private(set) var shownSession: String?
    /// Space above the task's card, and from its top to its first line.
    var gap: CGFloat = 0 { didSet { if gap != oldValue { needsLayout = true } } }
    var lineTop: CGFloat = 0 { didSet { if lineTop != oldValue { needsLayout = true } } }

    nonisolated override var isFlipped: Bool { true }

    /// The sessions a task's face stands for, the one that matters most first, its parent's too (T-452).
    static func sessions(_ model: AppModel, _ id: Int) -> [SessionItem] {
        model.byImportance(model.sessions(on: id, includeEnded: true))
    }

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        // One face, the session that matters most: the tooltip names them all.
        addSubview(plate)
        addSubview(face)
        noSession.toolTip = "No session on this task: click to start one"
        noSession.isHidden = true
        addSubview(noSession)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(model: AppModel, id: Int) {
        let sessions = Self.sessions(model, id)
        shownSession = sessions.first?.id
        if let first = sessions.first {
            face.show(first.face, ended: !first.isRunning, working: first.isWorking, badge: first.faceBadge)
        }
        onMenu = { [weak model] session, point, view in
            if let menu = model?.faceMenu(session, task: id) { FaceMenu.show(menu, session, point, view) }
        }
        face.toolTip = sessions.isEmpty ? nil : (sessions.map(\.faceLabel) + ["Click a face for its session's menu"]).joined(separator: "\n")
        face.isHidden = sessions.isEmpty
        noSession.isHidden = !model.sessions(on: id, includeEnded: true).isEmpty
        start = { [weak model] in model?.beginStart(task: id) }
        needsLayout = true
    }

    /// A click on a face: its session's menu, at a point in this cell.
    var onMenu: (String, NSPoint, NSView) -> Void = { _, _, _ in }

    override func layout() {
        super.layout()
        let side = Metric.faceRow
        face.frame = NSRect(x: 0, y: gap + lineTop + (Metric.cardLine - side) / 2, width: side, height: side)
        noSession.frame = NSRect(x: 0, y: face.frame.minY, width: side, height: side)
        let outset = Metric.plateOutset
        plate.frame = bounds.insetBy(dx: -outset, dy: -outset)
        let shown: NSView = noSession.isHidden ? face : noSession
        plate.spots = shown.isHidden ? [] : [HoverPlateView.Spot(rect: plate.convert(shown.frame, from: self).insetBy(dx: -outset, dy: -outset), shape: .face(side))]
    }

    /// The face shown, a session's or the plain avatar, in this cell.
    var faceFrame: NSRect { (noSession.isHidden ? face : noSession).frame }

    /// The face takes the hit; the rest of the cell drags the card.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if !noSession.isHidden, noSession.frame.contains(local) { return noSession }
        return !face.isHidden && face.frame.insetBy(dx: -Space.xs, dy: 0).contains(local) ? face : nil
    }

    override func mouseDown(with event: NSEvent) {
        HoverPlateView.pressing(self) { if click(event) { takeRelease() } }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// A click on a face shows its session's menu at once. False when the click misses.
    func click(_ event: NSEvent) -> Bool {
        let local = convert(event.locationInWindow, from: nil)
        if !noSession.isHidden, noSession.frame.contains(local) {
            let menu = NSMenu()
            let item = NSMenuItem(title: "Start Session…", action: #selector(startSession), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            FaceMenu.show(menu, "no-session", NSPoint(x: noSession.frame.minX, y: noSession.frame.maxY + Space.xs), self)
            return true
        }
        guard !face.isHidden, face.frame.insetBy(dx: -Space.xs, dy: 0).contains(local), let session = shownSession else { return false }
        onMenu(session, NSPoint(x: face.frame.minX, y: face.frame.maxY + Space.xs), self)
        return true
    }

    @objc private func startSession() { start() }
}

/// A task's face in its cell: it takes the cell's click, first in an inactive window too.
private final class TaskFace: FaceView {
    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
