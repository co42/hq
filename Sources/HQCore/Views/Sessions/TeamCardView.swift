import AppKit
import HQKit
import SwiftUI

// MARK: The open team

/// The open team's card in SwiftUI's overlay over the grid.
struct OpenTeam: NSViewRepresentable {
    let content: CardContent
    let now: Date
    let link: GridLink
    @Environment(AppModel.self) private var model

    func makeNSView(context: Context) -> TeamCardView { TeamCardView() }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TeamCardView, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }

    func updateNSView(_ view: TeamCardView, context: Context) {
        view.link = link
        view.show(content, now: now, model: model)
    }
}

/// The open team's card (DESIGN.md §5): the card's row and a row per session, over the cards below. A click selects, a
/// double-click opens, a face focuses, a right-click shows the menu, a drag moves a session, a drop asks; a press anywhere
/// outside it folds it.
final class TeamCardView: NSView, NSDraggingSource {
    private let host = HostedRoot(counter: "card root")
    weak var link: GridLink? { didSet { link?.team = self } }
    private weak var model: AppModel?
    private(set) var content: CardContent?
    private var now = Date.distantPast
    /// Where its tray and its sessions' state capsules sit, as SwiftUI laid them out.
    private var parts: [SessionCard.Part: CGRect] = [:]
    private var tray: CGRect { parts[.tray] ?? .zero }
    /// The session a dragged item hovers.
    private(set) var dropOn: String? { didSet { if dropOn != oldValue { redraw() } } }
    /// What a dragged session would do where it is over the card: its ring, or its line.
    private(set) var drop: SessionDrop?
    /// Where a dragged session lands among the rows, or beside the card on the grid.
    let lineView = DropLineView()
    /// A press on a session: a click, or a drag once it moves.
    private var press: (id: String, at: NSPoint, face: Bool)?
    private var outside: Any?

    nonisolated override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        lineView.autoresizingMask = [.width, .height]
        addSubview(lineView)
        registerForDraggedTypes([DragItem.sessionType, DragItem.taskType, DragItem.itemType])
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ content: CardContent, now: Date, model: AppModel) {
        self.model = model
        self.content = content
        self.now = now
        redraw()
    }

    private func redraw() {
        guard var content else { return }
        if let dropOn { content.dropTarget = dropOn }
        host.show(SessionGrid.CardKey(content: content, now: now)) {
            AnyView(SessionCard(content, now: now) { [weak self] in self?.parts[$0] = $1 }
                .uiTestAnchor("team:\(content.session.id)"))
        }
    }

    // MARK: Where

    /// The session under a point, and whether the point is on its face.
    func spot(at point: NSPoint) -> (id: String, face: Bool)? {
        guard let content, bounds.contains(point) else { return nil }
        if point.y < Metric.card { return (content.session.id, SessionGrid.CardView.face.contains(point)) }
        let top = Metric.card + SessionCard.rowsTop
        let index = Int(((point.y - top) / Metric.teamRow).rounded(.down))
        guard point.y >= top, content.team.indices.contains(index) else { return nil }
        let member = content.team[index]
        let face = SessionCard.rowFace(depth: member.depth).offsetBy(dx: 0, dy: top + CGFloat(index) * Metric.teamRow)
        return (member.id, face.insetBy(dx: -Metric.lineGap, dy: -Metric.lineGap).contains(point))
    }

    /// A session's row in this view; the card's own row for its top session.
    func rowFrame(_ id: String) -> NSRect? {
        guard let content else { return nil }
        if id == content.session.id { return NSRect(x: 0, y: 0, width: bounds.width, height: Metric.card) }
        guard let index = content.team.firstIndex(where: { $0.id == id }) else { return nil }
        let inset = Space.sm
        return NSRect(x: inset, y: Metric.card + SessionCard.rowsTop + CGFloat(index) * Metric.teamRow, width: bounds.width - inset * 2, height: Metric.teamRow)
    }

    func scrollToVisible(row id: String) {
        if let rect = rowFrame(id) { scrollToVisible(rect) }
    }

    /// The toggle, as SwiftUI laid it out.
    var toggle: NSRect? { content.map { SessionCard.traySpots($0, in: tray).toggle } }

    /// A session's state capsule, on the card's row or its own, as SwiftUI laid it out.
    func stateCapsule(_ id: String) -> NSRect? {
        guard content?.everyone.contains(where: { $0.id == id }) == true else { return nil }
        return parts[.state(id)]
    }

    /// The session whose state capsule is under a point.
    private func stateSpot(at point: NSPoint) -> String? {
        content?.everyone.first { parts[.state($0.id)]?.contains(point) == true }?.id
    }

    // MARK: Clicks

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let model else { return }
        link?.coordinator?.takeKeys()
        let point = convert(event.locationInWindow, from: nil)
        press = nil
        // The toggle takes every click: the second of a double-click hides what the first showed.
        if let toggle, toggle.insetBy(dx: -Metric.lineGap, dy: -Metric.lineGap).contains(point) {
            model.foldTeam()
            return
        }
        // A state capsule opens its session's window on the press, the first click only; it selects nothing.
        if let id = stateSpot(at: point) {
            if event.clickCount == 1 {
                AppLog.write("state capsule click on an open team's row: \(id.prefix(8))", to: "clicks.log")
                model.openState(id)
            }
            return
        }
        guard let (id, face) = spot(at: point) else { return }
        if event.clickCount == 2 {
            if !face { model.open(.session(id)) }
            return
        }
        link?.coordinator?.select(id, scroll: false)
        press = (id, event.locationInWindow, face)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press, hypot(event.locationInWindow.x - press.at.x, event.locationInWindow.y - press.at.y) >= 4 else { return }
        self.press = nil
        beginDrag(press.id, event: event)
    }

    override func mouseUp(with event: NSEvent) {
        defer { press = nil }
        guard let press, press.face, hypot(event.locationInWindow.x - press.at.x, event.locationInWindow.y - press.at.y) < 4 else { return }
        AppLog.write("face click on an open team's row: \(press.id.prefix(8))", to: "clicks.log")
        model?.openFace(press.id)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let model, let id = spot(at: convert(event.locationInWindow, from: nil))?.id, let session = model.session(id) else { return nil }
        return NSHostingMenu(rootView: SessionMenu(session: session).environment(model))
    }

    /// A press anywhere outside the card folds it; a menu opened from it isn't outside.
    private func clicked(_ event: NSEvent) {
        guard let window, event.window === window, let model, let content, model.openTeam == content.session.id else { return }
        if !bounds.contains(convert(event.locationInWindow, from: nil)) { model.foldTeam() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let outside {
            NSEvent.removeMonitor(outside)
            self.outside = nil
        }
        guard window != nil else { return }
        outside = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            self?.clicked(event)
            return event
        }
    }

    // MARK: Drag

    private func beginDrag(_ id: String, event: NSEvent) {
        guard let model, let rect = rowFrame(id), let image = dragImage(of: id) else { return }
        let item = NSDraggingItem(pasteboardWriter: DragItem.session(id, line: model.line(of: .session(id))))
        item.setDraggingFrame(rect, contents: image)
        // As a task's (DESIGN.md §5): alone, in a list formation.
        beginDraggingSession(with: [item], event: event, source: self).draggingFormation = .list
        DragItem.began()
    }

    /// A session of the card as it drags: the card alone for its top session, a row on a small card of its own for the others.
    func dragImage(of id: String) -> NSImage? {
        guard let content, let rect = rowFrame(id) else { return nil }
        if id == content.session.id { return SessionGrid.image(of: SessionCard.dragged(content, now: now), size: rect.size, in: self) }
        guard let member = content.team.first(where: { $0.id == id }) else { return nil }
        return SessionGrid.image(of: SessionCard.draggedRow(member, now: now), size: rect.size, in: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        DragItem.ended("team row", operation: operation)
        link?.coordinator?.dragEnded()
    }

    // MARK: Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { dropOperation(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { dropOperation(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { show(nil) }
    override func draggingEnded(_ sender: NSDraggingInfo) { show(nil) }

    /// A task links to the session it's dropped on; a session over a row's middle drops onto it (the menu asks), over its
    /// edge or between rows it lands there.
    func dropOperation(_ info: NSDraggingInfo) -> NSDragOperation {
        let point = convert(info.draggingLocation, from: nil)
        let pasteboard = info.draggingPasteboard
        if !DragItem.tasks(on: pasteboard).isEmpty {
            show(nil)
            dropOn = spot(at: point)?.id
            return dropOn == nil ? [] : .link
        }
        guard let id = DragItem.session(on: pasteboard), let drop = drop(of: id, at: point) else {
            show(nil)
            return []
        }
        show(drop)
        return .move
    }

    /// Where a session dragged to a point of the card lands (DESIGN.md §5). On its own row: the middle drops onto its
    /// session, the bottom quarter puts it first under it, the edges place it on the grid as any card's do. On a row: the
    /// middle drops onto it, the top or bottom quarter puts it right before or after it, at its level.
    func drop(of id: String, at point: NSPoint) -> SessionDrop? {
        guard let model, let content, bounds.contains(point) else { return nil }
        let top = content.session.id
        if point.y < Metric.card {
            let own = CGRect(x: 0, y: 0, width: bounds.width, height: Metric.card)
            if DropZone.of(point, in: own) == .after, !content.team.isEmpty { return rowPlace(of: id, 0, after: false) }
            if let grid = link?.coordinator, let index = grid.ids.firstIndex(of: top) {
                let two = grid.columns > 1
                let beside: Bool? = switch DropZone.of(point, in: own, along: two ? .horizontal : .vertical) {
                case .before: false
                case .after where two: true
                default: nil
                }
                if let after = beside, case .place(let place, let line) = grid.gridPlace(beside: index, after: after) {
                    let collection = grid.grid?.collection
                    return .place(place, line: DropLine(from: convert(line.from, from: collection), to: convert(line.to, from: collection)))
                }
            }
            return model.canDrop(id, on: top) ? .onto(top) : nil
        }
        let rows = content.team
        guard !rows.isEmpty else { return nil }
        let y = point.y - Metric.card - SessionCard.rowsTop
        let index = min(max(Int((y / Metric.teamRow).rounded(.down)), 0), rows.count - 1)
        let row = CGRect(x: 0, y: CGFloat(index) * Metric.teamRow, width: bounds.width, height: Metric.teamRow)
        switch DropZone.of(CGPoint(x: point.x, y: y), in: row) {
        case .before: return rowPlace(of: id, index, after: false)
        case .after: return rows.indices.contains(index + 1) ? rowPlace(of: id, index + 1, after: false) : rowPlace(of: id, index, after: true)
        case .onto: return model.canDrop(id, on: rows[index].id) ? .onto(rows[index].id) : nil
        }
    }

    /// Right before or after a row, beside its session: the line across the row's top or bottom, from its face's left.
    private func rowPlace(of id: String, _ index: Int, after: Bool) -> SessionDrop? {
        guard let model, let content, content.team.indices.contains(index) else { return nil }
        let member = content.team[index]
        let parent = model.sessionTree.parent(of: member.id)
        let place = after ? SessionPlace(parent: parent, after: member.id) : SessionPlace(parent: parent, before: member.id)
        guard model.canPlace(id, place), let row = rowFrame(member.id) else { return nil }
        let y = after ? row.maxY : row.minY
        return .place(place, line: DropLine(from: CGPoint(x: SessionCard.rowFace(depth: member.depth).minX, y: y), to: CGPoint(x: row.maxX, y: y)))
    }

    /// The row it drops onto takes the ring; a place shows its line.
    private func show(_ drop: SessionDrop?) {
        self.drop = drop
        if case .onto(let target)? = drop { dropOn = target } else { dropOn = nil }
        if case .place(_, let line)? = drop { lineView.show(line) } else { lineView.show(nil) }
    }

    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        let point = convert(info.draggingLocation, from: nil)
        let target = spot(at: point)?.id
        defer { show(nil) }
        guard let model else { return false }
        let pasteboard = info.draggingPasteboard
        if case let tasks = DragItem.tasks(on: pasteboard), !tasks.isEmpty {
            guard let target else { return false }
            for task in tasks { model.link(task: task, session: target) }
            return true
        }
        guard let id = DragItem.session(on: pasteboard), let drop = drop(of: id, at: point) else {
            if let id = DragItem.session(on: pasteboard) { model.logDrop("drop of \(model.dragLabel(id)) on an open team: refused there") }
            return false
        }
        switch drop {
        case .onto(let target):
            model.logDrop("drop of \(model.dragLabel(id)) onto \(target == content?.session.id ? "team card" : "team row") \(model.dragLabel(target)): the menu asks")
            // After AppKit is done with the drag session.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.link?.coordinator?.showDropMenu(id, onto: target, at: point, in: self)
            }
        case .place(let place, _):
            link?.coordinator?.land(id, at: place)
        }
        return true
    }
}
