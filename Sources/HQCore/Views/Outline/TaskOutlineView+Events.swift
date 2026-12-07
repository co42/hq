import AppKit
import HQKit
import SwiftUI

extension TaskOutlineView {
    /// A click on a title selects its row; a double-click edits it.
    override func validateProposedFirstResponder(_ responder: NSResponder, for event: NSEvent?) -> Bool {
        // A press on an idle title goes to the row, so the row selects and drags from it.
        if let title = responder as? TitleField { return title.currentEditor() != nil || event?.type != .leftMouseDown }
        if responder is NSTextField { return true }
        return super.validateProposedFirstResponder(responder, for: event)
    }

    /// What takes a press at a point in the window: a card's control (its status, project, key, fold, note or filter), its
    /// face, a blocking task's chip, its blocked count, a link, or the row itself, which selects and drags.
    enum Press {
        case control(NSView), face(FacesCell), blockers([Int]), blocked(Int), links([ModalRoute], task: Int, picks: Bool), row(Int), outside

        enum Kind: String { case control, face, blockers, blocked, links, row, outside }

        var kind: Kind {
            switch self {
            case .control: .control
            case .face: .face
            case .blockers: .blockers
            case .blocked: .blocked
            case .links: .links
            case .row: .row
            case .outside: .outside
            }
        }
    }

    /// What a press at a point in the window lands on: what `mouseDown` gives it to.
    func press(at point: NSPoint) -> Press {
        let row = self.row(at: convert(point, from: nil))
        guard row >= 0 else { return .outside }
        let cell = view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell
        if let button = cell?.button(at: point) { return .control(button) }
        if let faces = view(atColumn: 0, row: row, makeIfNecessary: false) as? FacesCell, let superview = faces.superview,
           faces.hitTest(superview.convert(point, from: nil)) != nil {
            return .face(faces)
        }
        if let ids = cell?.blockers(at: point) { return .blockers(ids) }
        if let id = cell?.blockedTask(at: point) { return .blocked(id) }
        if let (routes, task, picks) = cell?.links(at: point) { return .links(routes, task: task, picks: picks) }
        return .row(row)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        // The status glyph, the type icon and the faces take their clicks: the table would only select the row.
        // ⌥ goes through too: ⌥-click on the status picks one.
        if event.modifierFlags.intersection([.shift, .control, .command]).isEmpty {
            switch press(at: event.locationInWindow) {
            case .control(let button) where event.clickCount == 1:
                return button.mouseDown(with: event)
            case .face(let faces):
                if faces.showMenu(for: event) { return takeRelease() }
            // A task it's blocked by: a click shows it, selected; behind "+2", a menu to pick one.
            case .blockers(let ids) where event.clickCount == 1:
                guard let coordinator else { break }
                if ids.count == 1, let id = ids.first {
                    coordinator.reveal(id)
                } else {
                    let menu = coordinator.model.pickMenu(ids.map(ModalRoute.task)) { [weak coordinator] route in route.taskID.map { coordinator?.reveal($0) } }
                    FaceMenu.show(menu, "blockers:\(ids.map(String.init).joined(separator: ","))", NSPoint(x: point.x, y: point.y + Space.md), self)
                }
                return takeRelease()
            // Its blocked count: a menu of the tasks blocked under it.
            case .blocked(let id) where event.clickCount == 1:
                coordinator?.showBlocked(under: id, at: NSPoint(x: point.x, y: point.y + Space.md), in: self)
                return takeRelease()
            // A link on the card opens on the press; several of a kind, a menu to pick one.
            case .links(let routes, let task, let picks) where event.clickCount == 1:
                guard let model = coordinator?.model else { break }
                if !picks, let route = routes.first {
                    model.open(route)
                } else {
                    FaceMenu.show(pickMenu(routes), Self.linksKey(routes, task: task), NSPoint(x: point.x, y: point.y + Space.md), self)
                }
                return takeRelease()
            default:
                break
            }
        }
        let title = row >= 0 ? (view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell)?.title : nil
        let onIdleTitle = title.map { $0.currentEditor() == nil && $0.bounds.contains($0.convert(event.locationInWindow, from: nil)) } ?? false
        // The second click of a double-click on a title edits it, caret where it landed.
        if onIdleTitle, event.clickCount == 2, event.modifierFlags.intersection([.command, .shift]).isEmpty, let id = title?.task {
            coordinator?.beginEditing(id, at: event.locationInWindow)
            return takeRelease()
        }
        super.mouseDown(with: event)
        // After AppKit's own tracking: a ⌘- or ⇧-click focuses the task it hit, a plain one goes back to one task.
        coordinator?.clicked(row, adding: !event.modifierFlags.intersection([.command, .shift]).isEmpty)
    }

    /// ⌘C, Edit › Copy: the selected tasks' lines (T-358).
    @objc func copy(_ sender: Any?) {
        let tasks = selectedRowIndexes.compactMap { coordinator?.task(atRow: $0) }
        coordinator?.model.copy(tasks.map { .task($0) })
    }

    override func keyDown(with event: NSEvent) {
        if coordinator?.key(event) != true { super.keyDown(with: event) }
    }

    /// The rows' keys come before the menu bar's, so they never depend on its state.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, coordinator?.key(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        if let menu = linkMenu(at: event) { return menu }
        return coordinator?.menu(forRow: row)
    }

    /// A right-click on a link on a card: its menu, where the click was.
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = linkMenu(at: event), let (routes, task, _) = links(at: event) else { return super.rightMouseDown(with: event) }
        FaceMenu.show(menu, Self.linksKey(routes, task: task), convert(event.locationInWindow, from: nil), self)
    }

    /// What a link's menu is shown for: the link on its task, or the kind's links.
    static func linksKey(_ routes: [ModalRoute], task: Int) -> String {
        routes.count == 1 ? routes[0].chipKey(task: task) : "links:\(task):" + routes.map(\.selectionKey).joined(separator: ",")
    }

    /// The menu of the link under the event: one link's own, or several to pick from.
    private func linkMenu(at event: NSEvent) -> NSMenu? {
        guard let (routes, task, picks) = links(at: event), let model = coordinator?.model, let first = routes.first else { return nil }
        return !picks ? model.linkMenu(first, task: task) : pickMenu(routes)
    }

    /// The links under the event on a card, and their task.
    private func links(at event: NSEvent) -> (routes: [ModalRoute], task: Int, picks: Bool)? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0 else { return nil }
        return (view(atColumn: 1, row: row, makeIfNecessary: false) as? TaskCell)?.links(at: event.locationInWindow)
    }

    /// Several links of a kind on a card: a menu of them; a pick opens it.
    private func pickMenu(_ routes: [ModalRoute]) -> NSMenu {
        guard let model = coordinator?.model else { return NSMenu() }
        return model.pickMenu(routes) { [weak model] route in model?.open(route) }
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        // AppKit also gives it the keyboard mid-change, removing the row whose title had it: the rows are placed after.
        if accepted { DispatchQueue.main.async { [weak self] in self?.coordinator?.keyboardChanged() } }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { DispatchQueue.main.async { [weak self] in self?.coordinator?.keyboardChanged() } }
        return resigned
    }

    /// Leaving its window (a zoom makes the page again), it has the keyboard no more, with no resign and its coordinator
    /// gone: a resign's report still waiting is lost with it (T-1140).
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, window != nil { onLeave?() }
        super.viewWillMove(toWindow: newWindow)
    }

    /// A dragged task's image: its card alone, as it looks (2026-11-10), not its row with the gap and tray around it; without
    /// `background`, its content alone (a row that goes fades as it, over its card's own fade).
    func cardImage(ofRow row: Int, background: Bool = true) -> NSImage? {
        guard let card = cardFrame(ofRow: row), card.width > 0, card.height > 0 else { return nil }
        let cells = [view(atColumn: 0, row: row, makeIfNecessary: false), view(atColumn: 1, row: row, makeIfNecessary: false)].compactMap { $0 }
        let shots = cells.compactMap { cell -> (NSRect, NSBitmapImageRep)? in
            guard let rep = cell.bitmapImageRepForCachingDisplay(in: cell.bounds) else { return nil }
            cell.cacheDisplay(in: cell.bounds, to: rep)
            return (convert(cell.bounds, from: cell), rep)
        }
        let id = coordinator?.task(atRow: row)
        let radius = id.flatMap { coordinator?.size(of: $0) } == .root ? Radius.card : Radius.row
        let appearance = effectiveAppearance
        return NSImage(size: card.size, flipped: true) { bounds in
            appearance.performAsCurrentDrawingAppearance {
                let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius, yRadius: radius)
                if background {
                    Ink.card.ns.setFill()
                    shape.fill()
                    Ink.cardHairline.ns.setStroke()
                    shape.stroke()
                }
                shape.addClip()
                for (frame, rep) in shots {
                    rep.draw(in: frame.offsetBy(dx: -card.minX, dy: -card.minY), from: .zero, operation: .sourceOver, fraction: 1,
                             respectFlipped: true, hints: nil)
                }
            }
            return true
        }
    }

    /// The line where a dragged task would land between cards; nil hides it.
    func showDropLine(_ rect: NSRect?) { cards.showDropLine(rect) }

    func clearDrop() {
        dropOnto = nil
        cards.showDropLine(nil)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        super.draggingExited(sender)
        clearDrop()
    }
}
