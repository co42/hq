import AppKit
import HQKit
import SwiftUI
@testable import HQCore

extension UITest {
    // MARK: Keys

    /// The ⇧ arrows on one column, as a task's keys; on two, a card moves on screen (T-440).
    static func moveKeys(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator,
                                 _ lead: String) async {
        if !(await onColumns(1, model, ui, grid, { await oneColumnKeys(model, ui, collection, grid, lead) })) {
            skip("⇧ arrows on one column", because: "the window couldn't be made one column wide")
        }
        for columns in [2, 3] {
            await scenario(model, ui)
            if !(await onColumns(columns, model, ui, grid, { await columnKeys(columns, model, ui, collection, grid, lead) })) {
                skip("⇧ arrows on \(columns) columns", because: "the screen isn't wide enough for \(columns) columns")
            }
        }
    }

    /// The window as wide as `columns` of cards need while `body` runs, then as it was. False, with nothing run, when the
    /// screen can't hold them.
    private static func onColumns(_ columns: Int, _ model: AppModel, _ ui: Driver, _ grid: SessionGrid.Coordinator, _ body: () async -> Void) async -> Bool {
        let original = ui.window.frame
        guard let screen = ui.window.screen?.visibleFrame else { return false }
        if grid.columns != columns {
            // Room for `columns` cards of the least width and a little more, the page's margins around them (T-901).
            let width = CGFloat(columns) * (Metric.cardMin + Metric.cardGap) + Metric.pageMargin * 2 + Space.xl
            let frame = NSRect(x: screen.minX, y: original.minY, width: min(width, screen.width), height: original.height)
            ui.window.setFrame(frame, display: true)
            await ui.until(2) { grid.columns == columns && model.gridColumns == columns }
        }
        let ran = grid.columns == columns && model.gridColumns == columns
        if ran { await body() }
        if ui.window.frame != original {
            ui.window.setFrame(original, display: true)
            await ui.until(2) { model.gridColumns == grid.columns }
            await ui.settle(0.3)
        }
        return ran
    }

    /// ⇧ and an arrow as the key window takes it: the cards' own keys before the menu bar's. A background run's window is
    /// never key, so the key goes to the window's views the same way.
    private static func shift(_ key: Driver.Key, held: Bool = false, _ ui: Driver) async {
        guard !NSApp.isActive else { return await ui.key(key, .shift, held: held) }
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift, .numericPad, .function], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: ui.window.windowNumber, context: nil, characters: key.characters,
                                        charactersIgnoringModifiers: key.characters, isARepeat: held, keyCode: key.code) {
            _ = ui.window.performKeyEquivalent(with: event)
        }
        await ui.settle(0.05)
    }

    /// The Session menu, brought up to date as when the user opens it.
    /// Only that menu, as opening it with the pointer does: the others as the app left them.
    private static func sessionMenu() -> NSMenu? {
        guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == "Session" })?.submenu else { return nil }
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        return menu
    }

    /// The Session menu's items with an arrow key, as a failed check shows them: "Move Up ⇧↑ (on)".
    private static func menuMoves() -> String {
        let arrows: [Int: String] = [NSUpArrowFunctionKey: "↑", NSDownArrowFunctionKey: "↓", NSRightArrowFunctionKey: "→", NSLeftArrowFunctionKey: "←"]
        return (sessionMenu()?.items ?? []).filter { $0.title.hasPrefix("Move") || $0.title == "Indent" || $0.title == "Outdent" }.map { item in
            let key = item.keyEquivalent.unicodeScalars.first.flatMap { arrows[Int($0.value)] } ?? (item.keyEquivalent.isEmpty ? "no key" : item.keyEquivalent)
            return "\(item.title) \(item.keyEquivalentModifierMask.contains(.shift) ? "⇧" : "")\(key) (\(item.isEnabled ? "on" : "off"))"
        }.joined(separator: ", ")
    }

    /// Every menu bar item on an arrow key, "Format › Move Line Up ⇧↑", for a failed check.
    private static func arrowItems() -> String {
        let arrows: Set<Int> = [NSUpArrowFunctionKey, NSDownArrowFunctionKey, NSRightArrowFunctionKey, NSLeftArrowFunctionKey]
        func walk(_ menu: NSMenu, _ path: String) -> [String] {
            menu.items.flatMap { item -> [String] in
                let here = item.keyEquivalent.unicodeScalars.first.map { arrows.contains(Int($0.value)) } == true ? ["\(path)\(item.title)"] : []
                return here + (item.submenu.map { walk($0, "\(path)\(item.title) › ") } ?? [])
            }
        }
        return NSApp.mainMenu.map { walk($0, "").joined(separator: ", ") } ?? ""
    }

    /// The moves the Session menu lacks, by title, with ⇧ and their arrow.
    private static func menuMissing(_ moves: [(String, Int)]) -> [String] {
        let items = sessionMenu()?.items ?? []
        return moves.filter { title, key in
            !items.contains { $0.title == title && $0.keyEquivalent == String(UnicodeScalar(UInt16(key))!) && $0.keyEquivalentModifierMask == .shift }
        }.map(\.0)
    }

    /// On one column, ⇧↑ ⇧↓ ⇧→ ⇧← on the selected card or row act as a task's keys; a held key stays among siblings; the
    /// Session menu has them.
    private static func oneColumnKeys(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator,
                                      _ lead: String) async {
        let roots = grid.ids
        guard let index = roots.indices.first(where: { $0 > 0 && $0 < roots.count - 1 && model.team(of: roots[$0]).isEmpty
                                                    && model.session(roots[$0])?.isRunning == true && model.session(roots[$0 - 1])?.isRunning == true
                                                    && model.team(of: roots[$0 - 1]).isEmpty }) else {
            return fail("a loose card after a running one")
        }
        let id = roots[index], previous = roots[index - 1]
        ui.window.makeFirstResponder(collection)
        grid.select(id)
        await endUndoGroup(model)
        await shift(.down, ui)
        await check("⇧↓ moves the selected card one place later, still selected, one Undo step (Move Down)",
                    model.gridRoots.map(\.id).firstIndex(of: id) == index + 1 && model.selectedSession == id && undoName(model) == "Move Down",
                    "\(undoName(model)), at \(model.gridRoots.map(\.id).firstIndex(of: id) ?? -1)")
        await endUndoGroup(model)
        await shift(.up, ui)
        await check("⇧↑ moves it back (Move Up)", model.gridRoots.map(\.id) == roots && undoName(model) == "Move Up")
        await endUndoGroup(model)
        await shift(.right, held: true, ui)
        await ui.settle()
        await check("a held ⇧→ does nothing more", model.session(id)?.parent == nil)
        await shift(.right, ui)
        await check("⇧→ puts it under the card before it, last of its sessions, that team open, it selected (Indent)",
                    model.session(id)?.parent == previous && model.team(of: previous).last?.session.id == id && model.openTeam == previous
                    && model.selectedSession == id && undoName(model) == "Indent", "\(undoName(model)), open \(model.openTeam?.prefix(4) ?? "none")")
        await endUndoGroup(model)
        await shift(.left, ui)
        await check("⇧← takes it one level out, right after that card (Outdent)", model.session(id)?.parent == nil
                    && model.gridRoots.map(\.id) == roots && undoName(model) == "Outdent", "\(undoName(model)), \(model.gridRoots.map { $0.name.prefix(8) })")

        // In a team: a held ⇧↑ on its first row stays first; pressed, it leaves the team, right above its card.
        let rows = model.team(of: lead).map(\.session.id)
        grid.select(rows[0])
        await ui.until { model.openTeam == lead }
        await shift(.up, held: true, ui)
        await ui.settle()
        await check("a held ⇧↑ on a team's first row keeps it there", model.session(rows[0])?.parent == lead && model.team(of: lead).first?.session.id == rows[0])
        await endUndoGroup(model)
        await shift(.up, ui)
        func order() -> [String] { model.gridRoots.map(\.id) }
        await check("pressed, ⇧↑ takes it out of the team, right above its card (Move Up)", model.session(rows[0])?.parent == nil
                    && order().firstIndex(of: rows[0]).map { order().indices.contains($0 + 1) && order()[$0 + 1] == lead } == true && undoName(model) == "Move Up",
                    "\(undoName(model)), \(order().map { $0.prefix(4) })")
        await endUndoGroup(model)
        model.undoManager?.undo()
        await ui.until { model.session(rows[0])?.parent == lead }

        // The Session menu: the moves with their keys while the cards have the keyboard, and acting on the selected card.
        ui.window.makeFirstResponder(collection)
        grid.select(id)
        let moves = [("Move Up", NSUpArrowFunctionKey), ("Move Down", NSDownArrowFunctionKey), ("Indent", NSRightArrowFunctionKey), ("Outdent", NSLeftArrowFunctionKey)]
        await check("the Session menu has Move Up ⇧↑, Move Down ⇧↓, Indent ⇧→ and Outdent ⇧← while the cards have the keyboard",
                    menuMissing(moves).isEmpty, menuMissing(moves).joined(separator: ", ") + " missing; the menu has " + menuMoves() + "; on arrows: " + arrowItems() + "; outline keyboard \(model.outlineKeyboard), in the menus \(MenuState.shared.outlineKeyboard), first responder \(ui.window.firstResponder.map { String(describing: type(of: $0)) } ?? "none")")
        // The Task menu, never opened here, holds none of them: the keyboard's move refreshed it too (T-825).
        func taskArrows() -> [String] {
            let arrows: Set<Int> = [NSUpArrowFunctionKey, NSDownArrowFunctionKey, NSRightArrowFunctionKey, NSLeftArrowFunctionKey]
            return (NSApp.mainMenu?.items.first { $0.title == "Task" }?.submenu?.items ?? [])
                .filter { $0.keyEquivalent.unicodeScalars.first.map { arrows.contains(Int($0.value)) } == true }.map(\.title)
        }
        await check("meanwhile the Task menu, not opened, has no ⇧ arrow", taskArrows().isEmpty, taskArrows().joined(separator: ", "))
        // ⇧↑ in a text field after the outline had the keyboard: a key equivalent goes first, and no stale Task › Move Up takes it.
        if let outline = ui.find(TaskOutlineView.self), let coordinator = outline.coordinator, let content = ui.window.contentView,
           let above = model.addTask(status: .todo, title: "Above"), let task = model.addTask(status: .todo, title: "Selected") {
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
            content.addSubview(field)
            defer { field.removeFromSuperview(); model.deleteTasks([above.id, task.id]) }
            await ui.until { outline.row(forItem: coordinator.node(.task(task.id))) >= 0 }
            outline.selectRowIndexes([outline.row(forItem: coordinator.node(.task(task.id)))], byExtendingSelection: false)
            ui.window.makeFirstResponder(outline)
            await ui.until { MenuState.shared.outlineKeyboard == .rows }
            ui.window.makeFirstResponder(field)
            await ui.until { MenuState.shared.outlineKeyboard == .none }
            let order = model.taskTree.top()
            await ui.key(.up, [.shift])
            await ui.settle()
            await check("⇧↑ in a text field then moves no task", model.taskTree.top() == order, "task \(MenuState.shared.task.map { "T-\($0)" } ?? "none") selected")
            ui.window.makeFirstResponder(collection)
            grid.select(id)
        } else {
            fail("a task row for ⇧↑ in a text field", "outline \(ui.find(TaskOutlineView.self) != nil), tasks \(model.taskTree.top().count)")
        }
        await endUndoGroup(model)
        if let menu = sessionMenu(), let down = menu.items.firstIndex(where: { $0.title == "Move Down" }) { menu.performActionForItem(at: down) }
        await check("its Move Down moves the selected card", model.gridRoots.map(\.id).firstIndex(of: id) == index + 1 && undoName(model) == "Move Down")
    }

    /// On two columns a card's ⇧ arrows move it on screen and never put it under another; the menu says Move Right and Move
    /// Left; a team's rows keep the task keys (T-440).
    private static func columnKeys(_ columns: Int, _ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection,
                                   _ grid: SessionGrid.Coordinator, _ lead: String) async {
        let roots = grid.ids
        let rows = model.team(of: lead).map(\.session.id)
        guard let index = roots.indices.first(where: { $0 % columns == 0 && $0 + columns < roots.count && model.team(of: roots[$0]).isEmpty }), rows.count == 4,
              model.sessionTree.parent(of: rows[2]) == lead, model.sessionTree.parent(of: rows[0]) == lead else {
            return fail("a card in the left column with cards right of and below it, and the seed's team")
        }
        let id = roots[index]
        func at() -> Int { model.gridRoots.map(\.id).firstIndex(of: id) ?? -1 }
        ui.window.makeFirstResponder(collection)
        grid.select(id)
        await endUndoGroup(model)
        await shift(.left, ui)
        await ui.settle()
        await check("on \(columns) columns, ⇧← on a card in the left column does nothing", model.gridRoots.map(\.id) == roots && model.session(id)?.parent == nil)
        await shift(.right, ui)
        await check("⇧→ moves it one place right in its row, never under another (Move Right)", at() == index + 1 && model.session(id)?.parent == nil
                    && model.selectedSession == id && undoName(model) == "Move Right", "\(undoName(model)), at \(at()), parent \(model.session(id)?.parent?.prefix(4) ?? "none")")
        await endUndoGroup(model)
        // On to the right column, then once more: it never wraps to the next row.
        for _ in 2..<columns {
            await shift(.right, ui)
            await endUndoGroup(model)
        }
        await shift(.right, ui)
        await ui.settle()
        await check("⇧→ in the right column does nothing: it never wraps to the next row", at() == index + columns - 1 && model.session(id)?.parent == nil,
                    "at \(at()) of \(index + columns - 1)")
        for _ in 1..<columns {
            await shift(.left, ui)
            await endUndoGroup(model)
        }
        await check("⇧← moves it back left, not out of anything (Move Left)", model.gridRoots.map(\.id) == roots && undoName(model) == "Move Left")
        await endUndoGroup(model)
        await shift(.down, ui)
        await check("⇧↓ moves it to the place of the card below it (Move Down)", at() == index + columns && model.session(id)?.parent == nil
                    && undoName(model) == "Move Down", "\(undoName(model)), at \(at())")
        await endUndoGroup(model)
        await shift(.up, ui)
        await check("⇧↑ moves it back up (Move Up)", model.gridRoots.map(\.id) == roots && undoName(model) == "Move Up")
        let moves = [("Move Right", NSRightArrowFunctionKey), ("Move Left", NSLeftArrowFunctionKey)]
        await check("the Session menu says what ⇧→ and ⇧← do to a card on \(columns) columns: Move Right, Move Left",
                    menuMissing(moves).isEmpty && !(sessionMenu()?.items.contains { $0.title == "Indent" || $0.title == "Outdent" } ?? true),
                    menuMissing(moves).joined(separator: ", "))

        // A team's rows are a list at any width: ⇧→ puts a row under the row before it.
        grid.select(rows[2])
        await ui.until { model.openTeam == lead }
        await endUndoGroup(model)
        await shift(.right, ui)
        await check("an open team's row keeps the task keys on \(columns) columns: ⇧→ puts it under the row before (Indent)",
                    model.session(rows[2])?.parent == rows[0] && undoName(model) == "Indent", "\(undoName(model))")
        await check("and the menu says Indent and Outdent for a row", menuMissing([("Indent", NSRightArrowFunctionKey), ("Outdent", NSLeftArrowFunctionKey)]).isEmpty)
    }

    /// A team's toggle takes the next click at once: a double-click's second click hides what the first showed (T-441).
    static func toggleClicks(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator,
                                     _ lead: String) async {
        guard let leadCard = card(lead, collection, grid) else { return fail("the team's card") }
        await ui.until { leadCard.tray != .zero }
        guard let content = leadCard.content else { return fail("the team's card content") }
        let toggle = center(SessionCard.traySpots(content, in: leadCard.tray).toggle, in: leadCard)
        await click(toggle, count: 1, ui, collection)
        await check("a click on a team's toggle shows its sessions", model.openTeam == lead, model.openTeam ?? "none")
        await click(toggle, count: 2, ui, collection)
        await check("the next click, a double-click's second, hides them at once", model.openTeam == nil, model.openTeam ?? "none")
        await click(toggle, count: 3, ui, collection)
        await check("and the one after shows them again", model.openTeam == lead, model.openTeam ?? "none")
    }

    /// A press and release on the view the window would hand them to: the open team's card, else the grid under a card.
    private static func click(_ point: NSPoint, count: Int, _ ui: Driver, _ collection: NSCollectionView) async {
        guard let hit = ui.hitView(point), let down = ui.mouseDown(point, clicks: count),
              let up = NSEvent.mouseEvent(with: .leftMouseUp, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: ui.window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 0) else { return }
        let view: NSView = hit is TeamCardView ? hit : collection
        // A collection view tracks the press up to its release: the release waits in the queue.
        NSApp.postEvent(up, atStart: false)
        view.mouseDown(with: down)
        view.mouseUp(with: up)
        await ui.settle(0.2)
    }
}
