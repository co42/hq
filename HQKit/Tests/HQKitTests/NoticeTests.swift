import Foundation
import Testing
@testable import HQKit

private let start = Date(timeIntervalSince1970: 1_000_000)

@Test func aSessionsUnreadPingTakesItsNewWords() {
    var store = NoticeStore()
    let first = store.ping("Tests pass", source: "s1", links: ["task:12"], now: start)
    let again = store.ping("Ready to merge", source: "s1", links: ["github:https://github.com/a/b/pull/1", "task:12"], now: start + 60)
    #expect(store.notices.count == 1 && again.id == first.id && again.count == 2 && again.at == start + 60)
    #expect(again.text == "Ready to merge" && again.replaced == ["Tests pass"])
    #expect(again.links == ["github:https://github.com/a/b/pull/1", "task:12"])
    // The same words again replace nothing.
    #expect(store.ping("Ready to merge", source: "s1", links: [], now: start + 90).replaced == ["Tests pass"])
    // Another session's, a read one's and one with no session: a row of their own.
    _ = store.ping("Other", source: "s2", links: [], now: start)
    store.notices[0].readAt = start + 100
    _ = store.ping("After it was read", source: "s1", links: [], now: start + 120)
    _ = store.ping("From hq", source: nil, links: [], now: start)
    _ = store.ping("From hq", source: nil, links: [], now: start)
    #expect(store.notices.count == 5)
}

@Test func aPingKeepsItsLastNineTexts() {
    var store = NoticeStore()
    for n in 0...12 { _ = store.ping("Step \(n)", source: "s1", links: [], now: start + Double(n)) }
    let row = store.notices[0]
    #expect(row.count == 13 && row.text == "Step 12" && row.replaced?.count == NoticeStore.replacedKept && row.replaced?.first == "Step 11")
}

@Test func dueRemindersComeBackAtTheirTime() {
    let due = start + 60
    var store = NoticeStore(notices: [
        Notice(kind: .reminder, text: "Check the canary", at: start, readAt: start + 10, dueAt: due),
        Notice(kind: .reminder, text: "Later", at: start, dueAt: start + 3600),
    ])
    #expect(store.fireDue(now: start + 30).isEmpty)
    #expect(!store.notices[0].unread(now: start + 30))
    let fired = store.fireDue(now: start + 90)
    #expect(fired.map(\.text) == ["Check the canary"])
    #expect(store.notices[0].dueAt == nil && store.notices[0].at == due && store.notices[0].unread(now: start + 90))
    #expect(store.notices[1].dueAt == start + 3600 && !store.notices[1].unread(now: start + 90))
    #expect(!store.notices[0].isUnreadPing(now: start + 90))
}

@Test func aRowThatDoesntReadCostsThatRowOnly() throws {
    let json = #"{"bellSeenAt": 0, "notices": [{"kind": "session", "text": "Hi", "at": 10}, {"kind": "carrier-pigeon", "text": "?", "at": 10}, {"text": "no kind"}]}"#
    let store = try JSONDecoder().decode(NoticeStore.self, from: Data(json.utf8))
    #expect(store.notices.map(\.text) == ["Hi"] && store.dropped == 2 && store.notices[0].count == 1 && store.notices[0].links.isEmpty)
    #expect(store.waitsSeenAt == Date(timeIntervalSinceReferenceDate: 0) && store.githubEvents.isEmpty)
    #expect(try JSONDecoder().decode(NoticeStore.self, from: Data("{}".utf8)).notices.isEmpty)
}
