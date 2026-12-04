import Foundation

/// Where each task stands in its story, worked out from the tree, Blocked and the two links between tasks;
/// never stored. A task needs its subtasks; "blocked by" holds it until that task is done; Blocked and "blocked by" hold
/// what's under the task too; "after" is the order the user means and holds nothing.
public struct TaskFlow: Sendable {
    public struct Node: Sendable, Hashable {
        public var id: Int
        public var parent: Int?
        public var done: Bool
        public var doing: Bool
        /// Backlog: later, with everything under it.
        public var later: Bool
        public var blocked: Bool
        public var blockedBy: [Int]
        public var after: [Int]

        public init(id: Int, parent: Int? = nil, done: Bool = false, doing: Bool = false, later: Bool = false, blocked: Bool = false,
                    blockedBy: [Int] = [], after: [Int] = []) {
            self.id = id
            self.parent = parent
            self.done = done
            self.doing = doing
            self.later = later
            self.blocked = blocked
            self.blockedBy = blockedBy
            self.after = after
        }
    }

    public enum State: String, Sendable, Hashable {
        /// Done.
        case done
        /// Blocked by the user or a session, with or without a reason.
        case blocked
        /// Blocked by a task that isn't done.
        case blockedBy
        case doing
        /// In the backlog, or under a backlog task: later, never ready.
        case later
        /// Not doing, under a task that's Blocked or blocked by an open one: it waits with it.
        case held
        /// After a task that isn't done.
        case waiting
        /// Todo, and nothing holds it.
        case ready

        /// It can't go on: Blocked, blocked by an open task, or under one of those.
        public var isBlocked: Bool { self == .blocked || self == .blockedBy || self == .held }
    }

    /// A story's leaves by state: what its progress bar and counts show.
    public struct Tally: Sendable, Hashable {
        public var done = 0
        public var doing = 0
        public var blocked = 0
        public var ready = 0
        public var waiting = 0
        public var later = 0
        public var total: Int { done + doing + blocked + ready + waiting + later }

        public init() {}
    }

    /// Why a link can't be made.
    public enum Refusal: Sendable, Hashable {
        case itself, done, already, partOf, circle
    }

    public enum Link: Sendable, Hashable {
        case blockedBy, after
    }

    private let nodes: [Int: Node]
    private let tree: TaskTree

    /// `tree` is the tasks' own: their parents as the outline shows them.
    public init(_ nodes: [Node], tree: TaskTree) {
        self.nodes = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.tree = tree
    }

    public init(_ nodes: [Node]) {
        self.init(nodes, tree: TaskTree(nodes.map { TaskTree.Node(id: $0.id, parent: $0.parent) }))
    }

    /// A link to a task that's gone or done holds nothing.
    private func open(_ id: Int) -> Bool { nodes[id].map { !$0.done } ?? false }

    public func state(_ id: Int) -> State {
        guard let node = nodes[id] else { return .ready }
        if node.done { return .done }
        if node.blocked { return .blocked }
        if node.blockedBy.contains(where: open) { return .blockedBy }
        if node.doing { return .doing }
        if node.later || laterAbove(id) { return .later }
        if holder(id) != nil { return .held }
        if node.after.contains(where: open) { return .waiting }
        return .ready
    }

    /// The nearest open task above it that's Blocked or blocked by an open task: it holds what's under it.
    public func holder(_ id: Int) -> Int? {
        tree.ancestors(of: id).first { nodes[$0].map { !$0.done && ($0.blocked || $0.blockedBy.contains(where: open)) } ?? false }
    }

    /// An open task above it is in the backlog: what's under a later story is later too.
    private func laterAbove(_ id: Int) -> Bool {
        tree.ancestors(of: id).contains { nodes[$0].map { !$0.done && $0.later } ?? false }
    }

    /// The tasks still holding it, in its order.
    public func openBlockers(_ id: Int) -> [Int] { (nodes[id]?.blockedBy ?? []).filter(open) }

    /// The tasks it still comes after.
    public func openBefore(_ id: Int) -> [Int] { (nodes[id]?.after ?? []).filter(open) }

    /// Its subtasks without subtasks, at any depth, in outline order.
    public func leaves(of id: Int) -> [Int] {
        tree.subtree(of: id).dropFirst().filter { tree.children(of: $0).isEmpty }
    }

    public func tally(of id: Int) -> Tally {
        var tally = Tally()
        for leaf in leaves(of: id) {
            switch state(leaf) {
            case .done: tally.done += 1
            case .doing: tally.doing += 1
            case .blocked, .blockedBy, .held: tally.blocked += 1
            case .ready: tally.ready += 1
            case .waiting: tally.waiting += 1
            case .later: tally.later += 1
            }
        }
        return tally
    }

    /// What a story's filter keeps under it: every open task that is Blocked or doing, at any depth, with the tasks between
    /// them and it; not one only blocked by another task (2026-11-12).
    public func blockedOrDoing(under id: Int, in tree: TaskTree) -> Set<Int> {
        var shown = Set<Int>()
        func kept(_ id: Int) -> Bool { nodes[id].map { !$0.done && ($0.blocked || $0.doing) } ?? false }
        func visit(_ id: Int) -> Bool {
            var any = false
            for kid in tree.children(of: id) where visit(kid) || kept(kid) {
                shown.insert(kid)
                any = true
            }
            return any
        }
        _ = visit(id)
        return shown
    }

    /// The tasks that are blocked by it, or come after it.
    public func dependents(of id: Int, _ link: Link) -> [Int] {
        nodes.values.filter { (link == .blockedBy ? $0.blockedBy : $0.after).contains(id) }.map(\.id).sorted()
    }

    /// Nil when `task` may be blocked by, or come after, `other`.
    public func refusal(_ task: Int, _ link: Link, _ other: Int) -> Refusal? {
        guard task != other else { return .itself }
        guard let node = nodes[task] else { return .itself }
        if node.done { return .done }
        if (link == .blockedBy ? node.blockedBy : node.after).contains(other) { return .already }
        if descendants(of: task).contains(other) { return .partOf }
        if needs(other).contains(task) { return .circle }
        return nil
    }

    private func descendants(of id: Int) -> Set<Int> {
        Set(tree.subtree(of: id).dropFirst())
    }

    /// Everything a task waits for: its subtasks, what blocks it and what it comes after, and theirs.
    private func needs(_ id: Int) -> Set<Int> {
        var out = Set<Int>()
        var stack = [id]
        while let next = stack.popLast() {
            guard let node = nodes[next] else { continue }
            for other in tree.children(of: next) + node.blockedBy + node.after where out.insert(other).inserted { stack.append(other) }
        }
        return out
    }
}
