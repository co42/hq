import AppKit
import HQKit
import SwiftUI

/// Where a drop lands, as the list shows it: onto a task (`index` is `onto`), or before the `index`-th shown child of a
/// parent (`.header` for the list's top level, none for a task window's own subtasks).
struct OutlineDrop: Equatable {
    static let onto = -1

    var parent: OutlineRow?
    var index: Int

    /// Onto a task's card: its menu asks what to do.
    static func onto(_ id: Int) -> OutlineDrop { OutlineDrop(parent: .task(id), index: onto) }

    /// The task it drops onto, if any.
    var target: Int? { index == Self.onto ? parent?.task : nil }
}

extension OutlineCoordinator {
    // MARK: Drag and drop

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard let id = task(atRow: row), let task = model.task(id) else { return nil }
        // A background test copy hears which tasks AppKit's tracking drags, and no session starts: one holds every app's keys.
        if let heard = Self.dragHeard {
            heard(id)
            return nil
        }
        // Never while its title is being edited: the field editor keeps its text drags.
        if (tableView.window?.firstResponder as? NSTextView)?.editedTitle?.task == id { return nil }
        // The whole card drags (2026-11-10): between cards it moves, onto a task the drop menu asks, onto a session card it
        // links, in another app it's the task's line.
        let pasteboard = NSPasteboardItem()
        pasteboard.setString("\(id)", forType: DragItem.taskType)
        pasteboard.setString(model.line(of: .task(task.id)), forType: .string)
        return pasteboard
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
        session.draggingFormation = .list
        // Each dragged task as its card alone.
        if let outline = tableView as? TaskOutlineView {
            let rows = Array(rowIndexes)
            session.enumerateDraggingItems(options: [], for: outline, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, index, _ in
                guard index < rows.count, let card = outline.cardFrame(ofRow: rows[index]), let image = outline.cardImage(ofRow: rows[index]) else { return }
                item.setDraggingFrame(card, contents: image)
            }
        }
        dragBegan(rowIndexes.compactMap(task(atRow:)))
        Self.dragStarted?(dragged)
    }

    func dragBegan(_ ids: [Int]) { dragged = ids }
    /// The UI test hears AppKit start a drag, with its tasks.
    static var dragStarted: (([Int]) -> Void)?
    /// The UI test hears each task AppKit's tracking would drag, instead of a drag.
    static var dragHeard: ((Int) -> Void)?

    /// A change or a drag holds the row views AppKit no longer tracks: they go once it ends.
    var holdsRowViews: Bool { changingRows || !dragged.isEmpty }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        validateDrop(info)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        acceptDrop(info)
    }

    /// A drag over the rows, where `drop` says or else where the pointer is. The cards hold still (2026-11-10): the card it
    /// drops onto takes a ring, a move between cards shows its line.
    func validateDrop(_ info: NSDraggingInfo, at drop: OutlineDrop? = nil) -> NSDragOperation {
        let operation = proposeDrop(info, drop ?? dropAt(info))
        if operation.isEmpty {
            outline?.clearDrop()
        } else if let onto = proposedOnto {
            outline?.dropOnto = onto
            outline?.showDropLine(nil)
        } else {
            outline?.dropOnto = nil
            outline?.showDropLine(proposedBetween.flatMap(dropLine(_:)))
        }
        return operation
    }

    private func proposeDrop(_ info: NSDraggingInfo, _ drop: OutlineDrop?) -> NSDragOperation {
        proposedOnto = nil
        proposedBetween = nil
        guard let drop else { return [] }
        let carried = DragItem.routes(on: info.draggingPasteboard)
        if !carried.isEmpty {
            // Onto a task: they link there, or tasks ask what to do.
            guard let id = drop.target, !linkable(carried, to: id).isEmpty || carried.contains(where: { $0.taskID.map { $0 != id } ?? false })
            else { return [] }
            proposedOnto = id
            return .link
        }
        guard let ids = draggedIDs(info), !ids.isEmpty else { return [] }
        // On its own card, or one under it: nothing.
        if let id = drop.target {
            guard !ids.contains(where: { model.taskTree.subtree(of: $0).contains(id) }) else { return [] }
            proposedOnto = id
            return .move
        }
        guard let target = dropTarget(drop), model.taskTree.canMove(ids, to: target.container) else { return [] }
        proposedBetween = drop
        return .move
    }

    /// Where the pointer drops: links onto the task under it; tasks onto the middle of a card (its menu asks), else in the
    /// gap nearest the pointer, at the depth its x picks.
    private func dropAt(_ info: NSDraggingInfo) -> OutlineDrop? {
        guard let outline else { return nil }
        let point = outline.convert(info.draggingLocation, from: nil)
        let row = outline.row(at: point)
        if !DragItem.routes(on: info.draggingPasteboard).isEmpty { return task(atRow: row).map(OutlineDrop.onto) }
        let gap: Int
        if let id = task(atRow: row), let card = outline.cardFrame(ofRow: row) {
            // Over its own card or one under it: nowhere.
            if let ids = draggedIDs(info), ids.contains(where: { model.taskTree.subtree(of: $0).contains(id) }) { return nil }
            let edge = min(Metric.dropEdge, card.height / 4)
            if point.y > card.minY + edge, point.y < card.maxY - edge { return .onto(id) }
            gap = point.y < card.midY ? row : row + 1
        } else if row >= 0 {
            // The header row: before the first task.
            gap = snapshot.row(at: row) == .header ? row + 1 : row
        } else {
            gap = point.y < 0 ? 0 : outline.numberOfRows
        }
        return drop(inGap: gap, x: point.x)
    }

    /// A drop in the gap above row `gap`: after the task above it, or after one of its parents, down to the level of the
    /// task below; the deepest whose card starts left of `x`.
    func drop(inGap gap: Int, x: CGFloat) -> OutlineDrop {
        let top: OutlineRow? = root == nil ? .header : nil
        let below = task(atRow: gap)
        guard let above = task(atRow: gap - 1) else {
            if let below, let slot = snapshot.slot(of: .task(below)) { return OutlineDrop(parent: snapshot.parents[.task(below)], index: slot) }
            return OutlineDrop(parent: top, index: snapshot.children(of: top).count)
        }
        // Under a task whose subtasks show: its first subtask's place.
        if let below, snapshot.parents[.task(below)] == .task(above) { return OutlineDrop(parent: .task(above), index: 0) }
        let floor = below.flatMap { snapshot.parents[.task($0)] }
        var options: [(left: CGFloat, drop: OutlineDrop)] = []
        var row: OutlineRow? = .task(above)
        while let current = row, let id = current.task, let slot = snapshot.slot(of: current) {
            let parent = snapshot.parents[current]
            options.append((plan.card(of: id).left, OutlineDrop(parent: parent, index: slot + 1)))
            if below != nil, parent == floor { break }
            row = parent
        }
        return options.first { $0.left <= x }?.drop ?? options.last?.drop ?? OutlineDrop(parent: top, index: snapshot.children(of: top).count)
    }

    /// Where a move between cards lands, as a line: in the gap above the card it goes before, else under its new
    /// parent's last subtask, at that card's left; in a task with no subtasks shown, a level in under its card.
    private func dropLine(_ drop: OutlineDrop) -> NSRect? {
        guard let outline else { return nil }
        let kids = snapshot.children(of: drop.parent).compactMap(\.task)
        let thickness = Space.sm
        func line(_ card: NSRect, x: CGFloat, y: CGFloat) -> NSRect {
            NSRect(x: x, y: y - thickness / 2, width: max(card.maxX - x, 0), height: thickness)
        }
        if drop.index >= 0, drop.index < kids.count {
            guard case let row = row(of: kids[drop.index]), row >= 0, let card = outline.cardFrame(ofRow: row) else { return nil }
            return line(card, x: card.minX, y: card.minY - Metric.taskGap / 2)
        }
        if let last = kids.last {
            guard case let row = row(of: last), row >= 0, let card = outline.cardFrame(ofRow: row) else { return nil }
            return line(card, x: card.minX, y: outline.rect(ofRow: outline.lastRow(under: row)).maxY + Metric.taskGap / 2)
        }
        guard let id = drop.parent?.task, case let row = row(of: id), row >= 0, let card = outline.cardFrame(ofRow: row) else { return nil }
        let pad = plan.depth[id] == 0 ? Metric.storyTrayPadding : Metric.trayPadding
        return line(card, x: card.minX + pad + Metric.subtaskIndent, y: card.maxY + Metric.taskGap / 2)
    }

    /// A drop where `drop` says, or else where the pointer is.
    func acceptDrop(_ info: NSDraggingInfo, at given: OutlineDrop? = nil) -> Bool {
        outline?.clearDrop()
        guard let drop = given ?? dropAt(info) else { return false }
        let carried = DragItem.routes(on: info.draggingPasteboard)
        // Tasks onto a task: a menu asks where they go or how they link, once the drag is over.
        if let target = drop.target {
            let moved = draggedIDs(info) != nil
            let tasks = (draggedIDs(info) ?? carried.compactMap(\.taskID)).filter { $0 != target }
            if !tasks.isEmpty, let outline {
                let others = linkable(carried.filter { $0.taskID == nil }, to: target)
                if !others.isEmpty { model.link(others, to: target) }
                let point = outline.convert(info.draggingLocation, from: nil)
                DispatchQueue.main.async { [weak self] in self?.showDropMenu(tasks, onto: target, at: point, moved: moved) }
                return true
            }
        }
        if !carried.isEmpty {
            guard let id = drop.target, case let routes = linkable(carried, to: id), !routes.isEmpty else { return false }
            model.link(routes, to: id)
            return true
        }
        guard let ids = draggedIDs(info), let target = dropTarget(drop), model.taskTree.canMove(ids, to: target.container) else { return false }
        // The rows change once the drag session is over.
        DispatchQueue.main.async { [weak self] in self?.drop(ids, into: target.container, at: target.index) }
        return true
    }

    /// Tasks dropped onto a task: add them as its subtasks, above or below it, or link them to it. One Undo step each.
    func showDropMenu(_ ids: [Int], onto target: Int, at point: NSPoint, moved: Bool) {
        guard let outline, !ids.isEmpty, model.task(target) != nil else { return }
        let tree = model.taskTree
        let flow = model.taskFlow
        let menu = NSMenu()
        menu.autoenablesItems = false
        let key = "T-\(target)"
        let one = ids.count == 1
        let these = one ? "T-\(ids[0])" : "These \(ids.count)"
        func add(_ title: String, _ enabled: Bool, _ run: @escaping () -> Void) {
            let item = NSMenuItem(title: title, action: #selector(runDropChoice(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = DropChoice(run)
            item.isEnabled = enabled
            menu.addItem(item)
        }
        if let container = tree.container(of: target), let index = tree.index(of: target) {
            add(one ? "Add as Subtask of \(key)" : "Add as Subtasks of \(key)", tree.canMove(ids, to: .task(target))) { [weak self] in
                self?.drop(ids, into: .task(target), at: tree.children(of: target).count)
            }
            add("Add Above \(key)", tree.canMove(ids, to: container)) { [weak self] in self?.drop(ids, into: container, at: index) }
            add("Add Below \(key)", tree.canMove(ids, to: container)) { [weak self] in self?.drop(ids, into: container, at: index + 1) }
            menu.addItem(.separator())
        }
        let model = model
        add("Link to \(key)", true) { model.link(ids.map { ModalRoute.task($0) }, to: target) }
        add("\(key) Is Blocked by \(these)", ids.allSatisfy { flow.refusal(target, .blockedBy, $0) == nil }) {
            for id in ids { model.addLink(target, .blockedBy, id) }
        }
        add("\(these) \(one ? "Is" : "Are") Blocked by \(key)", ids.allSatisfy { flow.refusal($0, .blockedBy, target) == nil }) {
            for id in ids { model.addLink(id, .blockedBy, target) }
        }
        add("\(key) Comes After \(these)", ids.allSatisfy { flow.refusal(target, .after, $0) == nil }) {
            for id in ids { model.addLink(target, .after, id) }
        }
        add("\(these) \(one ? "Comes" : "Come") After \(key)", ids.allSatisfy { flow.refusal($0, .after, target) == nil }) {
            for id in ids { model.addLink(id, .after, target) }
        }
        if let pick = Self.pickDropChoice {
            if let item = pick(menu, moved) { runDropChoice(item) }
            return
        }
        menu.popUp(positioning: nil, at: point, in: outline)
    }

    /// The UI test picks from the drop menu instead of opening it: the grip's move or the carried task's, and what it chose.
    static var pickDropChoice: ((NSMenu, Bool) -> NSMenuItem?)?

    @objc private func runDropChoice(_ item: NSMenuItem) { (item.representedObject as? DropChoice)?.run() }

    /// The dropped rows stay selected where they landed.
    private func drop(_ ids: [Int], into container: TaskTree.Container, at index: Int) {
        guard model.drop(ids, into: container, at: index) else { return }
        // The rows land where they were dropped: no slide from where they were (2026-11-10).
        landing = true
        refresh()
        let rows = IndexSet(ids.map(row(of:)).filter { $0 >= 0 })
        if !rows.isEmpty { outline?.selectRowIndexes(rows, byExtendingSelection: false) }
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        DragItem.ended("task", operation: operation)
        dragEnded()
    }

    /// A drag ended, dropped, cancelled or outside the window: nothing stays marked. The rows change once AppKit is done
    /// with the drag session, after this call returns.
    func dragEnded() {
        dragged = []
        outline?.clearDrop()
        DispatchQueue.main.async { [weak self] in
            self?.refreshVisibleCells()
            self?.refresh()
        }
    }

    /// The mouse button is down: the system's, which a UI test sets so the user's own clicks beside it don't count.
    static var buttonDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }

    /// A drag whose end never comes (its source gone) holds the rows until the button has been up 3 s.
    func holdUntilDragEnds() {
        guard dragWatch == nil else { return }
        dragWatch = Task { [weak self] in
            var upSince: Date?
            while let self, !self.dragged.isEmpty {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Self.buttonDown() else { upSince = nil; continue }
                let since = upSince ?? .now
                upSince = since
                if Date.now.timeIntervalSince(since) >= 3 {
                    AppLog.write("outline: a drag of \(self.dragged) never ended; rows move again", to: "outline.log")
                    self.dragged = []
                }
            }
            self?.dragWatch = nil
            self?.refresh()
        }
    }

    /// What of the carried items can link to a task: not the task itself, nor what's linked there already.
    private func linkable(_ routes: [ModalRoute], to id: Int) -> [ModalRoute] {
        routes.filter { $0 != .task(id) && !model.isLinked($0, to: id) }
    }

    /// The tasks a grip moves.
    private func draggedIDs(_ info: NSDraggingInfo) -> [Int]? {
        let ids = info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: DragItem.taskType).flatMap(Int.init) } ?? []
        return ids.isEmpty ? nil : ids
    }

    /// Where a drop between cards lands, as the tree counts it.
    private func dropTarget(_ drop: OutlineDrop) -> (container: TaskTree.Container, index: Int)? {
        let tree = model.taskTree
        let onto = drop.index == OutlineDrop.onto
        switch drop.parent {
        case nil:
            // The page: the end of the list; a task's window: among its subtasks.
            guard let root else { return (.top, tree.top().count) }
            let shown = snapshot.children(of: nil).compactMap(\.task)
            if onto { return (.task(root), tree.children(of: root).count) }
            return (.task(root), treeIndex(before: drop.index, of: shown, in: tree.children(of: root)))
        case .header:
            // On the header: the end of the list.
            if onto { return (.top, tree.top().count) }
            let shown = snapshot.children(of: .header)
            let tasks = shown.compactMap(\.task)
            let before = shown.prefix(max(drop.index, 0)).compactMap(\.task).count
            return (.top, treeIndex(before: before, of: tasks, in: tree.top()))
        case .task(let parent):
            let shown = snapshot.children(of: .task(parent)).compactMap(\.task)
            if onto { return (.task(parent), tree.children(of: parent).count) }
            return (.task(parent), treeIndex(before: drop.index, of: shown, in: tree.children(of: parent)))
        case .loading:
            return nil
        }
    }

    /// A drop before the n-th shown child, as an index among all the children (search and filters hide some).
    private func treeIndex(before index: Int, of shown: [Int], in all: [Int]) -> Int {
        if index < shown.count { return all.firstIndex(of: shown[index]) ?? all.count }
        return shown.last.flatMap { all.firstIndex(of: $0) }.map { $0 + 1 } ?? all.count
    }
}
