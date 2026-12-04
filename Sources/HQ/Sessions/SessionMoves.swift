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
        let tree = sessionTree
        guard var item = session(id), tree.parent(of: id) != parent else { return false }
        if let parent, !tree.canMove(id, under: parent) { return false }
        let old = (parent: item.parent, order: item.order)
        item.parent = parent
        if let parent {
            item.order = (tree.children(of: parent).compactMap { session($0)?.order }.max() ?? 0) + 1
        } else {
            let roots = tree.roots
            let team = tree.root(of: id)
            let here = session(team)?.order ?? nextGridOrder
            let next = roots.firstIndex(of: team).flatMap { roots.indices.contains($0 + 1) ? session(roots[$0 + 1])?.order : nil }
            item.order = next.map { (here + $0) / 2 } ?? here + 1
        }
        put(item)
        registerUndo(parent == nil ? "Make Root" : "Move Under") { $0.restorePlace(id, parent: old.parent, order: old.order) }
        return true
    }

    private func restorePlace(_ id: SessionItem.ID, parent: SessionItem.ID?, order: Double) {
        guard var item = session(id) else { return }
        let current = (parent: item.parent, order: item.order)
        item.parent = parent
        item.order = order
        put(item)
        registerUndo(parent == nil ? "Make Root" : "Move Under") { $0.restorePlace(id, parent: current.parent, order: current.order) }
    }

    /// Whether a session can go to a place: never under itself or its own team, nor under an ended one it isn't under yet.
    func canPlace(_ id: SessionItem.ID, _ place: SessionPlace) -> Bool {
        let (id, place) = (currentID(of: id), currentPlace(place))
        guard session(id) != nil else { return false }
        guard let parent = place.parent else { return true }
        let tree = sessionTree
        return tree.canMove(id, under: parent) && (tree.parent(of: id) == parent || session(parent)?.isRunning == true)
    }

    /// A drop between cards or rows, Move Above or Below, a ⇧ arrow: the session goes under the place's parent (none: the
    /// grid), right before its `before`, else right after its `after`, else last; its new siblings take 1, 2, 3… in that
    /// order. One Undo step, named after the move. False when nothing changed.
    @discardableResult
    func placeSession(_ id: SessionItem.ID, at place: SessionPlace, name: String? = nil) -> Bool {
        let (id, place) = (currentID(of: id), currentPlace(place))
        guard canPlace(id, place) else { return false }
        let tree = sessionTree
        let from = tree.parent(of: id)
        let current = place.parent.map { tree.children(of: $0) } ?? tree.roots
        var siblings = current.filter { $0 != id }
        let index = place.before.flatMap { siblings.firstIndex(of: $0) }
            ?? place.after.flatMap { siblings.firstIndex(of: $0).map { $0 + 1 } } ?? siblings.count
        siblings.insert(id, at: index)
        guard from != place.parent || siblings != current else { return false }
        var old: [SessionItem.ID: SessionPlace.Kept] = [:]
        for (position, sibling) in siblings.enumerated() {
            guard var item = session(sibling) else { continue }
            old[sibling] = SessionPlace.Kept(parent: item.parent, order: item.order)
            item.order = Double(position + 1)
            if sibling == id { item.parent = place.parent }
            put(item)
        }
        let name = name ?? (from == place.parent ? "Move Session" : place.parent == nil ? "Make Root" : "Move Under")
        registerUndo(name) { $0.restorePlaces(old, name: name) }
        return true
    }

    private func restorePlaces(_ places: [SessionItem.ID: SessionPlace.Kept], name: String) {
        var current: [SessionItem.ID: SessionPlace.Kept] = [:]
        for (id, kept) in places {
            guard var item = session(id) else { continue }
            current[id] = SessionPlace.Kept(parent: item.parent, order: item.order)
            item.parent = kept.parent
            item.order = kept.order
            put(item)
        }
        registerUndo(name) { $0.restorePlaces(current, name: name) }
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
        let siblings = shownSiblings(of: id, in: tree)
        guard let index = siblings.firstIndex(of: id) else { return false }
        let name = offset < 0 ? "Move Up" : "Move Down"
        let parent = tree.parent(of: id)
        if siblings.indices.contains(index + offset) {
            let next = siblings[index + offset]
            return placeSession(id, at: offset < 0 ? SessionPlace(parent: parent, before: next) : SessionPlace(parent: parent, after: next), name: name)
        }
        guard leavingParent, let parent else { return false }
        let out = tree.parent(of: parent)
        return placeSession(id, at: offset < 0 ? SessionPlace(parent: out, before: parent) : SessionPlace(parent: out, after: parent), name: name)
    }

    /// ⇧→: under the sibling before it, last of its sessions; not under an ended one.
    @discardableResult
    func indentSession(_ id: SessionItem.ID) -> Bool {
        let siblings = shownSiblings(of: id, in: sessionTree)
        guard let index = siblings.firstIndex(of: id), index > 0, canDrop(id, on: siblings[index - 1]) else { return false }
        return placeSession(id, at: SessionPlace(parent: siblings[index - 1]), name: "Indent")
    }

    /// ⇧←: one level out, right after its parent.
    @discardableResult
    func outdentSession(_ id: SessionItem.ID) -> Bool {
        let tree = sessionTree
        guard let parent = tree.parent(of: id) else { return false }
        return placeSession(id, at: SessionPlace(parent: tree.parent(of: parent), after: parent), name: "Outdent")
    }

    /// A ⇧ arrow on the selected card or row, or its Session menu item: the session moves and stays selected; leaving the
    /// open team folds it, and joining a folded team opens it (DESIGN.md §5, Keys).
    func move(session id: SessionItem.ID, _ move: SessionMove, held: Bool = false) {
        if movesOnScreen(id) {
            if let target = cardTarget(id, move) { moveCard(id, to: target, move) }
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

    /// Where a card moves on screen: the place left or right of it in its row, or of the card above or below it; from the
    /// row before a short last row, down goes last. Nil at an edge.
    private func cardTarget(_ id: SessionItem.ID, _ move: SessionMove) -> Int? {
        let cards = shownRoots.map(\.id), columns = max(gridColumns, 1)
        guard let index = cards.firstIndex(of: id) else { return nil }
        return switch move {
        case .left: index % columns > 0 ? index - 1 : nil
        case .right: index % columns < columns - 1 && index + 1 < cards.count ? index + 1 : nil
        case .up: index >= columns ? index - columns : nil
        case .down: index / columns < (cards.count - 1) / columns ? min(index + columns, cards.count - 1) : nil
        }
    }

    /// The card goes to the place of the card at `target` among the cards shown. One Undo step, named after the key.
    private func moveCard(_ id: SessionItem.ID, to target: Int, _ move: SessionMove) {
        let cards = shownRoots.map(\.id)
        guard let index = cards.firstIndex(of: id), cards.indices.contains(target), target != index else { return }
        let place = target < index ? SessionPlace(parent: nil, before: cards[target]) : SessionPlace(parent: nil, after: cards[target])
        let name = switch move {
        case .up: "Move Up"
        case .down: "Move Down"
        case .left: "Move Left"
        case .right: "Move Right"
        }
        placeSession(id, at: place, name: name)
    }

    /// What the Session menu's moves can do for a session: Move Up, Move Down, and ⇧→ ⇧←: Indent and Outdent, or on two
    /// columns a card's Move Right and Move Left.
    func sessionMoves(_ id: SessionItem.ID) -> (up: Bool, down: Bool, right: Bool, left: Bool) {
        if movesOnScreen(id) {
            return (cardTarget(id, .up) != nil, cardTarget(id, .down) != nil, cardTarget(id, .right) != nil, cardTarget(id, .left) != nil)
        }
        let tree = sessionTree
        let siblings = shownSiblings(of: id, in: tree)
        guard let index = siblings.firstIndex(of: id) else { return (false, false, false, false) }
        let out = tree.parent(of: id).map { canPlace(id, SessionPlace(parent: tree.parent(of: $0))) } ?? false
        return (index > 0 || out, index < siblings.count - 1 || out, index > 0 && canDrop(id, on: siblings[index - 1]), out)
    }
}

/// Where a session goes (DESIGN.md §5): under `parent` (none: on the grid), right before `before`, else right after `after`,
/// else last among its sessions.
struct SessionPlace: Equatable {
    var parent: SessionItem.ID?
    var before: SessionItem.ID?
    var after: SessionItem.ID?

    init(parent: SessionItem.ID?, before: SessionItem.ID? = nil, after: SessionItem.ID? = nil) {
        self.parent = parent
        self.before = before
        self.after = after
    }

    /// A session's parent and order before a move, for its Undo.
    struct Kept {
        var parent: SessionItem.ID?
        var order: Double
    }
}

/// A session's moves by key, as a task's: ⇧↑ ⇧↓ ⇧→ ⇧←.
enum SessionMove {
    case up, down, left, right
}
