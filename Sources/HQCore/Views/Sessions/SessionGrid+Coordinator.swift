import AppKit
import HQKit
import SwiftUI

extension SessionGrid {
    // MARK: Coordinator

    final class Coordinator: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
        var model: AppModel
        weak var grid: GridView?
        weak var link: GridLink?
        /// The cards: top-level sessions, in their order.
        var ids: [String] = []
        var contents: [String: CardContent] = [:]
        var now = Date.now
        var width: CGFloat = 0
        /// The card a dragged task or session hovers.
        var dropTarget: IndexPath?
        /// What a dragged session would do where it is on the grid: its ring, or its line.
        var drop: SessionDrop?
        /// A session landed where it was let go: the cards it moved take their places at once, nothing slides.
        var landing = false
        /// A drag from or over the grid, since then: the cards hold still until it ends, so AppKit's indexes stay true.
        private(set) var heldSince: Date?
        /// The last cards asked for, shown once a drag ends.
        private var latest: (sessions: [SessionItem], width: CGFloat, selected: String?, open: String?)?

        var columns: Int { SessionGrid.columns(for: width) }

        init(model: AppModel) {
            self.model = model
        }

        /// New or removed cards reload; a change inside cards only redraws them. Under a drag, no card comes or goes.
        func apply(_ sessions: [SessionItem], width: CGFloat, now: Date, selected: String?, open: String?) {
            PerfCount.time("grid apply") { applyNow(sessions, width: width, now: now, selected: selected, open: open) }
        }

        private func applyNow(_ sessions: [SessionItem], width: CGFloat, now: Date, selected: String?, open: String?) {
            guard let grid else { return }
            self.now = now
            latest = (sessions, width, selected, open)
            let newIDs = sessions.map(\.id)
            // A drag whose end never came lets the cards go 3 s after the button is up.
            if let since = heldSince, Date.now.timeIntervalSince(since) > 3, !OutlineCoordinator.buttonDown() {
                AppLog.write("grid: a drag never ended; cards move again", to: "clicks.log")
                heldSince = nil
            }
            let tree = model.sessionTree
            let item = SessionGrid.itemWidth(width)
            let built = Dictionary(sessions.map { ($0.id, model.cardContent($0, tree: tree, open: open, selected: selected, width: item)) },
                                   uniquingKeysWith: { first, _ in first })
            reveal(selected, among: newIDs, tree: tree, open: open)
            if heldSince != nil, newIDs != ids {
                for (id, content) in built where contents[id] != nil { contents[id] = content }
                refreshVisible()
                return
            }
            contents = built
            if width != self.width {
                self.width = width
                grid.layout(width: width)
                // The menu's moves follow the columns, after SwiftUI's update.
                let columns = self.columns
                DispatchQueue.main.async { [weak self] in if self?.model.gridColumns != columns { self?.model.gridColumns = columns } }
            }
            if newIDs != ids {
                let old = ids
                let oldSet = Set(old), newSet = Set(newIDs)
                ids = newIDs
                let removed = Set(old.indices.filter { !newSet.contains(old[$0]) }.map { IndexPath(item: $0, section: 0) })
                let inserted = Set(newIDs.indices.filter { !oldSet.contains(newIDs[$0]) }.map { IndexPath(item: $0, section: 0) })
                // A few cards that join or leave, the others keeping their order: the gap opens or closes. Anything else, or
                // no motion, reloads: the animator's zero-length fades left cards at 0%, never removed or shown (2026-11-11).
                if !Motion.still, !landing, removed.count + inserted.count <= 6, old.filter(newSet.contains) == newIDs.filter(oldSet.contains) {
                    Motion.appKit {
                        grid.collection.animator().performBatchUpdates {
                            grid.collection.deleteItems(at: removed)
                            grid.collection.insertItems(at: inserted)
                        } completionHandler: { [weak grid] _ in grid?.settleCards() }
                    }
                } else {
                    grid.collection.reloadData()
                    grid.settleCards()
                }
            }
            landing = false
            refreshVisible()
            let wanted: Set<IndexPath> = selected.flatMap { ids.firstIndex(of: $0) }.map { [IndexPath(item: $0, section: 0)] } ?? []
            if grid.collection.selectionIndexPaths != wanted {
                grid.collection.selectionIndexPaths = wanted
                refreshVisible()
            }
        }

        /// A session of a folded team selected (Tab back to it, a drop, a click on it elsewhere in HQ): its team opens.
        private func reveal(_ selected: String?, among cards: [String], tree: SessionTree, open: String?) {
            guard let selected, !cards.contains(selected), case let root = tree.root(of: selected), root != selected, cards.contains(root), open != root else { return }
            DispatchQueue.main.async { [weak self] in
                guard let model = self?.model, model.selectedSession == selected else { return }
                model.openTeam = root
            }
        }

        func refreshVisible() {
            guard let grid else { return }
            for case let item as CardItem in grid.collection.visibleItems() { refresh(item) }
        }

        private func refresh(_ item: CardItem) {
            guard let path = grid?.collection.indexPath(for: item), ids.indices.contains(path.item),
                  var content = contents[ids[path.item]] else { return }
            if dropTarget == path { content.dropTarget = content.session.id }
            item.show(content, now: now, model: model)
        }

        /// A card's session, or a row of the open team: what the keys reach.
        private func reaches(_ id: String) -> Bool {
            ids.contains(id) || (model.openTeam.map { open in ids.contains(open) && model.team(of: open).contains { $0.session.id == id } } ?? false)
        }

        // MARK: Data

        func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { ids.count }

        func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
            let item = collectionView.makeItem(withIdentifier: CardItem.id, for: indexPath)
            if let card = item as? CardItem, var content = contents[ids[indexPath.item]] {
                if dropTarget == indexPath { content.dropTarget = content.session.id }
                card.show(content, now: now, model: model)
            }
            return item
        }

        /// AppKit's gap between cards: never shown, a session's drop is always onto a card (its line shows where it lands).
        func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                            at indexPath: IndexPath) -> NSView {
            collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: NoGap.id, for: indexPath)
        }

        // MARK: Clicks and keys

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
            guard let path = indexPaths.first, ids.indices.contains(path.item) else { return }
            select(ids[path.item], scroll: false)
        }

        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
            refreshVisible()
        }

        /// A card or an open team's row selected; a selection that leaves the open team folds it.
        func select(_ id: String, scroll: Bool = true) {
            if let open = model.openTeam, model.sessionTree.root(of: id) != open { model.foldTeam() }
            model.selectedSession = id
            model.selectSection(.sessions)
            model.acknowledge(id)
            if scroll { scrollToVisible(id) }
            refreshVisible()
        }

        /// The page scrolls, not the grid: it has no scroll view of its own.
        private func scrollToVisible(_ id: String) {
            if let index = ids.firstIndex(of: id), let card = grid?.collection.item(at: IndexPath(item: index, section: 0))?.view {
                card.scrollToVisible(card.bounds)
            } else {
                link?.team?.scrollToVisible(row: id)
            }
        }

        /// Tab brought the keyboard here: the selected card or row, else the one selected when Tab left, else the first.
        func takeKeyboard() {
            guard let collection = grid?.collection, !ids.isEmpty else { return }
            let tree = model.sessionTree
            let id = [model.selectedSession, model.parkedItems[.sessions]].compactMap { $0 }.first { ids.contains(tree.root(of: $0)) } ?? ids[0]
            collection.window?.makeFirstResponder(collection)
            select(id)
        }

        /// A click on the open team's card: the keys go to the grid.
        func takeKeys() {
            guard let collection = grid?.collection else { return }
            collection.window?.makeFirstResponder(collection)
        }

        /// A double-click outside the face shows the session.
        func doubleClicked(at path: IndexPath) {
            guard ids.indices.contains(path.item) else { return }
            model.open(.session(ids[path.item]))
        }

        /// The arrows walk the cards, ↓ an open team's rows first; ⌘↓ ⌘↑ show and hide the selected team's sessions; Escape
        /// folds it; Return opens the selected session in Ghostty, Space shows its details (DESIGN.md §18).
        func key(_ event: NSEvent) -> Bool {
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if event.keyCode == 48, flags.subtracting(.shift).isEmpty {
                // The card unselects, kept aside by the model for when Tab comes back.
                model.moveSection(from: .sessions, by: flags.contains(.shift) ? -1 : 1)
                return true
            }
            switch (event.keyCode, flags) {
            case (53, []):
                guard model.openTeam != nil else { return false }
                model.foldTeam()
                return true
            case (125, [.command]), (126, [.command]):
                guard let id = model.selectedSession, reaches(id) else { return false }
                let root = model.sessionTree.root(of: id)
                if event.keyCode == 125 {
                    if model.openTeam != root { model.toggleTeam(root) }
                } else if model.openTeam == root {
                    model.foldTeam()
                }
                return true
            case (123...126, [.shift]):
                guard let id = model.selectedSession, reaches(id) else { return false }
                move(id, event.keyCode, held: event.isARepeat)
                return true
            case (123...126, []):
                walk(event.keyCode)
                return true
            default: break
            }
            guard let id = model.selectedSession, reaches(id), flags.isEmpty else { return false }
            switch event.keyCode {
            case 36, 76: model.open(id)
            case 49: model.open(.session(id))
            default: return false
            }
            return true
        }

        /// ⇧↑ ⇧↓ move a session among its siblings, ⇧→ under the previous one, ⇧← one level out, as a task's keys do; a held
        /// key moves among siblings only; a card on two columns moves on screen. It stays selected, its team open (DESIGN.md §5).
        func move(_ id: String, _ code: UInt16, held: Bool = false) {
            let move: SessionMove = switch code {
            case 126: .up
            case 125: .down
            case 124: .right
            default: .left
            }
            model.move(session: id, move, held: held)
            select(id)
        }

        /// ↓ on an open team walks its rows, and from its last row goes to the card below; the other arrows walk the cards.
        private func walk(_ code: UInt16) {
            guard !ids.isEmpty else { return }
            guard let current = model.selectedSession, reaches(current) else { return select(ids[0]) }
            let tree = model.sessionTree
            let root = tree.root(of: current)
            guard let index = ids.firstIndex(of: root) else { return select(ids[0]) }
            let rows = model.openTeam == root ? model.team(of: root, in: tree).map(\.session.id) : []
            let row = current == root ? -1 : rows.firstIndex(of: current) ?? -1
            func card(_ offset: Int) -> String { ids.indices.contains(index + offset) ? ids[index + offset] : current }
            let next = switch code {
            case 125: !rows.isEmpty && row < rows.count - 1 ? rows[row + 1] : card(columns)
            case 126: row > 0 ? rows[row - 1] : row == 0 ? root : card(-columns)
            case 124: card(1)
            default: card(-1)
            }
            select(next)
        }

        func menu(at point: NSPoint) -> NSMenu? {
            guard let grid, let path = grid.collection.indexPathForItem(at: point) else { return nil }
            return menu(for: path)
        }

        func menu(for path: IndexPath) -> NSMenu? {
            guard ids.indices.contains(path.item), let session = contents[ids[path.item]]?.session else { return nil }
            return NSHostingMenu(rootView: SessionMenu(session: session).environment(model))
        }

        /// A card's face focuses its session's terminal, or offers to resume it; the card's menu is a right-click.
        func faceClicked(at path: IndexPath) {
            guard ids.indices.contains(path.item) else { return }
            AppLog.write("face click on card \(path.item): \(contents[ids[path.item]].map { "\($0.session.name), \($0.session.status.state)" } ?? "gone")", to: "clicks.log")
            model.openFace(ids[path.item])
        }

        /// A team's toggle shows or hides its rows; one of its faces focuses that session's terminal; the state capsule opens
        /// the session's window, on its answer form when HQ holds its prompt. All act on the press.
        func spotClicked(at path: IndexPath, _ spot: CardView.Spot) {
            guard ids.indices.contains(path.item) else { return }
            AppLog.write("\(spot) on card \(path.item)", to: "clicks.log")
            switch spot {
            case .toggle:
                model.toggleTeam(ids[path.item])
                takeKeys()
            case .face(let id): model.openFace(id)
            case .state(let id): model.openState(id)
            }
        }

        func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, dragOperation operation: NSDragOperation) {
            DragItem.logEnd("card", operation: operation)
            dragEnded()
        }

        /// A drag starts over the grid: what came or went since the last one shows first, then the cards hold still.
        func hold() {
            guard heldSince == nil else { return }
            if let latest, latest.sessions.map(\.id) != ids {
                apply(latest.sessions, width: latest.width, now: now, selected: latest.selected, open: latest.open)
            }
            heldSince = .now
        }

        /// A drag ended, dropped or not: no card stays marked, and the cards that came or went while it lasted show.
        func dragEnded() {
            show(nil)
            guard heldSince != nil else { return }
            heldSince = nil
            // After AppKit is done with the drag session.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.heldSince == nil, let latest = self.latest else { return }
                self.apply(latest.sessions, width: latest.width, now: self.now, selected: self.model.selectedSession, open: self.model.openTeam)
            }
        }

        func copySelection() {
            if let id = model.selectedSession { model.copy([.session(id)]) }
        }
    }
}
