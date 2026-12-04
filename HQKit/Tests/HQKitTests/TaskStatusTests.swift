import Foundation
import Testing
@testable import HQKit

// MARK: Titles

@Test("#word in a title becomes a tag", arguments: [
    ("Fix the push #perf", "Fix the push", ["perf"]),
    ("#ux Show progress #chunks #ux", "Show progress", ["ux", "chunks"]),
    ("Merge PR #418 today", "Merge PR #418 today", []),
    ("C# notes", "C# notes", []),
    ("Plain", "Plain", []),
] as [(String, String, [String])])
func titleTags(_ text: String, _ title: String, _ tags: [String]) {
    let split = TitleTags.split(text)
    #expect(split.title == title && split.tags == tags)
}

// MARK: The backlog status

@Test func backlogIsAStatus() {
    #expect(TaskStatus(parsing: "Backlog") == .backlog)
    #expect(TaskStatus(parsing: "review") == .doing)
    #expect(TaskStatus.allCases.first == .backlog)
    #expect([TaskStatus.backlog, .todo, .doing, .done].map(\.next) == [.todo, .doing, .done, .todo])
    #expect(TaskStatus.todo.isOpen && TaskStatus.doing.isOpen && !TaskStatus.backlog.isOpen && !TaskStatus.done.isOpen)
}

@Test func doingTakesBacklogParentsToTodo() {
    let parents: [Int: Int] = [3: 2, 2: 1]
    let statuses: [Int: TaskStatus] = [1: .backlog, 2: .todo, 3: .todo]
    #expect(TaskStatus.backlogAncestors(of: 3, parent: { parents[$0] }, status: { statuses[$0] }) == [1])
    #expect(TaskStatus.backlogAncestors(of: 1, parent: { parents[$0] }, status: { statuses[$0] }).isEmpty)
    // A loop in the parents ends.
    #expect(TaskStatus.backlogAncestors(of: 1, parent: { $0 == 1 ? 2 : 1 }, status: { _ in .backlog }) == [2])
}

@Test func togglesHideBacklogAndDone() {
    let rest = TaskShow()
    #expect(rest.hides(.backlog, openBelow: false) && rest.hides(.backlog, openBelow: true))
    #expect(rest.hides(.done, openBelow: false) && !rest.hides(.done, openBelow: true))
    #expect(!rest.hides(.todo, openBelow: false) && !rest.hides(.doing, openBelow: false))
    let all = TaskShow(backlog: true, done: true)
    #expect(TaskStatus.allCases.allSatisfy { !all.hides($0, openBelow: false) })
}

// MARK: Note dates

/// A date as notes write it reads back as its day and minute, in local time.
@Test(arguments: [
    ("2026-11-04", "2026-11-04", "2026-11-04T00:00"),
    ("2026-11-04T16:20", "2026-11-04", "2026-11-04T16:20"),
    ("2026-11-04 16:20", "2026-11-04", "2026-11-04T16:20"),
    (" 2026-11-04T16:20:59 ", "2026-11-04", "2026-11-04T16:20"),
    ("2026-11-04T16", "2026-11-04", "2026-11-04T00:00"),
] as [(String, String, String)])
func noteDatesRead(_ text: String, _ day: String, _ minute: String) throws {
    let date = try #require(NoteDate.parse(text))
    #expect(NoteDate.day(date) == day && NoteDate.minute(date) == minute)
    #expect(NoteDate.parse(NoteDate.minute(date)) == date)
}

@Test(arguments: ["", "2026-11", "today", "T16:20", "04/11/2026"])
func noteDatesRefuse(_ text: String) {
    #expect(NoteDate.parse(text) == nil)
}
