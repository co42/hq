import Foundation
import Testing
@testable import HQKit

/// Top level: 1 (children 2, 3; 3 has 4), 5, 6, 7.
private func sample() -> TaskTree {
    TaskTree([
        .init(id: 1, order: 1),
        .init(id: 2, parent: 1, order: 1),
        .init(id: 3, parent: 1, order: 2),
        .init(id: 4, parent: 3, order: 1),
        .init(id: 5, order: 2),
        .init(id: 6, order: 3),
        .init(id: 7, order: 4),
    ])
}

/// The tree after applying changes, as the app does.
private func applying(_ changes: [Int: TaskTree.Placement]?, to tree: TaskTree) -> TaskTree {
    var nodes = tree.nodes
    for (id, placement) in changes ?? [:] {
        nodes[id] = .init(id: id, parent: placement.parent, order: placement.order)
    }
    return TaskTree(Array(nodes.values))
}

/// The outline as text: `1[2 3[4]] 5 6 7`.
private func shape(_ tree: TaskTree, _ ids: [Int]? = nil) -> String {
    (ids ?? tree.top()).map { id in
        let kids = tree.children(of: id)
        return kids.isEmpty ? "\(id)" : "\(id)[\(shape(tree, kids))]"
    }.joined(separator: " ")
}

@Test func treeReadsParentsAndOrder() {
    let tree = sample()
    #expect(shape(tree) == "1[2 3[4]] 5 6 7")
    #expect(tree.top() == [1, 5, 6, 7])
    #expect(tree.children(of: 1) == [2, 3])
    #expect(tree.outline() == [1, 2, 3, 4, 5, 6, 7])
    #expect(tree.ancestors(of: 4) == [3, 1])
    #expect(tree.subtree(of: 1) == [1, 2, 3, 4])
}

@Test func missingParentsAndCyclesSitAtTheTop() {
    let tree = TaskTree([
        .init(id: 1, parent: 99, order: 1),
        .init(id: 2, parent: 3, order: 2),
        .init(id: 3, parent: 2, order: 3),
        .init(id: 4, parent: 2, order: 1),
    ])
    #expect(tree.top() == [1, 2, 3])
    #expect(tree.parent(of: 4) == 2)
}

@Test func newTasksGoAfterOrAsFirstChild() throws {
    let tree = sample()
    let after = try #require(tree.placeNew(after: 2, asFirstChild: false))
    #expect(after.0.parent == 1 && after.0.order > 1 && after.0.order < 2 && after.changes.isEmpty)
    let child = try #require(tree.placeNew(after: 3, asFirstChild: true))
    #expect(child.0.parent == 3 && child.0.order < 1)
    let end = try #require(tree.placeNew(in: .top))
    #expect(end.0.parent == nil && end.0.order > 4)
    let first = try #require(tree.placeNew(in: .top, at: 0))
    #expect(first.0.parent == nil && first.0.order < 1)
}

/// One change to the outline, as a key or a drag makes it.
enum TreeEdit: Sendable, CustomTestStringConvertible {
    case indent(Int)
    case outdent(Int)
    case shift(Int, by: Int)
    case move([Int], to: TaskTree.Container, at: Int)

    func changes(_ tree: TaskTree, shown: @escaping (Int) -> Bool) -> [Int: TaskTree.Placement]? {
        switch self {
        case .indent(let id): tree.indent(id, shown: shown)
        case .outdent(let id): tree.outdent(id)
        case .shift(let id, let offset): tree.shift(id, by: offset, shown: shown)
        case .move(let ids, let container, let index): tree.move(ids, to: container, at: index)
        }
    }

    var testDescription: String { "\(self)" }
}

/// Each edit on the sample, or with a hidden 8 among 1's subtasks (as Hide Done hides a done one), and the outline it
/// leaves; nil: refused.
@Test(arguments: [
    // Indent: under the sibling above; never the first.
    (TreeEdit.indent(3), false, "1[2[3[4]]] 5 6 7"),
    (.indent(2), false, nil),
    (.indent(1), false, nil),
    // Outdent: after its parent, its own subtasks along; a top-level task can't.
    (.outdent(3), false, "1[2] 3[4] 5 6 7"),
    (.outdent(4), false, "1[2 3 4] 5 6 7"),
    (.outdent(1), false, nil),
    // Shift among siblings; past the first or last one, out one level, before or after the parent.
    (.shift(5, by: -1), false, "5 1[2 3[4]] 6 7"),
    (.shift(2, by: 1), false, "1[3[4] 2] 5 6 7"),
    (.shift(1, by: -1), false, nil),
    (.shift(7, by: 1), false, nil),
    (.shift(2, by: -1), false, "2 1[3[4]] 5 6 7"),
    (.shift(3, by: 1), false, "1[2] 3[4] 5 6 7"),
    (.shift(4, by: -1), false, "1[2 4 3] 5 6 7"),
    // A hidden sibling is skipped: shift and indent go past it.
    (.shift(3, by: -1), true, "1[3[4] 2 8] 5 6 7"),
    (.shift(2, by: 1), true, "1[8 3[4] 2] 5 6 7"),
    (.indent(3), true, "1[2[3[4]] 8] 5 6 7"),
    (.shift(2, by: -1), true, "2 1[8 3[4]] 5 6 7"),
    // A drop on a row: its last child.
    (.move([6], to: .task(5), at: 0), false, "1[2 3[4]] 5[6] 7"),
    // Between rows: the index counts the dragged row where it is now.
    (.move([1], to: .top, at: 2), false, "5 1[2 3[4]] 6 7"),
    (.move([5], to: .top, at: 0), false, "5 1[2 3[4]] 6 7"),
    // On the list's header: its end.
    (.move([2], to: .top, at: 4), false, "1[3[4]] 5 6 7 2"),
    // Several rows keep their order; a child dragged with its parent rides along.
    (.move([7, 6, 4, 3], to: .top, at: 1), false, "1[2] 7 6 3[4] 5"),
    // Never into its own subtree, nor a task that isn't there.
    (.move([1], to: .task(4), at: 0), false, nil),
    (.move([1], to: .task(1), at: 0), false, nil),
    (.move([99], to: .top, at: 0), false, nil),
] as [(TreeEdit, Bool, String?)])
func treeEdits(_ edit: TreeEdit, hidden: Bool, _ expected: String?) {
    let tree = hidden ? TaskTree(sample().nodes.values.map { $0 } + [.init(id: 8, parent: 1, order: 1.5)]) : sample()
    let changes = edit.changes(tree, shown: { !hidden || $0 != 8 })
    #expect(changes.map { shape(applying($0, to: tree)) } == expected)
}

@Test func dropsWhereItAlreadyIsWriteNothing() {
    let tree = sample()
    #expect(tree.move([2], to: .task(1), at: 0) == [:])
    #expect(tree.move([2], to: .task(1), at: 1) == [:])
    #expect(!tree.canMove([3], to: .task(4)))
    #expect(tree.canMove([4], to: .task(2)))
}

@Test func siblingsRenumberWhenTheGapIsTooSmall() throws {
    let tree = TaskTree([
        .init(id: 1, order: 1),
        .init(id: 2, order: 1 + 1e-7),
        .init(id: 3, order: 5),
    ])
    let changes = try #require(tree.move([3], to: .top, at: 1))
    #expect(changes.count == 3)
    #expect(applying(changes, to: tree).top() == [1, 3, 2])
    #expect(changes.values.map(\.order).sorted() == [1, 2, 3])
}
