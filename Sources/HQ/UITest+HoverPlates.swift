import AppKit
import HQKit

extension UITest {
    /// A control to point at: where it is now (anchors scroll the page), its plate's shape.
    struct PlateKind {
        let name: String
        let point: () -> NSPoint?
        let shape: PlateShape
    }

    /// The story's row and cells as the outline shows them now: a scroll can hand its views to another row.
    struct StoryViews {
        let row: OutlineRowView
        let cell: TaskCell
        let faces: FacesCell
    }

    /// The story the plate groups point at, its card's cells, and every kind of control on the page.
    struct PlatePage {
        let views: () -> StoryViews?
        let kinds: [PlateKind]
        let reminder: Notice
        /// A point on the story's card that no control takes, its card scrolled into view.
        let bare: () -> NSPoint?
        /// The middle of one of the story's views, its card scrolled into view.
        let center: ((StoryViews) -> NSView?) -> NSPoint?
    }

    /// Every small control a click acts on shows a plate under the pointer, in its own shape and `Ink.plate`, deeper while
    /// pressed, gone when the pointer leaves, and nothing moves; a task card stays the same under the pointer (T-637,
    /// DESIGN.md §7, §12 Hover). The pointer reaches each plate through its own tracker: posted events don't move the
    /// window server's pointer; `pointerPlates` moves the real one.
    static func hoverPlates(_ model: AppModel, _ ui: Driver) async {
        // The section bar shows only in a window that has room for it.
        let ran = await ui.atLeast(width: Metric.sectionBarWindow) { await hoverPlatesShown(model, ui) }
        if !ran { await check("a screen with room for the section bar", false, "\(Int(ui.window.screen?.visibleFrame.width ?? 0)) pt") }
    }

    private static func hoverPlatesShown(_ model: AppModel, _ ui: Driver) async {
        guard let page = await platePage(model, ui) else { return }
        var missing: [String] = []
        var wrong: [String] = []
        for kind in page.kinds {
            guard let point = await ui.found(kind.point) else { missing.append("\(kind.name): not on the page"); continue }
            if let fault = await plate(at: point, in: ui.window, kind.shape, ui) { wrong.append("\(kind.name): \(fault)") }
        }
        await check("every control on the page shows its plate under the pointer, in its shape, and leaves it (\(page.kinds.count) kinds)",
                    missing.isEmpty && wrong.isEmpty, (missing + wrong).joined(separator: "; "))

        // Pressed: deeper.
        if let point = page.center({ $0.cell.glyph }), let plate = plateView(at: point, in: ui.window), let glyph = page.views()?.cell.glyph {
            plate.pointer(at: point)
            var pressed: (rect: NSRect, radius: CGFloat, pressed: Bool, color: CGColor?)?
            HoverPlateView.pressing(glyph) { pressed = plate.shown }
            plate.pointer(at: nil)
            await check("a held status glyph's plate is deeper", pressed?.pressed == true && pressed?.color == plate.fill(pressed: true),
                        "\(String(describing: pressed))")
        }

        // The card holds still: nothing more shows while a control's plate does, and the pointer on the card itself,
        // outside its controls, changes nothing (2026-11-20, Co).
        func shown() -> [String]? { page.views()?.cell.subviews.filter { !$0.isHidden }.map { "\(type(of: $0))" } }
        let atRest = shown()
        if let point = page.center({ $0.cell.glyph }), let plate = plateView(at: point, in: ui.window) {
            plate.pointer(at: point)
            _ = await ui.found(within: 1) { plate.shown }
            await ui.settle(0.1)
            await check("a task card shows nothing more while a control's plate shows", atRest != nil && shown() == atRest)
            plate.pointer(at: nil)
            await ui.until(1) { plate.shown == nil }
        }
        if let bare = page.bare(), let row = page.views()?.row {
            await ui.settle(0.3)
            let before = image(of: row)
            await ui.settle(0.1)
            let steady = image(of: row) == before
            if let event = NSEvent.enterExitEvent(with: .mouseEntered, location: bare, modifierFlags: [], timestamp: 0, windowNumber: ui.window.windowNumber,
                                                  context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) {
                row.mouseEntered(with: event)
            }
            await ui.settle(0.1)
            let hovered = image(of: row)
            let wasHovered = row.hovered
            if let event = NSEvent.enterExitEvent(with: .mouseExited, location: bare, modifierFlags: [], timestamp: 0, windowNumber: ui.window.windowNumber,
                                                  context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) {
                row.mouseExited(with: event)
            }
            await check("a task card looks the same with the pointer on it, outside its controls", wasHovered && before != nil && before == hovered,
                        "hovered \(wasHovered), steady at rest \(steady), \(before == nil ? "no image" : "the card changed")")
        } else {
            await check("a point on the card that no control takes", false)
        }

        model.notices.removeAll { $0.id == page.reminder.id }
        await ui.settle(0.3)
    }

    /// The real pointer, moved by the window server over one control of each kind: each shows its plate and loses it as the
    /// pointer moves on; on the card outside its controls nothing changes. Moves the user's pointer: a foreground run only
    /// (HQ_FOREGROUND=1), with the user away or saying yes, and the test copy allowed in Accessibility.
    static func pointerPlates(_ model: AppModel, _ ui: Driver) async {
        await ui.withRealMouse("the real pointer over each control") { mouse in
            let ran = await ui.atLeast(width: Metric.sectionBarWindow) { await pointerPlatesShown(model, ui, mouse) }
            if !ran { await check("a screen with room for the section bar", false, "\(Int(ui.window.screen?.visibleFrame.width ?? 0)) pt") }
        }
    }

    private static func pointerPlatesShown(_ model: AppModel, _ ui: Driver, _ mouse: RealMouse) async {
        guard let page = await platePage(model, ui) else { return }
        defer { model.notices.removeAll { $0.id == page.reminder.id } }
        var faults: [String] = []
        for kind in page.kinds {
            guard let point = await ui.found(kind.point) else { faults.append("\(kind.name): not on the page"); continue }
            guard let plate = plateView(at: point, in: ui.window) else { faults.append("\(kind.name): no plate under it"); continue }
            guard await mouse.move(to: point, in: ui.window) else { return }
            await ui.until(1) { plate.shown != nil }
            let shown = plate.shown
            // Off the control, onto the window's title bar: the plate goes.
            guard await mouse.move(to: NSPoint(x: ui.window.frame.width / 2, y: ui.window.frame.height - Space.sm), in: ui.window) else { return }
            await ui.until(1) { plate.shown == nil }
            if shown == nil { faults.append("\(kind.name): no plate under the pointer") }
            else if plate.shown != nil { faults.append("\(kind.name): the plate stays once the pointer leaves") }
        }
        await check("the real pointer lights each control's plate and leaves it (\(page.kinds.count) kinds)", faults.isEmpty,
                    faults.joined(separator: "; "))
        if let bare = page.bare(), let row = page.views()?.row {
            let before = image(of: row)
            guard await mouse.move(to: bare, in: ui.window) else { return }
            await ui.until(1) { row.hovered }
            await ui.settle(0.2)
            await check("with the real pointer on a task card outside its controls, the card looks the same",
                        row.hovered && before != nil && image(of: row) == before, "hovered \(row.hovered)")
        }
    }

    /// A story with every control a card can have, on the page, and the kinds to point at.
    private static func platePage(_ model: AppModel, _ ui: Driver) async -> PlatePage? {
        guard let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator else {
            await check("the outline is on the page", false)
            return nil
        }
        model.folded = []
        guard let story = model.addTask(status: .doing, title: "Plates story", body: "Its description.", project: "Registry"),
              model.addSubtask(to: story.id, title: "Plates subtask") != nil,
              let blocker = model.addTask(status: .todo, title: "Plates blocker") else {
            await check("tasks for the plates", false)
            return nil
        }
        model.addLink(story.id, .blockedBy, blocker.id)
        let pr = require("a pull request of the user's", model.ownPullRequests.first)
        if let pr, let url = URL(string: pr.url) { model.link(task: story.id, url: url) }
        let reminder = model.remind("Plates reminder", at: .now.addingTimeInterval(3600), links: [ModalRoute.task(story.id).selectionKey])
        if let session = model.gridSessions.first { model.link(task: story.id, session: session.id) }
        await endUndoGroup(model)
        await ui.settle(0.5)

        // The story's views, its row in view, looked up by its id each time.
        func views() -> StoryViews? {
            let index = outline.row(forItem: coordinator.node(.task(story.id)))
            guard index >= 0 else { return nil }
            ui.show(row: index, in: outline)
            guard let row = outline.rowView(atRow: index, makeIfNecessary: false) as? OutlineRowView,
                  let cell = outline.view(atColumn: 1, row: index, makeIfNecessary: false) as? TaskCell,
                  let faces = outline.view(atColumn: 0, row: index, makeIfNecessary: false) as? FacesCell else { return nil }
            return StoryViews(row: row, cell: cell, faces: faces)
        }
        guard await require("the story's card on the page", within: 1, views) != nil else { return nil }

        // A control of the story's card: the card scrolled into view first, as an anchor is.
        func center(_ pick: (StoryViews) -> NSView?) -> NSPoint? {
            guard let views = views(), let view = pick(views), !view.isHidden, view.window != nil, let superview = view.superview else { return nil }
            views.cell.scrollToVisible(views.cell.bounds.insetBy(dx: 0, dy: -Driver.overlayClearance))
            ui.window.layoutIfNeeded()
            let frame = superview.convert(view.frame, to: nil)
            return NSPoint(x: frame.midX, y: frame.midY)
        }
        // A point a cell's chip list gives, the card scrolled into view first.
        func chip(_ point: (TaskCell) -> NSPoint?) -> NSPoint? {
            guard let cell = views()?.cell, center({ $0.cell }) != nil else { return nil }
            return point(cell)
        }
        var kinds: [PlateKind] = [
            PlateKind(name: "a task's face", point: { center { $0.faces.subviews.first { $0 is FaceStackView && !$0.isHidden } ?? $0.faces.noSession } }, shape: .face(Metric.faceRow)),
            PlateKind(name: "a task's status glyph", point: { center { $0.cell.glyph } }, shape: .circle),
            PlateKind(name: "a task's key", point: {
                guard let key = views()?.cell.key else { return nil }
                return center { $0.cell.key }.map { NSPoint(x: $0.x - key.frame.width / 2 + ceil(key.intrinsicContentSize.width) / 2, y: $0.y) }
            }, shape: .capsule),
            PlateKind(name: "a task's project chip", point: { center { $0.cell.project } }, shape: .capsule),
            PlateKind(name: "a blocking task's chip", point: { chip { $0.blockers.windowPoint(of: blocker.id) } }, shape: .capsule),
            PlateKind(name: "a task's reminder mark", point: { center { $0.cell.reminderMark } }, shape: .chip),
            PlateKind(name: "a task's chevron", point: { center { $0.cell.fold } }, shape: .chip),
            PlateKind(name: "a task's description button", point: { center { $0.cell.note } }, shape: .chip),
            PlateKind(name: "a story's filter button", point: { center { $0.cell.filter } }, shape: .chip),
            PlateKind(name: "the Backlog toggle", point: { ui.anchor("toggle:backlog") }, shape: .capsule),
        ]
        if let pr {
            kinds.append(PlateKind(name: "a task's PR link", point: { chip { $0.links.windowPoint(of: .github(pr.url)) } }, shape: .chip))
            kinds.append(PlateKind(name: "a PR row's face", point: { ui.anchor("pr-face:\(pr.number)") }, shape: .face(Metric.faceRow)))
        }
        if let card = require("a session card with a team", model.gridSessions.first { !model.team(of: $0.id).isEmpty }),
           let member = model.team(of: card.id).first {
            kinds.append(PlateKind(name: "a session card's face", point: { ui.anchor("card-face:\(card.id)") }, shape: .face(Metric.faceCard)))
            kinds.append(PlateKind(name: "a session card's state capsule", point: { ui.anchor("card-state:\(card.id)") }, shape: .capsule))
            kinds.append(PlateKind(name: "a team's face in its tray", point: { ui.anchor("tray-face:\(member.session.id)") }, shape: .face(Metric.faceTeam)))
            kinds.append(PlateKind(name: "a team's toggle", point: { ui.anchor("team-toggle:\(card.id)") }, shape: .circle))
        }
        if let waiting = require("a face in who waits", model.waitingItems.first) {
            kinds.append(PlateKind(name: "a face in who waits", point: { ui.anchor("waiting:\(waiting.id)") }, shape: .rounded(Radius.control)))
        }
        kinds.append(PlateKind(name: "the section bar", point: { ui.anchorFrame("section-bar").map { NSPoint(x: $0.minX + Space.xl, y: $0.midY) } }, shape: .capsule))
        // The story's first line between its chips and its end, where no control is.
        let bare: () -> NSPoint? = {
            guard let start = center({ $0.cell.project }), let end = center({ $0.cell.blockers }), let cell = views()?.cell else { return nil }
            let point = NSPoint(x: (start.x + cell.project.frame.width / 2 + end.x - cell.blockers.frame.width / 2) / 2, y: start.y)
            return plateView(at: point, in: ui.window) == nil ? point : nil
        }
        return PlatePage(views: views, kinds: kinds, reminder: reminder, bare: bare, center: center)
    }

    /// A view as it draws, to compare.
    private static func image(of view: NSView) -> Data? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.tiffRepresentation
    }

    /// The plate whose spot holds `point` (window coordinates), the smallest when spots nest.
    private static func plateView(at point: NSPoint, in window: NSWindow) -> HoverPlateView? {
        var best: (plate: HoverPlateView, area: CGFloat)?
        for plate in HoverPlateView.all.allObjects where plate.window === window {
            for spot: NSRect in plate.windowSpots where spot.contains(point) {
                let area: CGFloat = spot.width * spot.height
                if area < best?.area ?? .infinity { best = (plate, area) }
            }
        }
        return best?.plate
    }

    /// Points at a control and leaves it: nil when its plate showed in `shape` and its fill, and went; else what was wrong.
    private static func plate(at point: NSPoint, in window: NSWindow, _ shape: PlateShape, _ ui: Driver) async -> String? {
        guard let plate = plateView(at: point, in: window) else { return "no plate under it" }
        plate.pointer(at: point)
        guard let shown = await ui.found(within: 1, { plate.shown }) else {
            plate.pointer(at: nil)
            return "no plate shows"
        }
        plate.pointer(at: nil)
        await ui.until(1) { plate.shown == nil }
        var faults: [String] = []
        if !shown.rect.contains(point) { faults.append("the plate \(shown.rect) misses the control") }
        let radius = shape.radius(shown.rect.size)
        if abs(shown.radius - radius) > 0.5 { faults.append("radius \(shown.radius), not \(radius)") }
        if shown.pressed || shown.color != plate.fill(pressed: false) { faults.append("not the plate's fill") }
        if plate.shown != nil { faults.append("it stays once the pointer leaves") }
        return faults.isEmpty ? nil : faults.joined(separator: ", ")
    }
}
