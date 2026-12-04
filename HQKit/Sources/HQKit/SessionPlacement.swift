import Foundation

/// Where a session goes (DESIGN.md §5): under `parent` (none: on the grid), right before `before`, else right after `after`,
/// else last among its sessions.
public struct SessionPlace: Equatable, Sendable {
    public var parent: String?
    public var before: String?
    public var after: String?

    public init(parent: String?, before: String? = nil, after: String? = nil) {
        self.parent = parent
        self.before = before
        self.after = after
    }
}

/// A session's moves by key, as a task's: ⇧↑ ⇧↓ ⇧→ ⇧←.
public enum SessionMove: Sendable {
    case up, down, left, right

    /// Its Undo step's name.
    public var name: String {
        switch self {
        case .up: "Move Up"
        case .down: "Move Down"
        case .left: "Move Left"
        case .right: "Move Right"
        }
    }

    /// Where a card moves on a grid of `columns`: to the place of the card left or right of it in its row, or above or below
    /// it; from the row before a short last row, down goes last. Nil at an edge.
    public func place(_ id: String, among cards: [String], columns: Int) -> SessionPlace? {
        let columns = max(columns, 1)
        guard let index = cards.firstIndex(of: id) else { return nil }
        let target: Int? = switch self {
        case .left: index % columns > 0 ? index - 1 : nil
        case .right: index % columns < columns - 1 && index + 1 < cards.count ? index + 1 : nil
        case .up: index >= columns ? index - columns : nil
        case .down: index / columns < (cards.count - 1) / columns ? min(index + columns, cards.count - 1) : nil
        }
        guard let target, target != index else { return nil }
        return target < index ? SessionPlace(parent: nil, before: cards[target]) : SessionPlace(parent: nil, after: cards[target])
    }
}

extension SessionTree {
    /// A session's parent and its order among its siblings, as stored.
    public struct Spot: Equatable, Sendable {
        public var parent: String?
        public var order: Double

        public init(parent: String?, order: Double) {
            self.parent = parent
            self.order = order
        }
    }

    /// Move Under and Make Root (nil): last among its new siblings; a new root right after the team it leaves. Nil when it
    /// sits there already, or would go under itself or a session below it.
    public func spots(_ id: String, under parent: String?) -> [String: Spot]? {
        guard nodes[id] != nil, self.parent(of: id) != parent else { return nil }
        if let parent {
            guard canMove(id, under: parent) else { return nil }
            return [id: Spot(parent: parent, order: (children(of: parent).compactMap { nodes[$0]?.order }.max() ?? 0) + 1)]
        }
        let team = root(of: id)
        let here = nodes[team]?.order ?? 0
        let next = roots.firstIndex(of: team).flatMap { roots.indices.contains($0 + 1) ? nodes[roots[$0 + 1]]?.order : nil }
        return [id: Spot(parent: nil, order: next.map { (here + $0) / 2 } ?? here + 1)]
    }

    /// A drop between cards or rows, Move Above or Below, a ⇧ arrow: the session under the place's parent, right before its
    /// `before`, else right after its `after`, else last; its new siblings take 1, 2, 3… in that order, their parents kept.
    /// Nil when nothing changes, or it would go under itself or a session below it.
    public func spots(_ id: String, at place: SessionPlace) -> [String: Spot]? {
        guard nodes[id] != nil else { return nil }
        if let parent = place.parent, !canMove(id, under: parent) { return nil }
        let current = place.parent.map { children(of: $0) } ?? roots
        var siblings = current.filter { $0 != id }
        let index = place.before.flatMap { siblings.firstIndex(of: $0) }
            ?? place.after.flatMap { siblings.firstIndex(of: $0).map { $0 + 1 } } ?? siblings.count
        siblings.insert(id, at: index)
        guard self.parent(of: id) != place.parent || siblings != current else { return nil }
        return Dictionary(uniqueKeysWithValues: siblings.enumerated().map { position, sibling in
            (sibling, Spot(parent: sibling == id ? place.parent : nodes[sibling]?.parent, order: Double(position + 1)))
        })
    }

    /// ⇧↑ ⇧↓: a step among its siblings as shown; past the first or last, out one level, above or below its parent, unless
    /// the key is held.
    public func shift(_ id: String, by offset: Int, among siblings: [String], leavingParent: Bool) -> SessionPlace? {
        guard let index = siblings.firstIndex(of: id) else { return nil }
        let parent = self.parent(of: id)
        if siblings.indices.contains(index + offset) {
            let next = siblings[index + offset]
            return offset < 0 ? SessionPlace(parent: parent, before: next) : SessionPlace(parent: parent, after: next)
        }
        guard leavingParent, let parent else { return nil }
        let out = self.parent(of: parent)
        return offset < 0 ? SessionPlace(parent: out, before: parent) : SessionPlace(parent: out, after: parent)
    }

    /// ⇧→: under the sibling shown before it, last of its sessions.
    public func indent(_ id: String, among siblings: [String]) -> SessionPlace? {
        guard let index = siblings.firstIndex(of: id), index > 0 else { return nil }
        return SessionPlace(parent: siblings[index - 1])
    }

    /// ⇧←: one level out, right after its parent.
    public func outdent(_ id: String) -> SessionPlace? {
        guard let parent = self.parent(of: id) else { return nil }
        return SessionPlace(parent: self.parent(of: parent), after: parent)
    }
}
