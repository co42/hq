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

// MARK: A status change

private func task(_ status: TaskStatus = .todo) -> TaskItem {
    TaskItem(id: 1, title: "Retry budget", status: status, created: .distantPast, modified: .distantPast)
}

@Test func doneEndsBlockedAndKeepsItsFirstDate() {
    let first = Date(timeIntervalSince1970: 1_000), later = Date(timeIntervalSince1970: 2_000)
    var item = task(.doing)
    item.blocked = true
    item.blockedReason = "Waits on infra"
    item.set(status: .done, now: first)
    #expect(item.status == .done && item.done == first && item.doing == nil && !item.blocked && item.blockedReason == nil)
    // Done again: nothing changes, its date stays.
    item.set(status: .done, now: later)
    #expect(item.done == first)
    // A done date read from the note, its status not done yet: kept.
    var read = task()
    read.done = first
    read.set(status: .done, now: later)
    #expect(read.done == first)
}

@Test func doingTakesTheTimeAndLeavingDropsIt() {
    let start = Date(timeIntervalSince1970: 1_000), later = Date(timeIntervalSince1970: 2_000)
    var item = task(.backlog)
    item.set(status: .doing, now: start)
    #expect(item.doing == start && item.done == nil)
    item.set(status: .doing, now: later)
    #expect(item.doing == start)
    item.set(status: .done, now: later)
    #expect(item.doing == nil && item.done == later)
    item.set(status: .backlog, now: later)
    #expect(item.done == nil && item.doing == nil)
}

@Test func everyStatusTakesItsTimeAndOnlyItsOwn() {
    let start = Date(timeIntervalSince1970: 1_000), later = Date(timeIntervalSince1970: 2_000)
    var item = task(.doing)
    item.set(status: .todo, now: start)
    #expect(item.todo == start && item.since == start && item.doing == nil && item.backlog == nil)
    item.set(status: .backlog, now: later)
    #expect(item.backlog == later && item.since == later && item.todo == nil)
    // A key left from another status, as a note edited by hand has, counts for nothing and goes at the next move.
    item.todo = start
    #expect(item.since == later)
    item.set(status: .doing, now: later)
    #expect(item.since == later && item.todo == nil && item.backlog == nil)
    // A new task: stamped at once, though its status didn't change.
    var new = task()
    new.stamp(now: start)
    #expect(new.todo == start && new.since == start)
}

@Test func daysInStatusCountAtMidnightAndFallBackToCreated() throws {
    let calendar = Calendar.current
    let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 9)))
    let lateLastNight = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 23)))
    var item = task(.doing)
    item.doing = lateLastNight
    #expect(item.daysInStatus(at: now)?.days == 1 && item.daysInStatus(at: now)?.fromCreated == false)
    item.doing = nil
    #expect(item.daysInStatus(at: now) == nil, "a doing task HQ didn't see start")
    var old = TaskItem(id: 2, title: "Old", status: .backlog, created: now.addingTimeInterval(-10 * 86_400), modified: now)
    #expect(old.daysInStatus(at: now)?.days == 10 && old.daysInStatus(at: now)?.fromCreated == true)
    old.set(status: .todo, now: now)
    #expect(old.daysInStatus(at: now)?.days == 0 && old.daysInStatus(at: now)?.fromCreated == false)
}

@Test func onlyDoneEndsBlocked() {
    for status in [TaskStatus.backlog, .doing] {
        var item = task()
        item.blocked = true
        item.set(status: status, now: .distantPast)
        #expect(item.blocked, "\(status)")
    }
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
