import Testing
@testable import HQKit

/// Goal 1: 2 (done), 3 (doing), 4 (blocked by 3), 5 (after 4), 6 (Blocked), 7 (blocked by 2, done: holds nothing).
/// 8 has 9 (blocked by 6) and 10.
private func story() -> TaskFlow {
    TaskFlow([
        .init(id: 1, doing: true),
        .init(id: 2, parent: 1, done: true),
        .init(id: 3, parent: 1, doing: true),
        .init(id: 4, parent: 1, blockedBy: [3]),
        .init(id: 5, parent: 1, after: [4]),
        .init(id: 6, parent: 1, blocked: true),
        .init(id: 7, parent: 1, blockedBy: [2]),
        .init(id: 8, parent: 1),
        .init(id: 9, parent: 8, blockedBy: [6]),
        .init(id: 10, parent: 8),
    ])
}

@Test func flowStatesFollowTheLinks() {
    let flow = story()
    #expect(flow.state(2) == .done)
    #expect(flow.state(3) == .doing)
    #expect(flow.state(4) == .blockedBy)
    #expect(flow.state(5) == .waiting)
    #expect(flow.state(6) == .blocked)
    #expect(flow.state(7) == .ready)
    #expect(flow.state(9) == .blockedBy)
    #expect(flow.openBlockers(4) == [3])
    #expect(flow.openBlockers(7).isEmpty)
    #expect(flow.openBefore(5) == [4])
}

@Test func flowBlockedWinsOverDoing() {
    let flow = TaskFlow([.init(id: 1, doing: true, blocked: true), .init(id: 2, doing: true, blockedBy: [3]), .init(id: 3)])
    #expect(flow.state(1) == .blocked)
    #expect(flow.state(2) == .blockedBy)
}

@Test func flowLinkToAMissingTaskHoldsNothing() {
    let flow = TaskFlow([.init(id: 1, blockedBy: [99], after: [98])])
    #expect(flow.state(1) == .ready)
}

@Test func flowTallyCountsEverythingUnderIt() {
    let flow = story()
    let tally = flow.tally(of: 1)
    // 8 counts as ready beside its subtasks; 1 never counts itself.
    #expect(tally == TaskFlow.Tally(done: 1, doing: 1, blocked: 3, ready: 3, waiting: 1))
    #expect(tally.total == 9 && tally.rest == 4)
    #expect(flow.tally(of: 8) == TaskFlow.Tally(blocked: 1, ready: 1))
    #expect(flow.tally(of: 10) == TaskFlow.Tally())
}

@Test func flowListsTheTasksBlockedUnderIt() {
    let flow = story()
    // 4 blocked by 3, 6 Blocked, 9 blocked by 6, in outline order; 7's blocker is done.
    #expect(flow.blocked(under: 1) == [4, 6, 9])
    #expect(flow.blocked(under: 8) == [9])
    #expect(flow.blocked(under: 6).isEmpty)
}

@Test func flowFollowsTheOutlineWhenParentsGoInACircle() {
    // Notes edited by hand: 1 under 2, 2 under 1, 3 under 1. The outline puts 1 and 2 at the top, 3 under 1.
    let flow = TaskFlow([.init(id: 1, parent: 2), .init(id: 2, parent: 1), .init(id: 3, parent: 1)])
    #expect(flow.tally(of: 1).total == 1)
    #expect(flow.tally(of: 2).total == 0)
    #expect(flow.holder(3) == nil && flow.state(3) == .ready)
}

@Test func flowBlockedOrDoingKeepsThemAndTheirParents() {
    let flow = story()
    let tree = TaskTree((1...10).map { TaskTree.Node(id: $0, parent: [9, 10].contains($0) ? 8 : $0 == 1 ? nil : 1, order: Double($0)) })
    // 3 doing, 6 Blocked; 4 and 9 only blocked by another task, 2 done, 5 after 4, 7 blocked by a done task, 10 todo.
    #expect(flow.blockedOrDoing(under: 1, in: tree) == [3, 6])
    #expect(flow.blockedOrDoing(under: 8, in: tree).isEmpty)
    // 4 only blocked by 5: it doesn't show; 2 shows on the way to 3.
    let deep = TaskFlow([.init(id: 1), .init(id: 2, parent: 1), .init(id: 3, parent: 2, doing: true), .init(id: 4, parent: 1, blockedBy: [5]), .init(id: 5, parent: 1)])
    let deepTree = TaskTree((1...5).map { TaskTree.Node(id: $0, parent: $0 == 3 ? 2 : $0 == 1 ? nil : 1, order: Double($0)) })
    #expect(deep.blockedOrDoing(under: 1, in: deepTree) == [2, 3])
    // Doing and blocked by another task: still doing; done and Blocked: done.
    let both = TaskFlow([.init(id: 1), .init(id: 2, parent: 1, doing: true, blockedBy: [3]), .init(id: 3, parent: 1), .init(id: 4, parent: 1, done: true, blocked: true)])
    let bothTree = TaskTree((1...4).map { TaskTree.Node(id: $0, parent: $0 == 1 ? nil : 1, order: Double($0)) })
    #expect(both.blockedOrDoing(under: 1, in: bothTree) == [2])
    // Every doing one, however many.
    let many = TaskFlow([.init(id: 1)] + (2...9).map { .init(id: $0, parent: 1, doing: true) })
    let wide = TaskTree([.init(id: 1)] + (2...9).map { .init(id: $0, parent: 1, order: Double($0)) })
    #expect(many.blockedOrDoing(under: 1, in: wide) == Set(2...9))
    // Under a Blocked task, a held one shows only when it's doing.
    let held = TaskFlow([.init(id: 1), .init(id: 2, parent: 1, blocked: true), .init(id: 3, parent: 2), .init(id: 4, parent: 2, doing: true)])
    let heldTree = TaskTree((1...4).map { TaskTree.Node(id: $0, parent: $0 == 1 ? nil : $0 == 2 ? 1 : 2, order: Double($0)) })
    #expect(held.state(3) == .held)
    #expect(held.blockedOrDoing(under: 1, in: heldTree) == [2, 4])
}

@Test func flowRefusesCirclesAndWhatTheTreeSays() {
    let flow = story()
    #expect(flow.refusal(4, .blockedBy, 4) == .itself)
    #expect(flow.refusal(2, .after, 3) == .done)
    #expect(flow.refusal(4, .blockedBy, 3) == .already)
    #expect(flow.refusal(8, .blockedBy, 9) == .partOf)
    #expect(flow.refusal(3, .blockedBy, 4) == .circle)
    #expect(flow.refusal(4, .after, 5) == .circle)
    #expect(flow.refusal(9, .after, 1) == .circle)
    #expect(flow.refusal(10, .after, 9) == nil)
    #expect(flow.dependents(of: 3, .blockedBy) == [4])
    #expect(flow.dependents(of: 4, .after) == [5])
}

// MARK: Held

/// 1 is Blocked: 2 (todo), 3 (doing), 4 (done), 5 has 6 (after 7). 8 is blocked by 9 (open): 10 under it.
/// 11 is blocked by 12 (done): 13 under it is ready.
private func held() -> TaskFlow {
    TaskFlow([
        .init(id: 1, blocked: true),
        .init(id: 2, parent: 1),
        .init(id: 3, parent: 1, doing: true),
        .init(id: 4, parent: 1, done: true),
        .init(id: 5, parent: 1),
        .init(id: 6, parent: 5, after: [7]),
        .init(id: 7),
        .init(id: 8, blockedBy: [9]),
        .init(id: 9),
        .init(id: 10, parent: 8),
        .init(id: 11, blockedBy: [12]),
        .init(id: 12, done: true),
        .init(id: 13, parent: 11),
    ])
}

@Test func flowABlockedTaskHoldsWhatsUnderIt() {
    let flow = held()
    #expect(flow.state(2) == .held)
    #expect(flow.state(6) == .held)
    #expect(flow.state(10) == .held)
    #expect(flow.holder(6) == 1 && flow.holder(10) == 8)
    // Doing stays doing, done stays done; a done blocker holds nothing.
    #expect(flow.state(3) == .doing && flow.state(4) == .done)
    #expect(flow.state(13) == .ready && flow.holder(13) == nil)
    #expect(flow.state(2).isBlocked)
}

@Test func flowHeldTasksCountAsBlockedButAreNotListed() {
    let flow = held()
    let tally = flow.tally(of: 1)
    #expect(tally.ready == 0)
    #expect(tally.blocked == 3 && tally.doing == 1 && tally.done == 1 && tally.total == 5)
    // Held, not blocked themselves: the Blocked task's own reason says it.
    #expect(flow.blocked(under: 1).isEmpty && flow.blocked(under: 8).isEmpty)
}

// MARK: Later

@Test func backlogIsLaterNeverReady() {
    let flow = TaskFlow([
        .init(id: 1, later: true),
        .init(id: 2, parent: 1),
        .init(id: 3, parent: 1, done: true),
        .init(id: 4, parent: 1, blocked: true),
        .init(id: 5),
        .init(id: 6, parent: 5, later: true),
    ])
    #expect(flow.state(1) == .later && flow.state(2) == .later)
    #expect(flow.state(3) == .done && flow.state(4) == .blocked)
    #expect(flow.state(5) == .ready && flow.state(6) == .later)
    #expect(flow.blocked(under: 1) == [4])
}

@Test func backlogStaysApartUnderAnActiveTask() {
    // 1 is active: its backlog subtask 3, and 4 under it, stay out of the total.
    let flow = TaskFlow([
        .init(id: 1, doing: true),
        .init(id: 2, parent: 1, done: true),
        .init(id: 3, parent: 1, later: true),
        .init(id: 4, parent: 3),
        .init(id: 5, parent: 1),
    ])
    #expect(flow.tally(of: 1) == TaskFlow.Tally(done: 1, ready: 1, later: 2))
    #expect(flow.tally(of: 1).total == 2)
}

@Test func backlogCountsAsToDoUnderABacklogTask() {
    // 1 is in the backlog, 6 under it: nothing is apart there, its backlog tasks count as to do.
    let flow = TaskFlow([
        .init(id: 1, later: true),
        .init(id: 2, parent: 1),
        .init(id: 3, parent: 1, done: true),
        .init(id: 4, parent: 1, blocked: true),
        .init(id: 5, parent: 1, later: true),
        .init(id: 6, parent: 1),
        .init(id: 7, parent: 6),
    ])
    #expect(flow.tally(of: 1) == TaskFlow.Tally(done: 1, blocked: 1, ready: 4))
    #expect(flow.tally(of: 6) == TaskFlow.Tally(ready: 1))
}

@Test func flowHoldsAndTalliesDownADeepChain() {
    // 0 Blocked holds the chain under it; only the last is done.
    let deep = TaskFlow([.init(id: 0, blocked: true)] + (1..<200).map { .init(id: $0, parent: $0 - 1, done: $0 == 199) })
    #expect(deep.state(198) == .held && deep.holder(198) == 0)
    #expect(deep.tally(of: 0) == TaskFlow.Tally(done: 1, blocked: 198))
    #expect(deep.tally(of: 197) == TaskFlow.Tally(done: 1, blocked: 1))
    #expect(deep.blocked(under: 0).isEmpty)
}
