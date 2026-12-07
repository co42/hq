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

    /// Every task under one, by state: what its progress shows. The backlog stays out of the total.
    public struct Tally: Sendable, Hashable {
        public var done = 0
        public var doing = 0
        public var blocked = 0
        public var ready = 0
        public var waiting = 0
        public var later = 0
        public var total: Int { done + doing + blocked + ready + waiting }
        /// Neither done, doing nor blocked: to do.
        public var rest: Int { ready + waiting }

        public init(done: Int = 0, doing: Int = 0, blocked: Int = 0, ready: Int = 0, waiting: Int = 0, later: Int = 0) {
            self.done = done
            self.doing = doing
            self.blocked = blocked
            self.ready = ready
            self.waiting = waiting
            self.later = later
        }

        mutating func count(_ state: State) {
            switch state {
            case .done: done += 1
            case .doing: doing += 1
            case .blocked, .blockedBy, .held: blocked += 1
            case .ready: ready += 1
            case .waiting: waiting += 1
            case .later: later += 1
            }
        }

        static func += (a: inout Tally, b: Tally) {
            a.done += b.done
            a.doing += b.doing
            a.blocked += b.blocked
            a.ready += b.ready
            a.waiting += b.waiting
            a.later += b.later
        }
    }

    /// What's under a task: its tally, and the open tasks blocked themselves (Blocked, or blocked by an open task; not the
    /// held ones), in outline order.
    public struct Under: Sendable, Hashable {
        public var tally = Tally()
        public var blocked: [Int] = []

        public init(tally: Tally = Tally(), blocked: [Int] = []) {
            self.tally = tally
            self.blocked = blocked
        }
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
    private let states: [Int: State]
    private let under: [Int: Under]

    /// `tree` is the tasks' own: their parents as the outline shows them. Every state and what's under each task are worked
    /// out here, once: down the tree for what holds a task, then up it for the tallies.
    public init(_ nodes: [Node], tree: TaskTree) {
        let nodes = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let open: (Int) -> Bool = { nodes[$0].map { !$0.done } ?? false }
        var states: [Int: State] = [:]
        // In the backlog or under a backlog task: nothing under it is apart, its backlog tasks count as to do.
        var laterTasks = Set<Int>()
        func down(_ id: Int, held: Bool, later: Bool) {
            guard let node = nodes[id], states[id] == nil else { return }
            states[id] = Self.state(of: node, held: held, laterAbove: later, open: open)
            let holds = !node.done && (node.blocked || node.blockedBy.contains(where: open))
            let laterHere = !node.done && (later || node.later)
            if laterHere { laterTasks.insert(id) }
            for kid in tree.children(of: id) { down(kid, held: held || holds, later: laterHere) }
        }
        tree.top().forEach { down($0, held: false, later: false) }
        nodes.keys.forEach { down($0, held: false, later: false) }
        var under: [Int: Under] = [:]
        func up(_ id: Int) -> Under {
            var sum = Under()
            for kid in tree.children(of: id) {
                let state = states[kid] ?? .ready
                var below = up(kid)
                if laterTasks.contains(kid), !laterTasks.contains(id) {
                    // What a backlog task counted as to do is the backlog to the active task above it.
                    below.tally.later += below.tally.ready
                    below.tally.ready = 0
                }
                sum.tally.count(state == .later && laterTasks.contains(id) ? .ready : state)
                sum.tally += below.tally
                if state == .blocked || state == .blockedBy { sum.blocked.append(kid) }
                sum.blocked += below.blocked
            }
            under[id] = sum
            return sum
        }
        tree.top().forEach { _ = up($0) }
        self.nodes = nodes
        self.tree = tree
        self.states = states
        self.under = under
    }

    public init(_ nodes: [Node]) {
        self.init(nodes, tree: TaskTree(nodes.map { TaskTree.Node(id: $0.id, parent: $0.parent) }))
    }

    /// A link to a task that's gone or done holds nothing.
    private func open(_ id: Int) -> Bool { nodes[id].map { !$0.done } ?? false }

    private static func state(of node: Node, held: Bool, laterAbove: Bool, open: (Int) -> Bool) -> State {
        if node.done { return .done }
        if node.blocked { return .blocked }
        if node.blockedBy.contains(where: open) { return .blockedBy }
        if node.doing { return .doing }
        if node.later || laterAbove { return .later }
        if held { return .held }
        if node.after.contains(where: open) { return .waiting }
        return .ready
    }

    public func state(_ id: Int) -> State { states[id] ?? .ready }

    /// The nearest open task above it that's Blocked or blocked by an open task: it holds what's under it.
    public func holder(_ id: Int) -> Int? {
        tree.ancestors(of: id).first { nodes[$0].map { !$0.done && ($0.blocked || $0.blockedBy.contains(where: open)) } ?? false }
    }

    /// The tasks still holding it, in its order.
    public func openBlockers(_ id: Int) -> [Int] { (nodes[id]?.blockedBy ?? []).filter(open) }

    /// The tasks it still comes after.
    public func openBefore(_ id: Int) -> [Int] { (nodes[id]?.after ?? []).filter(open) }

    /// Every task under it, never itself, by state.
    public func tally(of id: Int) -> Tally { under[id]?.tally ?? Tally() }

    /// The open tasks under it blocked themselves, in outline order.
    public func blocked(under id: Int) -> [Int] { under[id]?.blocked ?? [] }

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
