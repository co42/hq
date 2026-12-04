import AppKit
import HQKit
import SwiftUI

extension OutlineCoordinator {
    // MARK: Drag and drop

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let id = (item as? OutlineNode)?.task, let task = model.task(id) else { return nil }
        // A background test copy hears which tasks AppKit's tracking drags, and no session starts: one holds every app's keys.
        if let heard = Self.dragHeard {
            heard(id)
            return nil
        }
        // Never while its title is being edited: the field editor keeps its text drags.
        if (outlineView.window?.firstResponder as? NSTextView)?.editedTitle?.task == id { return nil }
        // The whole card drags (2026-11-10): between cards it moves, onto a task the drop menu asks, onto a session card it
        // links, in another app it's the task's line.
        let pasteboard = NSPasteboardItem()
        pasteboard.setString("\(id)", forType: DragItem.taskType)
        pasteboard.setString(model.line(of: .task(task.id)), forType: .string)
        return pasteboard
    }

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItems draggedItems: [Any]) {
        session.draggingFormation = .list
        // Each dragged task as its card alone.
        if let outline = outlineView as? TaskOutlineView {
            let rows = draggedItems.map { outline.row(forItem: $0) }
            session.enumerateDraggingItems(options: [], for: outline, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, index, _ in
                guard index < rows.count, rows[index] >= 0, let card = outline.cardFrame(ofRow: rows[index]),
                      let image = outline.cardImage(ofRow: rows[index]) else { return }
                item.setDraggingFrame(card, contents: image)
            }
        }
        DragItem.began()
        dragBegan(draggedItems.compactMap { ($0 as? OutlineNode)?.task })
        Self.dragStarted?(dragged)
    }

    func dragBegan(_ ids: [Int]) { dragged = ids }
    /// The UI test hears AppKit start a drag, with its tasks.
    static var dragStarted: (([Int]) -> Void)?
    /// The UI test hears each task AppKit's tracking would drag, instead of a drag.
    static var dragHeard: ((Int) -> Void)?

    /// A change, a slide or a drag holds the row views AppKit no longer tracks: they go once it ends.
    var holdsRowViews: Bool { changingRows || sliding > 0 || landingWatch != nil || !dragged.isEmpty }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        let outline = outlineView as? TaskOutlineView
        let operation = proposeDrop(info, item: item, index: index, outline: outlineView)
        // The cards hold still (2026-11-10): the card it drops onto takes a ring, a move between cards shows its line.
        if operation.isEmpty {
            outline?.clearDrop()
        } else if let onto = proposedOnto {
            outline?.dropOnto = onto
            outline?.showDropLine(nil)
        } else {
            outline?.dropOnto = nil
            outline?.showDropLine(outline.flatMap { outline in proposedBetween.flatMap { dropLine(item: $0.item, index: $0.index, in: outline) } })
        }
        return operation
    }

    private func proposeDrop(_ info: NSDraggingInfo, item: Any?, index: Int, outline outlineView: NSOutlineView) -> NSDragOperation {
        proposedOnto = nil
        proposedBetween = nil
        var item = item
        var index = index
        let carried = DragItem.routes(on: info.draggingPasteboard)
        if !carried.isEmpty {
            // Onto the task under the pointer: they link there, or tasks ask what to do.
            guard let id = linkTarget(info, item: item, index: index, outline: outlineView),
                  !linkable(carried, to: id).isEmpty || carried.contains(where: { $0.taskID.map { $0 != id } ?? false }) else { return [] }
            outlineView.setDropItem(node(.task(id)), dropChildIndex: NSOutlineViewDropOnItemIndex)
            proposedOnto = id
            return .link
        }
        // The middle of a card takes the drop (its menu asks); its top and bottom quarters, and the space between cards,
        // move the task there.
        if let ids = draggedIDs(info), let outline = outlineView as? TaskOutlineView {
            let point = outline.convert(info.draggingLocation, from: nil)
            let row = outline.row(at: point)
            if row >= 0, let target = (outline.item(atRow: row) as? OutlineNode)?.task, let card = outline.cardFrame(ofRow: row),
               !ids.contains(where: { model.taskTree.subtree(of: $0).contains(target) }) {
                let edge = min(Metric.dropEdge, card.height / 4)
                if point.y > card.minY + edge, point.y < card.maxY - edge {
                    outline.setDropItem(node(.task(target)), dropChildIndex: NSOutlineViewDropOnItemIndex)
                    proposedOnto = target
                    return .move
                }
            }
        }
        // Onto a row outside its card's middle: above the card or below it, by the half the pointer is in.
        if index == NSOutlineViewDropOnItemIndex, let id = (item as? OutlineNode)?.task {
            // On its own card, or one under it: nothing.
            if let ids = draggedIDs(info), ids.contains(where: { model.taskTree.subtree(of: $0).contains(id) }) { return [] }
            let parent = outlineView.parent(forItem: item)
            let row = outlineView.row(forItem: item)
            guard var position = snapshot.children(of: kind(parent)).firstIndex(of: .task(id)), row >= 0,
                  let card = (outlineView as? TaskOutlineView)?.cardFrame(ofRow: row) else { return [] }
            if outlineView.convert(info.draggingLocation, from: nil).y > card.midY { position += 1 }
            outlineView.setDropItem(parent, dropChildIndex: position)
            item = parent
            index = position
        }
        guard let ids = draggedIDs(info), !ids.isEmpty, let target = dropTarget(item: item, index: index, outline: outlineView) else { return [] }
        guard model.taskTree.canMove(ids, to: target.container) else { return [] }
        proposedBetween = (item, index)
        return .move
    }

    /// Where a move between cards lands, as a line: in the gap above the card it goes before, else under its new
    /// parent's last subtask, at that card's left; in a task with no subtasks shown, a level in under its card.
    private func dropLine(item: Any?, index: Int, in outline: TaskOutlineView) -> NSRect? {
        let parent = kind(item)
        let kids = snapshot.children(of: parent).filter { if case .task = $0 { true } else { false } }
        let thickness = Space.sm
        func line(_ card: NSRect, x: CGFloat, y: CGFloat) -> NSRect {
            NSRect(x: x, y: y - thickness / 2, width: max(card.maxX - x, 0), height: thickness)
        }
        if index >= 0, index < kids.count {
            let row = outline.row(forItem: node(kids[index]))
            guard row >= 0, let card = outline.cardFrame(ofRow: row) else { return nil }
            return line(card, x: card.minX, y: card.minY - Metric.taskGap / 2)
        }
        if let last = kids.last {
            let row = outline.row(forItem: node(last))
            guard row >= 0, let card = outline.cardFrame(ofRow: row) else { return nil }
            return line(card, x: card.minX, y: outline.rect(ofRow: outline.lastRow(under: row)).maxY + Metric.taskGap / 2)
        }
        guard case .task(let id)? = parent else { return nil }
        let row = outline.row(forItem: node(.task(id)))
        guard row >= 0, let card = outline.cardFrame(ofRow: row) else { return nil }
        let pad = plan.depth[id] == 0 ? Metric.storyTrayPadding : Metric.trayPadding
        return line(card, x: card.minX + pad + Metric.subtaskIndent, y: card.maxY + Metric.taskGap / 2)
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        (outlineView as? TaskOutlineView)?.clearDrop()
        let carried = DragItem.routes(on: info.draggingPasteboard)
        // Tasks onto a task: a menu asks where they go or how they link, once the drag is over.
        if index == NSOutlineViewDropOnItemIndex, let target = (item as? OutlineNode)?.task {
            let moved = draggedIDs(info) != nil
            let tasks = (draggedIDs(info) ?? carried.compactMap(\.taskID)).filter { $0 != target }
            if !tasks.isEmpty {
                let others = linkable(carried.filter { $0.taskID == nil }, to: target)
                if !others.isEmpty { model.link(others, to: target) }
                let point = outlineView.convert(info.draggingLocation, from: nil)
                DispatchQueue.main.async { [weak self] in self?.showDropMenu(tasks, onto: target, at: point, moved: moved) }
                return true
            }
        }
        if !carried.isEmpty {
            guard let id = (item as? OutlineNode)?.task, case let routes = linkable(carried, to: id), !routes.isEmpty else { return false }
            model.link(routes, to: id)
            return true
        }
        guard let ids = draggedIDs(info), let target = dropTarget(item: item, index: index, outline: outlineView),
              model.taskTree.canMove(ids, to: target.container) else { return false }
        // The rows change once the drag session is over: until then AppKit keeps the drop gap's row heights.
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

    func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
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

    /// The task a link drop lands on: the row proposed, else the task row under the pointer.
    private func linkTarget(_ info: NSDraggingInfo, item: Any?, index: Int, outline: NSOutlineView) -> Int? {
        if index == NSOutlineViewDropOnItemIndex, let id = (item as? OutlineNode)?.task { return id }
        let row = outline.row(at: outline.convert(info.draggingLocation, from: nil))
        return row >= 0 ? (outline.item(atRow: row) as? OutlineNode)?.task : nil
    }

    /// The tasks a grip moves.
    private func draggedIDs(_ info: NSDraggingInfo) -> [Int]? {
        let ids = info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: DragItem.taskType).flatMap(Int.init) } ?? []
        return ids.isEmpty ? nil : ids
    }

    /// Where a drop lands, as the tree counts it; the outline is told where to show it.
    private func dropTarget(item: Any?, index: Int, outline: NSOutlineView) -> (container: TaskTree.Container, index: Int)? {
        let tree = model.taskTree
        switch kind(item) {
        case nil where root != nil:
            // A task's window: among its subtasks.
            guard let root else { return nil }
            let shown = snapshot.children(of: nil).compactMap { kind -> Int? in if case .task(let id) = kind { id } else { nil } }
            if index == NSOutlineViewDropOnItemIndex { return (.task(root), tree.children(of: root).count) }
            return (.task(root), treeIndex(before: index, of: shown, in: tree.children(of: root)))
        case nil:
            // Outside the list's rows: its end.
            let header = node(.header)
            let count = snapshot.children(of: .header).filter { if case .task = $0 { true } else { false } }.count
            outline.setDropItem(header, dropChildIndex: count)
            return (.top, tree.top().count)
        case .header:
            let shown = snapshot.children(of: .header)
            let tasks = shown.compactMap { kind -> Int? in if case .task(let id) = kind { id } else { nil } }
            if index == NSOutlineViewDropOnItemIndex {
                // On the header: the end of the list.
                return (.top, tree.top().count)
            }
            // After the quick-add line: snap to the tasks.
            let before = shown.prefix(max(index, 0)).filter { if case .task = $0 { true } else { false } }.count
            let snapped = before
            if snapped != index { outline.setDropItem(node(.header), dropChildIndex: snapped) }
            return (.top, treeIndex(before: before, of: tasks, in: tree.top()))
        case .task(let parent):
            let shown = snapshot.children(of: .task(parent)).compactMap { kind -> Int? in if case .task(let id) = kind { id } else { nil } }
            if index == NSOutlineViewDropOnItemIndex { return (.task(parent), tree.children(of: parent).count) }
            return (.task(parent), treeIndex(before: index, of: shown, in: tree.children(of: parent)))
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
