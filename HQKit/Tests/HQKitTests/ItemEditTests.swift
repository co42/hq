import Foundation
import Testing
@testable import HQKit

private func task(_ id: Int, _ title: String, parent: Int? = nil, order: Double = 0) -> TaskItem {
    TaskItem(id: id, title: title, parent: parent, order: order, created: .distantPast, modified: .distantPast)
}

private func byID(_ tasks: [TaskItem]) -> [Int: TaskItem] {
    Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
}

@Test func editKeepsTheFieldsItChanged() {
    let tasks = [task(1, "One"), task(2, "Two")]
    var edited = byID(tasks)
    edited[1]?.title = "First"
    let edit = ItemEdit(tasks, edited: edited)
    #expect(edit.ids == [1])
    #expect(edit.changes.first?.fields.map(\.name) == ["title"])
    let next = edit.applied(edited, to: tasks)
    #expect(next.map(\.title) == ["First", "Two"])
    #expect(next[0].modified > .distantPast && next[1].modified == .distantPast)
}

@Test func editWithNoChangeIsEmpty() {
    let tasks = [task(1, "One")]
    #expect(ItemEdit(tasks, edited: byID(tasks)).isEmpty)
}

@Test func placeFieldsGoTogether() {
    let tasks = [task(1, "One", parent: nil, order: 1)]
    var edited = byID(tasks)
    edited[1]?.parent = 7
    let edit = ItemEdit(tasks, edited: edited)
    #expect(Set(edit.changes[0].fields.map(\.name)) == ["parent", "order"])
}

@Test func undoPutsBackItsFieldsOnly() {
    let tasks = [task(1, "One")]
    var edited = byID(tasks)
    edited[1]?.title = "First"
    let edit = ItemEdit(tasks, edited: edited)
    var now = edit.applied(edited, to: tasks)
    now[0].body = "Written by a session since"
    var current = byID(now)
    edit.undo(&current)
    #expect(current[1]?.title == "One" && current[1]?.body == "Written by a session since")
}

@Test func undoLeavesItemsAddedOrGoneSince() {
    let tasks = [task(1, "One"), task(2, "Two")]
    var edited = byID(tasks)
    edited[1]?.project = "Old"
    edited[2]?.project = "Old"
    let edit = ItemEdit(tasks, edited: edited)
    var current = byID(edit.applied(edited, to: tasks))
    current[2] = nil
    current[3] = task(3, "Added since")
    edit.undo(&current)
    #expect(current[1]?.project == nil && current[2] == nil && current[3]?.title == "Added since")
}

@Test func noticeEditFields() {
    let notice = Notice(kind: .reminder, text: "Call", at: .distantPast)
    var edited = [notice.id: notice]
    edited[notice.id]?.readAt = .now
    edited[notice.id]?.dueAt = .now
    let edit = ItemEdit([notice], edited: edited)
    #expect(Set(edit.changes[0].fields.map(\.name)) == ["readAt", "dueAt"])
}
