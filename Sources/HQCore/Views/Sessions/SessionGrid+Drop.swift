import AppKit
import HQKit
import SwiftUI

extension SessionGrid.Coordinator {
    // MARK: Drag and drop

    func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool { true }

    func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint,
                        forItemsAt indexPaths: Set<IndexPath>) {
        hold()
        DragItem.began()
        // As a task's (DESIGN.md §5): the card alone, in a list formation.
        session.draggingFormation = .list
        let paths = indexPaths.sorted()
        session.enumerateDraggingItems(options: [], for: collectionView, classes: [NSPasteboardItem.self], searchOptions: [:]) { [weak self] item, index, _ in
            guard let self, paths.indices.contains(index), let frame = collectionView.item(at: paths[index])?.view.frame,
                  let image = self.dragImage(of: paths[index].item, size: frame.size) else { return }
            item.setDraggingFrame(frame, contents: image)
        }
    }

    /// A card as it drags: alone, at its own size, no ring, tint or glow.
    func dragImage(of index: Int, size: CGSize) -> NSImage? {
        guard ids.indices.contains(index), let content = contents[ids[index]], let grid else { return nil }
        return SessionGrid.image(of: SessionCard.dragged(content, now: now), size: size, in: grid)
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        guard ids.indices.contains(indexPath.item) else { return nil }
        return DragItem.session(ids[indexPath.item], line: model.line(of: .session(ids[indexPath.item])))
    }

    /// A session over a card's middle drops onto it (its ring); over its edge or a gap it lands there (the line). AppKit is
    /// told it drops onto a card whatever lands, so the cards hold still.
    func collectionView(_ collectionView: NSCollectionView, validateDrop info: NSDraggingInfo,
                        proposedIndexPath path: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
                        dropOperation operation: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        let pasteboard = info.draggingPasteboard
        hold()
        if !DragItem.tasks(on: pasteboard).isEmpty {
            // A task links to the card it's dropped on.
            show(nil)
            let index = path.pointee.item
            guard ids.indices.contains(index) else { return setDropTarget(nil) }
            operation.pointee = .on
            setDropTarget(IndexPath(item: index, section: 0))
            return .link
        }
        guard let id = DragItem.session(on: pasteboard), fromHQ(info, collectionView), !ids.isEmpty,
              let drop = drop(of: id, at: collectionView.convert(info.draggingLocation, from: nil)) else {
            show(nil)
            return []
        }
        show(drop)
        path.pointee = IndexPath(item: min(max(path.pointee.item, 0), ids.count - 1), section: 0) as NSIndexPath
        operation.pointee = .on
        return .move
    }

    /// A drag from the grid or from the open team's card: HQ's own sessions.
    private func fromHQ(_ info: NSDraggingInfo, _ collectionView: NSCollectionView) -> Bool {
        info.draggingSource as? NSCollectionView === collectionView || info.draggingSource is TeamCardView
    }

    /// Where a session dragged to a point of the grid lands (DESIGN.md §5): a card's middle drops onto it; its edge (its
    /// outer sixth on two columns, its top or bottom quarter on one) or the gap nearest, right before or after it.
    func drop(of id: String, at point: NSPoint) -> SessionDrop? {
        guard !ids.isEmpty, width > 0 else { return nil }
        let frames = ids.indices.map { SessionGrid.frame(of: $0, width: width) }
        let index = frames.indices.min { Self.distance(frames[$0], point) < Self.distance(frames[$1], point) } ?? 0
        let frame = frames[index]
        let after: Bool
        if columns > 1 {
            let side = frame.width / 6
            if point.x < frame.minX + side {
                after = false
            } else if point.x > frame.maxX - side {
                after = true
            } else if point.y >= frame.minY, point.y <= frame.maxY {
                return model.canDrop(id, on: ids[index]) ? .onto(ids[index]) : nil
            } else {
                after = point.x > frame.midX
            }
        } else {
            let edge = min(Metric.dropEdge, frame.height / 4)
            if point.y < frame.minY + edge {
                after = false
            } else if point.y > frame.maxY - edge {
                after = true
            } else {
                return model.canDrop(id, on: ids[index]) ? .onto(ids[index]) : nil
            }
        }
        return gridPlace(beside: index, after: after)
    }

    /// The place right before or after a card on the grid, and its line in the gap beside it: upright on two columns,
    /// across on one, its ring at its start.
    func gridPlace(beside index: Int, after: Bool) -> SessionDrop {
        let frame = SessionGrid.frame(of: index, width: width)
        let card = ids[index]
        let place = after ? SessionPlace(parent: nil, before: ids.indices.contains(index + 1) ? ids[index + 1] : nil, after: card)
            : SessionPlace(parent: nil, before: card, after: index > 0 ? ids[index - 1] : nil)
        let half = Metric.cardGap / 2
        if columns > 1 {
            let x = after ? frame.maxX + half : frame.minX - half
            return .place(place, line: DropLine(from: CGPoint(x: x, y: frame.minY), to: CGPoint(x: x, y: frame.maxY)))
        }
        let y = after ? frame.maxY + half : frame.minY - half
        return .place(place, line: DropLine(from: CGPoint(x: frame.minX, y: y), to: CGPoint(x: frame.maxX, y: y)))
    }

    private static func distance(_ rect: CGRect, _ point: CGPoint) -> CGFloat {
        hypot(max(rect.minX - point.x, 0, point.x - rect.maxX), max(rect.minY - point.y, 0, point.y - rect.maxY))
    }

    /// The card it drops onto takes the ring; a place shows its line.
    func show(_ drop: SessionDrop?) {
        self.drop = drop
        if case .onto(let target)? = drop, let index = ids.firstIndex(of: target) {
            setDropTarget(IndexPath(item: index, section: 0))
        } else {
            setDropTarget(nil)
        }
        if case .place(_, let line)? = drop { grid?.lineView.show(line) } else { grid?.lineView.show(nil) }
    }

    @discardableResult
    private func setDropTarget(_ path: IndexPath?) -> NSDragOperation {
        guard dropTarget != path else { return [] }
        dropTarget = path
        refreshVisible()
        return []
    }

    func collectionView(_ collectionView: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath: IndexPath,
                        dropOperation: NSCollectionView.DropOperation) -> Bool {
        let pasteboard = info.draggingPasteboard
        defer { show(nil) }
        if case let tasks = DragItem.tasks(on: pasteboard), !tasks.isEmpty {
            guard ids.indices.contains(indexPath.item), model.session(ids[indexPath.item]) != nil else { return false }
            let session = ids[indexPath.item]
            for task in tasks { model.link(task: task, session: session) }
            return true
        }
        let point = collectionView.convert(info.draggingLocation, from: nil)
        guard let id = DragItem.session(on: pasteboard), fromHQ(info, collectionView), let drop = drop(of: id, at: point) else {
            if let id = DragItem.session(on: pasteboard) { model.logDrop("drop of \(model.dragLabel(id)) on the grid: refused there") }
            return false
        }
        switch drop {
        case .onto(let target):
            model.logDrop("drop of \(model.dragLabel(id)) onto card \(model.dragLabel(target)): the menu asks")
            // After AppKit is done with the drag session.
            DispatchQueue.main.async { [weak self] in self?.showDropMenu(id, onto: target, at: point, in: collectionView) }
        case .place(let place, _):
            land(id, at: place)
        }
        return true
    }

    /// A session let go between cards or rows lands there at once, selected; one Undo step (DESIGN.md §5). Its ids
    /// as the sessions are now; drags.log says where it went.
    @discardableResult
    func land(_ dropped: String, at shown: SessionPlace, as what: String = "Drop") -> Bool {
        let (id, place) = (model.currentID(of: dropped), model.currentPlace(shown))
        let was = model.sessionTree.parent(of: id)
        let from = ids.firstIndex(of: id)
        landing = true
        guard model.placeSession(id, at: place) else {
            landing = false
            model.logDrop("\(what): \(model.dragLabel(id)) \(model.dragPlace(place.parent))\(Self.beside(place, model)): nothing changed")
            return false
        }
        model.logDrop("\(what): \(model.dragLabel(id)) now \(model.dragPlace(place.parent))\(Self.beside(place, model)), was \(model.dragPlace(was))")
        // A card moved among the cards takes its new place now: the update that follows finds the grid in order.
        let shown = model.shownRoots.map(\.id)
        if let from, let to = shown.firstIndex(of: id), Set(shown) == Set(ids), let collection = grid?.collection {
            ids = shown
            collection.moveItem(at: IndexPath(item: from, section: 0), to: IndexPath(item: to, section: 0))
        }
        select(id, scroll: false)
        return true
    }

    private static func beside(_ place: SessionPlace, _ model: AppModel) -> String {
        if let before = place.before { return ", before \(model.dragLabel(before))" }
        if let after = place.after { return ", after \(model.dragLabel(after))" }
        return ", last"
    }

    /// A session dropped onto another (DESIGN.md §5), as a task's drop menu: Move Under it, Move Above or Below it, Make
    /// Root (when it has a parent), Cancel. Each choice acts on the sessions the cards show when it runs.
    func showDropMenu(_ dropped: String, onto over: String, at point: NSPoint, in view: NSView) {
        let (id, target) = (model.currentID(of: dropped), model.currentID(of: over))
        guard let moving = model.session(id), let onto = model.session(target) else {
            return model.logDrop("drop of \(model.dragLabel(dropped)) onto \(model.dragLabel(over)): a session is gone, no menu")
        }
        let tree = model.sessionTree
        let parent = tree.parent(of: id)
        let beside = tree.parent(of: target)
        let name = "“\(MenuAction.short(onto.name))”"
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(.sectionHeader(title: "Drop “\(MenuAction.short(moving.name))”"))
        menu.addItem(MenuAction.item("Move Under \(name)", enabled: parent != target && model.canDrop(id, on: target)) { [weak self] in
            self?.choose(.under, id, onto: target)
        })
        for after in [false, true] {
            let place = after ? SessionPlace(parent: beside, after: target) : SessionPlace(parent: beside, before: target)
            menu.addItem(MenuAction.item("Move \(after ? "Below" : "Above") \(name)", enabled: model.canPlace(id, place)) { [weak self] in
                self?.choose(after ? .below : .above, id, onto: target)
            })
        }
        if parent != nil {
            menu.addItem(MenuAction.item("Make Root") { [weak self] in self?.choose(.root, id, onto: target) })
        }
        menu.addItem(.separator())
        menu.addItem(MenuAction.item("Cancel") { [weak self] in
            guard let self else { return }
            model.logDrop("Cancel: \(model.dragLabel(id)) stays \(model.dragPlace(model.sessionTree.parent(of: id)))")
        })
        if let pick = SessionGrid.pickDropChoice {
            if let item = pick(menu) { (item.representedObject as? MenuAction)?.run() }
            return
        }
        menu.popUp(positioning: nil, at: point, in: view)
    }

    enum DropChoice: String {
        case under = "Move Under", above = "Move Above", below = "Move Below", root = "Make Root"
    }

    /// A drop menu's choice, on the sessions as they are when it runs: one of them may have changed id while the menu
    /// showed (/clear). It moves, selected, or drags.log says why not.
    func choose(_ choice: DropChoice, _ dropped: String, onto over: String) {
        let (id, target) = (model.currentID(of: dropped), model.currentID(of: over))
        switch choice {
        case .above, .below:
            let place = SessionPlace(parent: model.sessionTree.parent(of: target), before: choice == .above ? target : nil, after: choice == .below ? target : nil)
            land(id, at: place, as: choice.rawValue)
        case .under, .root:
            let was = model.sessionTree.parent(of: id)
            let parent = choice == .under ? target : nil
            guard choice == .root || model.canDrop(id, on: target) else {
                return model.logDrop("\(choice.rawValue): \(model.dragLabel(id)) under \(model.dragLabel(target)): refused, "
                                     + (model.session(target)?.isRunning == true ? "it's in its own team" : "that session ended"))
            }
            landing = true
            guard model.setParent(id, to: parent) else {
                landing = false
                return model.logDrop("\(choice.rawValue): \(model.dragLabel(id)) \(model.dragPlace(parent)): nothing changed")
            }
            model.logDrop("\(choice.rawValue): \(model.dragLabel(id)) now \(model.dragPlace(parent)), was \(model.dragPlace(was))")
            select(id)
        }
    }
}
