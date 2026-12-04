import Foundation
import Testing
@testable import HQKit
import HQKitTestSupport

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func urls(_ range: ClosedRange<Int>, repo: String = "a/b") -> [String] {
    range.map { "https://github.com/\(repo)/pull/\($0)" }
}

@Test func githubLinksPastTheLimitAreReadInTurn() {
    // 100 done tasks' links, newest first, all known open.
    let rest = urls(1...100)
    let known = Dictionary(uniqueKeysWithValues: rest.map { ($0, GitHubItem.State.open) })
    let first = GitHubQuery.pick(fresh: [], rest: rest, known: known, asked: [:], now: now)
    #expect(first == Array(rest.prefix(GitHubQuery.linkedLimit)))
    let asked = Dictionary(uniqueKeysWithValues: first.map { ($0, now) })
    let second = GitHubQuery.pick(fresh: [], rest: rest, known: known, asked: asked, now: now + 120)
    #expect(second.count == GitHubQuery.linkedLimit)
    #expect(Set(first).union(second) == Set(rest))
    // The ones never asked come first, newest first.
    #expect(Array(second.prefix(40)) == Array(rest.suffix(40)))
}

@Test func githubLinksThatNeedAFreshStateComeFirst() {
    let fresh = urls(1...50, repo: "o/open")
    let rest = urls(1...30, repo: "o/done")
    var known = Dictionary(uniqueKeysWithValues: (fresh + rest).map { ($0, GitHubItem.State.open) })
    let unknown = "https://github.com/o/new/pull/1"
    let picked = GitHubQuery.pick(fresh: fresh, rest: rest + [unknown], known: known, asked: [:], now: now)
    #expect(picked.count == GitHubQuery.linkedLimit)
    // One never read, then fresh ones, fill all but one request; the last one takes turns among the others.
    #expect(Array(picked.prefix(40)) == [unknown] + Array(fresh.prefix(39)))
    #expect(Array(picked.suffix(20)) == Array(fresh.suffix(11)) + Array(rest.prefix(9)))
    // A merged one isn't asked again within a day, then is.
    known[rest[0]] = .merged
    let asked = [rest[0]: now]
    #expect(!GitHubQuery.pick(fresh: [], rest: rest, known: known, asked: asked, now: now + 3600).contains(rest[0]))
    #expect(GitHubQuery.pick(fresh: [], rest: rest, known: known, asked: asked, now: now + GitHubQuery.finalRecheck).contains(rest[0]))
    // Each link once, also when a task and a session share it.
    #expect(GitHubQuery.pick(fresh: [fresh[0]], rest: [fresh[0]], known: [:], asked: [:], now: now) == [fresh[0]])
}

@Test func githubItemsNotAskedKeepTheirLastAnswer() {
    let a = urls(1...3)
    let previous = GitHubSnapshot(viewer: "alex", items: [.pr(1, state: .merged, at: now), .pr(2, at: now - 60), .pr(3, at: now)], fetchedAt: now - 120)
    var snapshot = GitHubSnapshot(viewer: "alex", items: [.pr(2, state: .closed, at: now)], fetchedAt: now)
    // a[0] wasn't asked; a[2] is no longer linked.
    snapshot.keep([a[0], a[1]], from: previous)
    #expect(snapshot.items.map(\.url) == [a[1], a[0]])
    #expect(snapshot.items.first { $0.url == a[1] }?.state == .closed)
    #expect(snapshot.items.first { $0.url == a[0] }?.state == .merged)
}

@Test func githubPollPaceAndBackOff() {
    #expect(GitHubPoll.delay(onScreen: true, failures: 0, limitedUntil: nil, now: now) == 120)
    #expect(GitHubPoll.delay(onScreen: false, failures: 0, limitedUntil: nil, now: now) == 300)
    #expect(GitHubPoll.delay(onScreen: true, failures: 2, limitedUntil: nil, now: now) == 480)
    #expect(GitHubPoll.delay(onScreen: false, failures: 9, limitedUntil: nil, now: now) == 1_800)
    #expect(GitHubPoll.delay(onScreen: true, failures: 0, limitedUntil: now + 1_000, now: now) == 1_001)
}

@Test func githubIsNotAskedAtEveryReturn() {
    #expect(GitHubPoll.asksOnReturn(lastAttempt: nil, failures: 0, limitedUntil: nil, now: now))
    #expect(!GitHubPoll.asksOnReturn(lastAttempt: now - 10, failures: 0, limitedUntil: nil, now: now))
    #expect(GitHubPoll.asksOnReturn(lastAttempt: now - 61, failures: 0, limitedUntil: nil, now: now))
    // Failing or limited: only the back-off's retry and Refresh ask.
    #expect(!GitHubPoll.asksOnReturn(lastAttempt: now - 600, failures: 1, limitedUntil: nil, now: now))
    #expect(!GitHubPoll.asksOnReturn(lastAttempt: now - 600, failures: 0, limitedUntil: now + 30, now: now))
}

@Test func githubRateLimitHeaders() {
    let reset = now + 1_800
    let spent = ["x-ratelimit-remaining": "12", "x-ratelimit-reset": "\(Int(reset.timeIntervalSince1970))"]
    #expect(GitHubPoll.limitedUntil(status: 200, headers: spent, now: now) == reset)
    #expect(GitHubPoll.limitedUntil(status: 200, headers: ["x-ratelimit-remaining": "4000", "x-ratelimit-reset": "1"], now: now) == nil)
    #expect(GitHubPoll.limitedUntil(status: 403, headers: ["retry-after": "60"], now: now) == now + 60)
    #expect(GitHubPoll.limitedUntil(status: 200, headers: ["retry-after": "60"], now: now) == nil)
}

@Test func githubPollStaysWithinItsBudget() {
    // GitHub charged 2 per search and 1 per batch of 20 linked URLs (2026-12-01).
    let queries = GitHubQuery.queries(linked: urls(1...60))
    #expect(queries.map(GitHubQuery.points) == [2, 2, 2, 1, 1, 1])
    // A poll that finds new failed checks asks their names too: 20 PRs at most, one point (T-870).
    let failing = GitHubQuery.failingQuery(urls(1...30))
    #expect(GitHubQuery.points(failing) == 1)
    #expect((queries + [failing]).map(GitHubQuery.points).reduce(0, +) <= GitHubQuery.pollBudget)
    #expect(GitHubQuery.points(GitHubQuery.changeQuery) == 1)
    #expect((queries + [failing]).allSatisfy { $0.contains("rateLimit { cost }") } && GitHubQuery.changeQuery.contains("rateLimit { cost }"))
}

/// A poll's queries, in order: its three searches by alias, then one batch of linked URLs.
enum PollQuery: Sendable, CaseIterable { case review, reviewed, mine, linked }

/// Which of a poll's queries ask a piece of GraphQL.
@Test(arguments: [
    ("review: search", [PollQuery.review]),
    ("reviewed: search", [.reviewed]),
    ("mine: search", [.mine]),
    ("viewer { login }", [.review]),
    ("user-review-requested:@me", [.review]),
    ("reviewed-by:@me -author:@me", [.reviewed]),
    (#"r0: resource(url: "https://github.com/a/b/pull/1")"#, [.linked]),
    ("rateLimit { cost }", PollQuery.allCases),
    // Every status by name, and the counts of the rest.
    ("status { contexts { context state } }", PollQuery.allCases),
    ("checkRunCountsByState", PollQuery.allCases),
    ("context(name:", []),
    // Comments' text costs GitHub the most (T-872): only the user's own PRs ask it.
    ("bodyText", [.mine]),
    // GitHub refuses a fragment the query doesn't use.
    ("...pr", [.review, .reviewed, .linked]),
    ("fragment pr", [.review, .reviewed, .linked]),
    ("...detail", [.mine]),
    ("fragment detail", [.mine]),
    ("...issue", [.linked]),
    ("fragment issue", [.linked]),
    // A poll sets the change check's baseline: it asks each field the check compares.
    ("updatedAt", PollQuery.allCases),
    ("commit { oid", PollQuery.allCases),
    ("statusCheckRollup { state", PollQuery.allCases),
] as [(String, [PollQuery])])
func githubQueryShape(_ text: String, _ askers: [PollQuery]) throws {
    let queries = GitHubQuery.queries(linked: urls(1...GitHubQuery.linkedPerRequest))
    try #require(queries.count == PollQuery.allCases.count)
    let wrong = zip(PollQuery.allCases, queries).filter { $1.contains(text) != askers.contains($0) }.map(\.0)
    #expect(wrong.isEmpty, "\(wrong)")
}

@Test func githubPollSplitsItsRequests() {
    let urls = urls(1...70)
    let queries = GitHubQuery.queries(linked: urls)
    #expect(queries.count == 3 + 3)
    for query in queries {
        let searches = query.components(separatedBy: "search(").count - 1
        let resources = query.components(separatedBy: "resource(").count - 1
        #expect(searches + resources > 0 && (searches == 0 || resources == 0))
        #expect(searches <= 1 && resources <= GitHubQuery.linkedPerRequest)
    }
    // Every linked URL once, up to the limit, under the alias `parse` reads.
    let all = queries.joined()
    for (index, url) in urls.enumerated() {
        #expect(all.contains("r\(index): resource(url: \"\(url)\")") == (index < GitHubQuery.linkedLimit))
    }
    #expect(GitHubQuery.queries(linked: []).count == 3)
}

@Test func githubFailingChecksNameTheirCIAndJob() throws {
    let snapshot = try GitHubFixture.snapshot()
    let failed = try #require(snapshot.items.first { $0.number == 520 })
    #expect(failed.checks == .failed && failed.headOid == "5200c0ffee")
    // Asked once per commit: a new commit asks again.
    #expect(GitHubQuery.pickFailing(snapshot.items, known: [:]) == [failed.url])
    let found = GitHubQuery.parseFailing(GitHubFixture.failing, urls: GitHubFixture.failingLinked)
    let checks = try #require(found[failed.url])
    #expect(checks.oid == "5200c0ffee")
    // Passed ones and the review check left out; a status is named by the app that set it.
    #expect(checks.checks.map { "\($0.workflow ?? "") · \($0.name)" } == ["CI · test (ubuntu-latest)", "Benchmarks · bench / chunk-bridge", "Vercel · deploy/preview"])
    #expect(GitHubQuery.pickFailing(snapshot.items, known: found).isEmpty)
    var moved = failed
    moved.headOid = "5201"
    #expect(GitHubQuery.pickFailing([moved], known: found) == [failed.url])
}

@Test func githubFailingChecksReadOpenPullRequestsFirst() {
    // After a launch, 25 merged PRs that failed don't hold back the open ones the rows show (T-1030).
    func pr(_ number: Int, _ state: GitHubItem.State) -> GitHubItem {
        var item = GitHubItem.pr(number, repo: "acme/registry", state: state, checks: .failed)
        item.headOid = "oid\(number)"
        return item
    }
    let ended = (1...25).map { pr($0, $0.isMultiple(of: 5) ? .closed : .merged) }
    let items = ended + [pr(100, .open), pr(101, .draft)]
    let picked = GitHubQuery.pickFailing(items, known: [:])
    #expect(picked.count == GitHubQuery.failingPerRequest)
    #expect(Array(picked.prefix(3)) == [items[25].url, items[26].url, items[0].url])
}

@Test func githubThreadsKeepEveryUnreadReasonAndTellWhatWasRead() throws {
    func entry(_ reason: String, _ number: Int, unread: Bool = true) -> [String: Any] {
        ["reason": reason, "unread": unread, "updated_at": "2026-11-04T10:00:00Z",
         "subject": ["url": "https://api.github.com/repos/a/b/pulls/\(number)", "title": "T\(number)"]]
    }
    let data = try JSONSerialization.data(withJSONObject: [entry("author", 1), entry("mention", 2), entry("comment", 3, unread: false)])
    let threads = GitHubThreads.parse(data)
    #expect(threads.map(\.url) == ["https://github.com/a/b/pull/1", "https://github.com/a/b/pull/2"])
    #expect(threads.map(\.asksTheUser) == [false, true])
    let floor = try #require(GitHubQuery.date("2026-11-01T00:00:00Z"))
    #expect(GitHubThreads.read(before: threads, now: [threads[1]], floor: floor) == ["https://github.com/a/b/pull/1"])
    // A thread older than the lookback leaves the list unread: not read.
    #expect(GitHubThreads.read(before: threads, now: [], floor: threads[0].updatedAt).isEmpty)
}

@Test func githubThreadCommentSaysWhoAndItsFirstLine() throws {
    func comment(_ object: [String: Any]) throws -> (author: String, bot: Bool, text: String?, url: String?)? {
        GitHubThreads.comment(try JSONSerialization.data(withJSONObject: object))
    }
    let url = "https://github.com/a/b/pull/1#issuecomment-9"
    let human = try #require(try comment(["user": ["login": "noor", "type": "User"], "body": "\n  Looks good  \nmore", "html_url": url]))
    #expect(human.author == "noor" && !human.bot && human.text == "Looks good" && human.url == url)
    #expect(try comment(["user": ["login": "ci", "type": "Bot"], "body": "Done"])?.bot == true)
    let renovate = try #require(try comment(["user": ["login": "renovate[bot]"], "body": ""]))
    #expect(renovate.bot && renovate.text == nil && renovate.url == nil)
    #expect(try comment(["body": "no author"]) == nil)
    #expect(GitHubThreads.comment(Data("not json".utf8)) == nil)
}

@Test func githubOwnPullRequestKeepsItsDetailWhenAlsoLinked() throws {
    let url = "https://github.com/a/b/pull/1"
    func pr(_ detail: Bool) -> [String: Any] {
        prNode(1, extra: ["comments": ["nodes": [["author": ["login": "noor"], "createdAt": "2026-11-04T10:00:00Z", "url": url,
                                                  "bodyText": detail ? "Looks good" : NSNull()]]]])
    }
    let snapshot = try GitHubQuery.parse([try answer(["viewer": ["login": "alex"], "mine": ["nodes": [pr(true)]], "r0": pr(false)])], linked: [url])
    #expect(snapshot.items.first?.activity.first?.text == "Looks good")
}

@Test func githubChangeSignatureMovesOnlyWithAChange() throws {
    func poll(_ updated: String, _ state: String, order: [Int] = [1, 2]) throws -> Data {
        let nodes = order.map { n -> [String: Any] in
            ["url": "https://github.com/a/b/pull/\(n)", "updatedAt": n == 1 ? updated : "2026-11-04T09:00:00Z",
             "commits": ["nodes": [["commit": ["oid": "abc\(n)", "statusCheckRollup": ["state": n == 1 ? state : "SUCCESS"]]]]]]
        }
        return try answer(["rateLimit": ["cost": 1], "mine": ["nodes": nodes], "review": ["nodes": []]])
    }
    let base = try #require(GitHubQuery.changeSignature([try poll("2026-11-04T10:00:00Z", "PENDING")]))
    #expect(GitHubQuery.changeSignature([try poll("2026-11-04T10:00:00Z", "PENDING", order: [2, 1])]) == base)
    #expect(GitHubQuery.changeSignature([try poll("2026-11-04T10:00:00Z", "SUCCESS")]) != base)
    #expect(GitHubQuery.changeSignature([try poll("2026-11-04T10:05:00Z", "PENDING")]) != base)
    #expect(GitHubQuery.changeSignature([Data(#"{"errors":[]}"#.utf8)]) == nil)
    #expect(GitHubQuery.cost(try poll("2026-11-04T10:00:00Z", "PENDING")) == 1)
}
