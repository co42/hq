import Foundation
import Testing
@testable import HQKit

/// a (d, b (c)), e, g (h); x under a parent that's gone.
private func sample() -> SessionTree {
    SessionTree([
        .init(id: "a", order: 1), .init(id: "b", parent: "a", order: 2), .init(id: "c", parent: "b", order: 1),
        .init(id: "d", parent: "a", order: 1), .init(id: "e", order: 2), .init(id: "g", order: 3),
        .init(id: "h", parent: "g", order: 1), .init(id: "x", parent: "gone", order: 4),
    ])
}

private typealias Spot = SessionTree.Spot

@Test func moveUnderPutsItLastOfItsNewSiblings() {
    #expect(sample().spots("e", under: "a") == ["e": Spot(parent: "a", order: 3)])
    #expect(sample().spots("e", under: "h") == ["e": Spot(parent: "h", order: 1)])
}

@Test func makeRootPutsItRightAfterItsTeam() {
    // Between a (1) and e (2); after the last card, one past it.
    #expect(sample().spots("c", under: nil) == ["c": Spot(parent: nil, order: 1.5)])
    #expect(sample().spots("h", under: nil) == ["h": Spot(parent: nil, order: 3.5)])
    let last = SessionTree([.init(id: "m", order: 1), .init(id: "n", parent: "m", order: 1)])
    #expect(last.spots("n", under: nil) == ["n": Spot(parent: nil, order: 2)])
}

@Test func moveUnderLeavesWhatCantMove() {
    let tree = sample()
    #expect(tree.spots("b", under: "a") == nil)
    #expect(tree.spots("a", under: nil) == nil)
    #expect(tree.spots("a", under: "c") == nil)
    #expect(tree.spots("a", under: "a") == nil)
    #expect(tree.spots("gone", under: "a") == nil)
}

@Test func aPlaceRenumbersTheNewSiblingsAndKeepsTheirParents() {
    let tree = sample()
    #expect(tree.spots("e", at: SessionPlace(parent: "a", before: "b"))
        == ["d": Spot(parent: "a", order: 1), "e": Spot(parent: "a", order: 2), "b": Spot(parent: "a", order: 3)])
    #expect(tree.spots("d", at: SessionPlace(parent: "a", after: "b"))
        == ["b": Spot(parent: "a", order: 1), "d": Spot(parent: "a", order: 2)])
    // No neighbor: last. A card whose parent is gone keeps it as stored.
    #expect(tree.spots("c", at: SessionPlace(parent: nil))
        == ["a": Spot(parent: nil, order: 1), "e": Spot(parent: nil, order: 2), "g": Spot(parent: nil, order: 3),
            "x": Spot(parent: "gone", order: 4), "c": Spot(parent: nil, order: 5)])
}

@Test func aPlaceLeavesWhatDoesntChangeOrCantMove() {
    let tree = sample()
    #expect(tree.spots("d", at: SessionPlace(parent: "a", before: "b")) == nil)
    #expect(tree.spots("e", at: SessionPlace(parent: nil, after: "a")) == nil)
    #expect(tree.spots("a", at: SessionPlace(parent: "c")) == nil)
    #expect(tree.spots("a", at: SessionPlace(parent: "missing")) == nil)
}

@Test func shiftStepsAmongTheSiblingsShownThenOutOneLevel() {
    let tree = sample()
    let team = ["d", "b"]
    #expect(tree.shift("b", by: -1, among: team, leavingParent: true) == SessionPlace(parent: "a", before: "d"))
    #expect(tree.shift("d", by: 1, among: team, leavingParent: true) == SessionPlace(parent: "a", after: "b"))
    #expect(tree.shift("d", by: -1, among: team, leavingParent: true) == SessionPlace(parent: nil, before: "a"))
    #expect(tree.shift("c", by: 1, among: ["c"], leavingParent: true) == SessionPlace(parent: "a", after: "b"))
    // A held key stays among them; a card at an edge has nowhere out; one not shown doesn't move.
    #expect(tree.shift("d", by: -1, among: team, leavingParent: false) == nil)
    #expect(tree.shift("a", by: -1, among: ["a", "e", "g"], leavingParent: true) == nil)
    #expect(tree.shift("c", by: 1, among: team, leavingParent: true) == nil)
}

@Test func indentGoesUnderTheSiblingBeforeAndOutdentRightAfterTheParent() {
    let tree = sample()
    #expect(tree.indent("b", among: ["d", "b"]) == SessionPlace(parent: "d"))
    #expect(tree.indent("d", among: ["d", "b"]) == nil)
    #expect(tree.indent("c", among: ["d", "b"]) == nil)
    #expect(tree.outdent("c") == SessionPlace(parent: "a", after: "b"))
    #expect(tree.outdent("b") == SessionPlace(parent: nil, after: "a"))
    #expect(tree.outdent("a") == nil)
}

/// Five cards on three columns: p q r, s t.
@Test func aCardMovesOnScreenToItsNeighborsPlace() {
    let cards = ["p", "q", "r", "s", "t"]
    func place(_ move: SessionMove, _ id: String) -> SessionPlace? { move.place(id, among: cards, columns: 3) }
    #expect(place(.right, "p") == SessionPlace(parent: nil, after: "q"))
    #expect(place(.left, "q") == SessionPlace(parent: nil, before: "p"))
    #expect(place(.up, "s") == SessionPlace(parent: nil, before: "p"))
    #expect(place(.down, "p") == SessionPlace(parent: nil, after: "s"))
    // From the row before a short last row, down goes last.
    #expect(place(.down, "r") == SessionPlace(parent: nil, after: "t"))
    #expect(place(.left, "p") == nil && place(.right, "r") == nil && place(.right, "t") == nil)
    #expect(place(.up, "q") == nil && place(.down, "s") == nil && place(.down, "z") == nil)
    #expect(SessionMove.down.place("p", among: ["p"], columns: 0) == nil)
}
