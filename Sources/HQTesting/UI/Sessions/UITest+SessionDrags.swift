import AppKit
import HQKit
import SwiftUI
@testable import HQCore

/// Sessions drag and move as tasks do (T-437, T-438): over a card's or a row's middle, its ring and the drop menu; over an
/// edge or a gap, the line, and it lands there at once, one Undo; a cancelled drag leaves all as it was; ⇧ with the arrows
/// and the Session menu's moves; a drag image is the card alone, and a ring shows whole on every side.
extension UITest {
    static func sessionDrags(_ model: AppModel, _ ui: Driver) async {
        guard let collection = ui.find(SessionGrid.CardCollection.self), let grid = collection.delegate as? SessionGrid.Coordinator,
              let lead = model.gridRoots.first(where: { model.team(of: $0.id).count == 4 })?.id else {
            return fail("the seed's team on the grid")
        }
        let picked = SessionGrid.pickDropChoice
        await gridLines(model, ui, collection, grid, lead)
        await scenario(model, ui)
        await rowLines(model, ui, collection, grid, lead)
        await scenario(model, ui)
        await dropMenus(model, ui, collection, grid, lead)
        await scenario(model, ui)
        await changedIDs(model, ui, collection, grid, lead)
        await scenario(model, ui)
        await moveKeys(model, ui, collection, grid, lead)
        await scenario(model, ui)
        await toggleClicks(model, ui, collection, grid, lead)
        await scenario(model, ui)
        await wholeRings(model, ui, collection, grid, lead)
        SessionGrid.pickDropChoice = picked
    }

    /// A point on a card's edge, in window coordinates: its leading or far edge as the grid reads it (DESIGN.md §5).
    static func cardEdge(_ index: Int, after: Bool, _ collection: NSCollectionView, _ grid: SessionGrid.Coordinator) -> NSPoint {
        let frame = SessionGrid.frame(of: index, width: collection.bounds.width)
        let point = grid.columns > 1 ? NSPoint(x: after ? frame.maxX - Space.xs : frame.minX + Space.xs, y: frame.midY)
            : NSPoint(x: frame.midX, y: after ? frame.maxY - Space.xs : frame.minY + Space.xs)
        return collection.convert(point, to: nil)
    }

    /// The drop menu's titles once it asks, and the item picked: the first that starts with `choice`, none for nil.
    private final class DropPicks {
        var titles: [String] = []
        var choice: String?

        init(_ choice: String? = nil) {
            self.choice = choice
            SessionGrid.pickDropChoice = { [self] menu in
                titles = menu.items.map(\.title)
                return self.choice.flatMap { choice in menu.items.first { $0.title.hasPrefix(choice) } }
            }
        }
    }

    static func undoName(_ model: AppModel) -> String { model.undoManager?.undoActionName ?? "-" }

    // MARK: Lines

    /// A card over another's far edge: the line where it lands, no ring, the cards still; let go, it lands there at once,
    /// selected, one Undo. A cancelled drag leaves all as it was. A team's session between cards: top-level there.
    private static func gridLines(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator,
                                  _ lead: String) async {
        let roots = grid.ids
        guard roots.count > 3 else { return fail("four cards on the grid") }
        let picks = DropPicks()
        let moving = roots[0]
        await endUndoGroup(model)
        let drag = FakeDrag(session: moving, source: collection, at: cardEdge(2, after: true, collection, grid))
        let proposed = propose(grid, collection, drag, item: 2, operation: .before)
        let after: Bool = if case .place(let place, _)? = grid.drop { place.parent == nil && place.after == roots[2] } else { false }
        await check("a card over another's far edge: the line where it lands, right after it, and no card takes the ring",
                    after && grid.dropTarget == nil && grid.grid?.lineView.line != nil, String(describing: grid.drop))
        await check("the cards hold still: AppKit is told it drops onto a card, never into a gap", proposed.0 == .move && proposed.1 == .on, "\(proposed)")
        let expected = Array(roots[1...2]) + [moving] + Array(roots[3...])
        _ = grid.collectionView(collection, acceptDrop: drag, indexPath: IndexPath(item: proposed.2, section: 0), dropOperation: .on)
        record("let go, it takes that place at once, where the line was", grid.ids == expected, "\(grid.ids.map { $0.prefix(4) })")
        grid.dragEnded()
        await check("it's there, selected, no menu asked, one Undo step", model.gridRoots.map(\.id) == expected && model.selectedSession == moving
                    && picks.titles.isEmpty && undoName(model) == "Move Session", "\(undoName(model)), \(picks.titles)")
        await check("the line goes with the drag", grid.grid?.lineView.line == nil && grid.drop == nil)
        await endUndoGroup(model)
        model.undoManager?.undo()
        await ui.until { grid.ids == roots }
        await check("Undo puts it back", model.gridRoots.map(\.id) == roots && grid.ids == roots)

        // Escape ends the drag where it is: AppKit tells the grid the drag left it.
        let held = FakeDrag(session: moving, source: collection, at: cardEdge(2, after: true, collection, grid))
        _ = propose(grid, collection, held, item: 2, operation: .before)
        collection.draggingExited(held)
        await ui.settle()
        await check("a cancelled drag leaves no line or ring, every card where it was", grid.grid?.lineView.line == nil && grid.dropTarget == nil
                    && grid.ids == roots && model.gridRoots.map(\.id) == roots)

        // A team's session let go after the first card: top-level right there.
        model.openTeam = lead
        guard let open = await openCard(ui), let worker = model.team(of: lead).last?.session.id, let parent = model.session(worker)?.parent else {
            return fail("the open team")
        }
        await endUndoGroup(model)
        let row = FakeDrag(session: worker, source: open, at: cardEdge(0, after: true, collection, grid))
        _ = propose(grid, collection, row, item: 0, operation: .before)
        _ = grid.collectionView(collection, acceptDrop: row, indexPath: IndexPath(item: 0, section: 0), dropOperation: .on)
        grid.dragEnded()
        await check("a team's session let go between cards is top-level there, no menu asked, one Undo step (Make Root)",
                    model.session(worker)?.parent == nil && model.gridRoots.map(\.id).firstIndex(of: worker) == 1 && picks.titles.isEmpty
                    && undoName(model) == "Make Root", "\(undoName(model)), \(model.gridRoots.map { $0.name.prefix(8) })")
        await endUndoGroup(model)
        model.undoManager?.undo()
        await check("Undo puts it back in its team", model.session(worker)?.parent == parent && model.gridRoots.map(\.id) == roots)
    }

    /// Over an open team's rows: a row's top shows the line at its level and lands there under its session's parent; the
    /// open card's own bottom edge, first under it; a row moves among its siblings the same way.
    private static func rowLines(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator,
                                 _ lead: String) async {
        model.openTeam = lead
        let roots = grid.ids
        let rows = model.team(of: lead).map(\.session.id)
        guard let open = await openCard(ui), rows.count == 4, model.sessionTree.parent(of: rows[2]) == lead, model.sessionTree.parent(of: rows[3]) == lead,
              let loose = roots.first(where: { $0 != lead && model.session($0)?.isRunning == true && model.team(of: $0).isEmpty }),
              let third = open.rowFrame(rows[2]), let first = open.rowFrame(rows[0]) else {
            return fail("the open team and a loose card")
        }
        let picks = DropPicks()
        await endUndoGroup(model)
        let top = FakeDrag(session: loose, source: collection, at: center(NSRect(x: third.midX, y: third.minY + 2, width: 0, height: 0), in: open))
        let operation = open.dropOperation(top)
        let before: Bool = if case .place(let place, _)? = open.drop { place.parent == lead && place.before == rows[2] } else { false }
        await check("a card over a row's top: the line among the rows, at its level, and no ring", operation == .move && before
                    && open.dropOn == nil && open.lineView.line != nil, String(describing: open.drop))
        _ = open.performDragOperation(top)
        grid.dragEnded()
        await check("let go, it lands there under that row's parent, selected, no menu asked, one Undo step (Move Under)",
                    model.team(of: lead).map(\.session.id) == [rows[0], rows[1], loose, rows[2], rows[3]] && model.selectedSession == loose
                    && picks.titles.isEmpty && undoName(model) == "Move Under" && open.lineView.line == nil,
                    "\(undoName(model)), \(model.team(of: lead).map { $0.session.name.prefix(8) })")
        await endUndoGroup(model)
        model.undoManager?.undo()
        await ui.until { model.session(loose)?.parent == nil && grid.ids == roots }
        await check("Undo puts it back on the grid, in its place", model.session(loose)?.parent == nil && model.gridRoots.map(\.id) == roots)

        // The open card's own bottom edge: first under its session.
        model.openTeam = lead
        guard let again = require("the open team card, again", await openCard(ui)) else { return }
        let under = FakeDrag(session: loose, source: collection, at: center(NSRect(x: again.bounds.midX, y: Metric.card - 2, width: 0, height: 0), in: again))
        _ = again.dropOperation(under)
        let firstUnder: Bool = if case .place(let place, _)? = again.drop { place.parent == lead && place.before == rows[0] } else { false }
        await check("over the open card's own bottom edge: first under its session", firstUnder, String(describing: again.drop))
        again.draggingExited(under)
        await check("the drag gone, no line stays", again.lineView.line == nil && again.drop == nil)

        // A row over the first row's top: first among its siblings.
        await endUndoGroup(model)
        await ui.settle()
        let last = FakeDrag(session: rows[3], source: again, at: center(NSRect(x: first.midX, y: first.minY + 2, width: 0, height: 0), in: again))
        _ = again.dropOperation(last)
        let lastFirst: Bool = if case .place(let place, _)? = again.drop { place.parent == lead && place.before == rows[0] } else { false }
        await check("a row over the first row's top: the line before it", lastFirst, String(describing: again.drop))
        _ = again.performDragOperation(last)
        grid.dragEnded()
        await check("a row let go over the first row's top goes first among them, one Undo step (Move Session)",
                    model.team(of: lead).map(\.session.id) == [rows[3], rows[0], rows[1], rows[2]] && undoName(model) == "Move Session",
                    "\(undoName(model)), \(model.team(of: lead).map { $0.session.name.prefix(8) })")
        await endUndoGroup(model)
        model.undoManager?.undo()
        await check("Undo puts the rows back", model.team(of: lead).map(\.session.id) == rows)
    }

    // MARK: Drop menus

    /// Over a card's or a row's middle: its ring, and the drop menu, as a task's: Move Under, Move Above, Move Below, Make
    /// Root (when it has a parent), Cancel.
    private static func dropMenus(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator,
                                  _ lead: String) async {
        let roots = grid.ids
        let loose = roots.filter { $0 != lead && model.session($0)?.isRunning == true && model.team(of: $0).isEmpty }
        guard loose.count >= 2, let index = roots.firstIndex(of: loose[1]), let target = card(loose[1], collection, grid) else {
            return fail("two loose cards")
        }
        let picks = DropPicks("Move Below")
        await endUndoGroup(model)
        let onto = FakeDrag(session: loose[0], source: collection, at: center(target.bounds, in: target))
        _ = propose(grid, collection, onto, item: index, operation: .on)
        await check("a card over another's middle: that card's ring, no line", grid.dropTarget?.item == index && grid.grid?.lineView.line == nil)
        _ = grid.collectionView(collection, acceptDrop: onto, indexPath: IndexPath(item: index, section: 0), dropOperation: .on)
        grid.dragEnded()
        var expected = roots.filter { $0 != loose[0] }
        expected.insert(loose[0], at: (expected.firstIndex(of: loose[1]) ?? 0) + 1)
        await check("dropped, the menu asks as a task's: Move Under, Move Above, Move Below, Cancel (no Make Root at the top)",
                    ["Move Under “", "Move Above “", "Move Below “", "Cancel"].allSatisfy { title in picks.titles.contains { $0.hasPrefix(title) } }
                    && !picks.titles.contains("Make Root"), picks.titles.joined(separator: " | "))
        await check("Move Below puts it right after that card, one Undo step", model.gridRoots.map(\.id) == expected && undoName(model) == "Move Session",
                    "\(undoName(model)), \(model.gridRoots.map { $0.name.prefix(8) })")
        await endUndoGroup(model)
        model.undoManager?.undo()
        await ui.until { grid.ids == roots }

        // A row over another row's middle: Move Above, among that row's siblings.
        model.openTeam = lead
        let rows = model.team(of: lead).map(\.session.id)
        guard let open = await openCard(ui), rows.count == 4, let third = open.rowFrame(rows[2]) else { return fail("the open team") }
        picks.choice = "Move Above"
        await endUndoGroup(model)
        let row = FakeDrag(session: rows[3], source: open, at: center(third, in: open))
        _ = open.dropOperation(row)
        await check("a row over another row's middle: that row's ring, no line", open.dropOn == rows[2] && open.lineView.line == nil)
        _ = open.performDragOperation(row)
        await check("dropped, Make Root is there too for a team's session", picks.titles.contains("Make Root"), picks.titles.joined(separator: " | "))
        await check("Move Above puts it right before that row, one Undo step", model.team(of: lead).map(\.session.id) == [rows[0], rows[1], rows[3], rows[2]]
                    && undoName(model) == "Move Session", "\(undoName(model)), \(model.team(of: lead).map { $0.session.name.prefix(8) })")
        await endUndoGroup(model)
        model.undoManager?.undo()
        await ui.until { model.team(of: lead).map(\.session.id) == rows }

        // Cancel leaves everything as it was.
        picks.choice = "Cancel"
        guard let again = require("the open team card, again", await openCard(ui)), let second = require("its third row", again.rowFrame(rows[2])) else { return }
        let cancelled = FakeDrag(session: rows[3], source: again, at: center(second, in: again))
        _ = again.dropOperation(cancelled)
        _ = again.performDragOperation(cancelled)
        await ui.settle()
        await check("Cancel in the drop menu leaves every session where it was", model.team(of: lead).map(\.session.id) == rows && grid.ids == roots
                    && again.dropOn == nil)
    }

    // MARK: Changed ids

    /// Move Under onto a team's card, and onto a session that /clears while the menu shows or under the drag: it goes
    /// under the session the card shows when the choice runs, and drags.log says so (T-716).
    private static func changedIDs(_ model: AppModel, _ ui: Driver, _ collection: SessionGrid.CardCollection, _ grid: SessionGrid.Coordinator,
                                   _ lead: String) async {
        let roots = grid.ids
        let loose = roots.filter { $0 != lead && model.session($0)?.isRunning == true && model.team(of: $0).isEmpty }
        guard loose.count >= 3 else { return fail("three loose cards") }
        var during: () -> Void = {}
        SessionGrid.pickDropChoice = { menu in
            during()
            return menu.items.first { $0.title.hasPrefix("Move Under") }
        }
        func parent() -> String { model.session(loose[0])?.parent.map { String($0.prefix(8)) } ?? "none" }

        // Onto a team's card: under its top session.
        model.openTeam = lead
        guard let open = await openCard(ui), let top = open.rowFrame(lead) else { return fail("the open team") }
        let onTop = FakeDrag(session: loose[0], source: collection, at: center(top, in: open))
        await check("a session over an open team's card drops onto its top session", open.dropOperation(onTop) == .move && open.dropOn == lead)
        AppLog.expected += ["onto team card \(lead.prefix(8))", "Move Under: \(loose[0].prefix(8))"]
        await endUndoGroup(model)
        _ = open.performDragOperation(onTop)
        await ui.until { model.session(loose[0])?.parent == lead }
        await check("Move Under puts it under the team's top session, the drop and the choice in drags.log",
                    model.session(loose[0])?.parent == lead && AppLog.expected.isEmpty, "parent \(parent()), not logged \(AppLog.expected)")
        AppLog.expected = []
        await endUndoGroup(model)
        model.undoManager?.undo()
        await ui.until { model.session(loose[0])?.parent == nil && grid.ids == roots }

        // The card's session /clears while the menu shows.
        guard let index = grid.ids.firstIndex(of: loose[1]), let target = card(loose[1], collection, grid) else { return fail("the card") }
        let onto = FakeDrag(session: loose[0], source: collection, at: center(target.bounds, in: target))
        _ = propose(grid, collection, onto, item: index, operation: .on)
        var cleared = ""
        during = { cleared = clear(loose[1], pid: 999_716, model) }
        await endUndoGroup(model)
        _ = grid.collectionView(collection, acceptDrop: onto, indexPath: IndexPath(item: index, section: 0), dropOperation: .on)
        grid.dragEnded()
        await ui.until { !cleared.isEmpty && model.session(loose[0])?.parent == cleared }
        await check("its card's session /cleared while the menu showed: Move Under puts it under the one continuing it",
                    !cleared.isEmpty && model.session(loose[0])?.parent == cleared && model.gridRoots.contains { $0.id == cleared },
                    "parent \(parent()), continued by \(cleared.prefix(8)), on the grid \(model.gridRoots.contains { $0.id == cleared })")
        during = {}
        await endUndoGroup(model)
        model.undoManager?.undo()
        await ui.until { model.session(loose[0])?.parent == nil }

        // The card's session /clears under the drag: the grid still shows its old id.
        guard let second = grid.ids.firstIndex(of: loose[2]), let other = card(loose[2], collection, grid) else { return fail("the card") }
        let held = FakeDrag(session: loose[0], source: collection, at: center(other.bounds, in: other))
        _ = propose(grid, collection, held, item: second, operation: .on)
        let continued = clear(loose[2], pid: 999_717, model)
        let stale = grid.ids.contains(loose[2])
        let ring = propose(grid, collection, held, item: second, operation: .on)
        await endUndoGroup(model)
        _ = grid.collectionView(collection, acceptDrop: held, indexPath: IndexPath(item: second, section: 0), dropOperation: .on)
        grid.dragEnded()
        await ui.until { model.session(loose[0])?.parent == continued }
        await check("its card's session /cleared under the drag: the card still takes it, Move Under puts it under the one continuing it",
                    ring.0 == .move && model.session(loose[0])?.parent == continued,
                    "ring \(ring), grid showed the old id \(stale), parent \(parent()), continued by \(continued.prefix(8))")
        for pid: Int32 in [999_716, 999_717] { model.exitWatchers.removeValue(forKey: pid)?.cancel() }
    }

    /// `id` runs /clear: it ends, and a new id continues its card, its team and its place. The new id.
    static func clear(_ id: String, pid: Int32, _ model: AppModel) -> String {
        let new = UUID().uuidString.lowercased()
        // Its Claude stands for a running one: the exit watch is on HQ's own process.
        let watch = DispatchSource.makeProcessSource(identifier: getpid(), eventMask: .exit, queue: .main)
        watch.resume()
        model.exitWatchers[pid] = watch
        if var item = model.session(id) {
            item.pid = pid
            model.put(item)
        }
        SelfTest.agent("hook", ["event": "{\"hook_event_name\":\"SessionEnd\",\"session_id\":\"\(id)\",\"cwd\":\"/tmp\",\"reason\":\"clear\"}"])
        SelfTest.agent("hook", ["event": "{\"hook_event_name\":\"SessionStart\",\"session_id\":\"\(new)\",\"cwd\":\"/tmp\",\"source\":\"clear\"}",
                                "pid": "\(pid)", "ghostty": "true"])
        return new
    }

}
