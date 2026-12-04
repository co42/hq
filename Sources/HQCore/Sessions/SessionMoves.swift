import AppKit
import HQKit

extension AppModel {
    var nextGridOrder: Double { (sessions.map(\.order).max() ?? 0) + 1 }

    func currentPlace(_ place: SessionPlace) -> SessionPlace {
        SessionPlace(parent: place.parent.map(currentID), before: place.before.map(currentID), after: place.after.map(currentID))
    }

    /// Move Under and Make Root (nil): its place in a team, last among its new siblings; a new root right after the
    /// team it leaves. Never under itself or a session below it. False when nothing changed.
    @discardableResult
    func setParent(_ id: SessionItem.ID, to parent: SessionItem.ID?) -> Bool {
        let (id, parent) = (currentID(of: id), parent.map(currentID))
        guard let spots = sessionTree.spots(id, under: parent) else { return false }
        move(to: spots, name: parent == nil ? "Make Root" : "Move Under")
        return true
    }

    /// Whether a session can go to a place: never under itself or its own team, nor under an ended one it isn't under yet.
    func canPlace(_ id: SessionItem.ID, _ place: SessionPlace) -> Bool {
        let (id, place) = (currentID(of: id), currentPlace(place))
        guard session(id) != nil else { return false }
        guard let parent = place.parent else { return true }
        let tree = sessionTree
        return tree.canMove(id, under: parent) && (tree.parent(of: id) == parent || session(parent)?.isRunning == true)
    }

    /// A drop between cards or rows, Move Above or Below, a ⇧ arrow: the session goes to the place (`SessionTree.spots`).
    /// One Undo step, named after the move. False when nothing changed.
    @discardableResult
    func placeSession(_ id: SessionItem.ID, at place: SessionPlace, name: String? = nil) -> Bool {
        let (id, place) = (currentID(of: id), currentPlace(place))
        let tree = sessionTree
        guard canPlace(id, place), let spots = tree.spots(id, at: place) else { return false }
        let from = tree.parent(of: id)
        move(to: spots, name: name ?? (from == place.parent ? "Move Session" : place.parent == nil ? "Make Root" : "Move Under"))
        return true
    }

    /// Each session to its parent and order, one Undo step that puts back every one it touched.
    private func move(to spots: [SessionItem.ID: SessionTree.Spot], name: String) {
        var old: [SessionItem.ID: SessionTree.Spot] = [:]
        for (id, spot) in spots {
            guard var item = session(id) else { continue }
            old[id] = SessionTree.Spot(parent: item.parent, order: item.order)
            item.parent = spot.parent
            item.order = spot.order
            put(item)
        }
        registerUndo(name) { $0.move(to: old, name: name) }
    }

    /// Its siblings as the page shows them: the cards (those the search leaves), or its parent's shown sessions.
    private func shownSiblings(of id: SessionItem.ID, in tree: SessionTree) -> [SessionItem.ID] {
        guard let parent = tree.parent(of: id) else { return shownRoots.map(\.id) }
        return tree.children(of: parent).filter(tree.isShown)
    }

    /// ⇧↑ ⇧↓ (DESIGN.md §5, Keys): a step among its siblings; past the first or last, out one level, above or below its
    /// parent, unless the key is held.
    @discardableResult
    func shiftSession(_ id: SessionItem.ID, by offset: Int, leavingParent: Bool = true) -> Bool {
        let tree = sessionTree
        guard let place = tree.shift(id, by: offset, among: shownSiblings(of: id, in: tree), leavingParent: leavingParent) else { return false }
        return placeSession(id, at: place, name: offset < 0 ? SessionMove.up.name : SessionMove.down.name)
    }

    /// ⇧→: under the sibling before it, last of its sessions; not under an ended one.
    @discardableResult
    func indentSession(_ id: SessionItem.ID) -> Bool {
        let tree = sessionTree
        guard let place = tree.indent(id, among: shownSiblings(of: id, in: tree)) else { return false }
        return placeSession(id, at: place, name: "Indent")
    }

    /// ⇧←: one level out, right after its parent.
    @discardableResult
    func outdentSession(_ id: SessionItem.ID) -> Bool {
        guard let place = sessionTree.outdent(id) else { return false }
        return placeSession(id, at: place, name: "Outdent")
    }

    /// A ⇧ arrow on the selected card or row, or its Session menu item: the session moves and stays selected; leaving the
    /// open team folds it, and joining a folded team opens it (DESIGN.md §5, Keys).
    func move(session id: SessionItem.ID, _ move: SessionMove, held: Bool = false) {
        if movesOnScreen(id) {
            if let place = cardPlace(id, move) { placeSession(id, at: place, name: move.name) }
        } else {
            switch move {
            case .up: shiftSession(id, by: -1, leavingParent: !held)
            case .down: shiftSession(id, by: 1, leavingParent: !held)
            case .right: if !held { indentSession(id) }
            case .left: if !held { outdentSession(id) }
            }
        }
        let root = sessionTree.root(of: id)
        if let open = openTeam, root != open { foldTeam() }
        if root != id, openTeam != root { openTeam = root }
        selectedSession = id
    }

    /// A card on two columns: its ⇧ arrows move it on screen, never under another (DESIGN.md §5, Keys).
    func movesOnScreen(_ id: SessionItem.ID) -> Bool {
        gridColumns > 1 && sessionTree.parent(of: id) == nil
    }

    /// Where a card's ⇧ arrow takes it among the cards shown.
    private func cardPlace(_ id: SessionItem.ID, _ move: SessionMove) -> SessionPlace? {
        move.place(id, among: shownRoots.map(\.id), columns: gridColumns)
    }

    /// What the Session menu's moves can do for a session: Move Up, Move Down, and ⇧→ ⇧←: Indent and Outdent, or on two
    /// columns a card's Move Right and Move Left.
    func sessionMoves(_ id: SessionItem.ID) -> (up: Bool, down: Bool, right: Bool, left: Bool) {
        if movesOnScreen(id) {
            return (cardPlace(id, .up) != nil, cardPlace(id, .down) != nil, cardPlace(id, .right) != nil, cardPlace(id, .left) != nil)
        }
        let tree = sessionTree
        let siblings = shownSiblings(of: id, in: tree)
        guard siblings.contains(id) else { return (false, false, false, false) }
        let can = { (place: SessionPlace?) in place.map { self.canPlace(id, $0) } ?? false }
        return (can(tree.shift(id, by: -1, among: siblings, leavingParent: true)), can(tree.shift(id, by: 1, among: siblings, leavingParent: true)),
                can(tree.indent(id, among: siblings)), can(tree.outdent(id)))
    }
}
