import Foundation
import Testing
@testable import HQKit
import HQKitTestSupport

// MARK: The poll's items

@Test func githubReviewRequests() throws {
    let snapshot = try GitHubFixture.snapshot()
    #expect(snapshot.viewer == "alex")
    let cdn = try #require(snapshot.items.first { $0.number == 512 })
    #expect(cdn.reviewRequested && !cdn.mine && cdn.review == .required && cdn.checks == .passed && cdn.reference == "static-cdn #512")
    #expect(cdn.waitsForReview)
    let tokio = try #require(snapshot.items.first { $0.number == 430 })
    #expect(tokio.checks == .running && tokio.checkCount == .init(running: 1))
}

/// What happened since the user's review of #233.
enum SinceReview: Sendable { case nothing, newCommit, askedAgain }

/// The user commented after the last commit: quiet until a new commit, or their review asked again.
@Test(arguments: [(SinceReview.nothing, false), (.newCommit, true), (.askedAgain, true)])
func githubWaitsForReviewAfterTheUsersOwn(_ since: SinceReview, _ waits: Bool) throws {
    var shard = try #require(try GitHubFixture.snapshot().items.first { $0.number == 233 })
    let review = try #require(shard.myReviewAt)
    switch since {
    case .nothing: break
    case .newCommit: shard.lastCommitAt = review.addingTimeInterval(60)
    case .askedAgain: shard.reviewRequestedAt = review.addingTimeInterval(600)
    }
    #expect(shard.waitsForReview == waits)
}

@Test func githubReviewAskedAndApproved() throws {
    let items = try GitHubFixture.snapshot().items
    func at(_ time: String) -> Date? { ISO8601DateFormatter().date(from: "2026-11-04T\(time):00Z") }
    // The user's own request, not another user's made later.
    let cdn = try #require(items.first { $0.number == 512 })
    #expect(cdn.reviewRequestedAt == at("13:58") && cdn.myReview == .none && !cdn.approved)
    // A team's request when none is the user's.
    let tokio = try #require(items.first { $0.number == 430 })
    #expect(tokio.reviewRequestedAt == at("15:32"))
    // Approved by the user: approved, though GitHub still requires a review.
    let cache = try #require(items.first { $0.number == 433 })
    #expect(cache.reviewedByMe && cache.review == .required && cache.myReview == .approved && cache.approved)
    #expect(cache.reviewAskedAt == at("09:00"))
    let shard = try #require(items.first { $0.number == 233 })
    #expect(shard.myReview == .none && !shard.approved)
}

@Test func githubOwnPullRequests() throws {
    let items = try GitHubFixture.snapshot().items
    let approved = try #require(items.first { $0.number == 418 })
    #expect(approved.mine && approved.review == .approved && approved.reviewers == ["noor"] && approved.headBranch == "retry-budget")
    #expect(approved.checkCount == .init(passed: 3))
    let changes = try #require(items.first { $0.number == 80 })
    #expect(changes.review == .changesRequested && changes.reviewers == ["theo"])
    let stacked = try #require(items.first { $0.number == 81 })
    #expect(stacked.baseBranch == "pull-bench")
    let draft = try #require(items.first { $0.number == 44 })
    #expect(draft.state == .draft && draft.checks == .running)
    let failing = try #require(items.first { $0.number == 520 })
    #expect(failing.checks == .failed && failing.review == .required)
    let merged = try #require(items.first { $0.number == 405 })
    #expect(merged.state == .merged)
    let issue = try #require(items.first { $0.number == 77 })
    #expect(issue.kind == .issue && issue.state == .open && issue.author == "theo" && issue.body?.contains("99%") == true)
}

@Test func reviewedPullRequestsComeBack() throws {
    let node = prNode(7, repo: "o/r", author: "noor", extra: [
        "state": "OPEN", "isDraft": false, "updatedAt": "2027-01-15T08:00:00Z", "reviewDecision": "APPROVED",
        "latestReviews": ["nodes": [["author": ["login": "alex"], "state": "APPROVED", "submittedAt": "2027-01-15T09:00:00Z"]]],
        "commits": ["nodes": [["commit": ["committedDate": "2027-01-15T07:00:00Z"]]]],
    ])
    let data = try answer(["viewer": ["login": "alex"], "review": ["nodes": []], "mine": ["nodes": []], "reviewed": ["nodes": [node]]])
    let item = try #require(try GitHubQuery.parse([data], linked: []).items.first)
    #expect(item.reviewedByMe && !item.reviewRequested && !item.waitsForReview)
}

/// An approval followed by a comment from the same person: still their approval, named; the comment is their last review.
@Test func githubApprovalThenComment() throws {
    func approvedThenCommented(_ number: Int, author: String, by reviewer: String) throws -> GitHubItem {
        let node = prNode(number, author: author, extra: [
            "state": "OPEN", "reviewDecision": "APPROVED",
            "latestReviews": ["nodes": [["author": ["login": reviewer], "state": "COMMENTED", "submittedAt": "2027-01-15T10:00:00Z"]]],
            "latestOpinionatedReviews": ["nodes": [["author": ["login": reviewer], "state": "APPROVED"]]],
        ])
        return try #require(GitHubQuery.item(node, viewer: "alex"))
    }
    let theirs = try approvedThenCommented(1, author: "alex", by: "christophe")
    #expect(theirs.reviewers == ["christophe"])
    #expect(PRStanding(theirs, dismissedAt: nil).reviewWords == "Approved by christophe")
    let reviewed = try approvedThenCommented(2, author: "noor", by: "alex")
    #expect(reviewed.myReview == .approved && reviewed.myReviewAt == Date(iso: "2027-01-15T10:00:00Z"))
    #expect(PRStanding(reviewed, dismissedAt: nil).reviewWords == "Approved by you")
    #expect(reviewed.activity.map(\.kind) == [.reviewed])
}

// MARK: Checks

/// A PR whose rollup GitHub answers with `runs` and `statuses` counted by state, and its commit's statuses by name: `review`'s
/// state under `name`, beside a passing deploy.
private func checkedPR(_ rollup: String, runs: [String: Int], statuses: [String: Int] = [:], review: String? = nil,
                       named name: String = "team-review") throws -> GitHubItem {
    func counts(_ states: [String: Int]) -> [[String: Any]] { states.map { ["state": $0.key, "count": $0.value] } }
    var commit: [String: Any] = ["statusCheckRollup": ["state": rollup, "contexts": [
        "checkRunCountsByState": counts(runs), "statusContextCountsByState": counts(statuses)]]]
    let named: [[String: Any]] = review.map { [["context": name, "state": $0]] } ?? []
    commit["status"] = ["contexts": named + [["context": "deploy/preview", "state": "SUCCESS"]]]
    let node = prNode(1, repo: "acme/registry", extra: ["commits": ["nodes": [["commit": commit]]]])
    return try #require(GitHubQuery.item(node, viewer: "alex"))
}

@Test func githubReviewCheckLeftOut() throws {
    // Pending only for its review: passed, and the review isn't one of its checks (T-822).
    let waits = try checkedPR("PENDING", runs: ["SUCCESS": 1], statuses: ["PENDING": 1], review: "PENDING")
    #expect(waits.checks == .passed)
    #expect(waits.checkCount == .init(passed: 1))
    #expect(try checkedPR("PENDING", runs: ["SUCCESS": 1, "QUEUED": 1], statuses: ["PENDING": 1], review: "PENDING").checks == .running)
    #expect(try checkedPR("FAILURE", runs: [:], statuses: ["FAILURE": 1], review: "FAILURE").checks == GitHubItem.Checks.none)
    #expect(try checkedPR("PENDING", runs: [:], statuses: ["PENDING": 1], review: "PENDING").checks == GitHubItem.Checks.none)
    // No review check: GitHub's rollup stands.
    #expect(try checkedPR("PENDING", runs: ["SUCCESS": 1], statuses: ["PENDING": 1]).checks == .running)
}

@Test(arguments: ["team-review", "Require-Code-Review", "reviewbot/approval"])
func githubAnyReviewStatusLeftOut(_ name: String) throws {
    // Failing until someone reviews, a status named for a review stands for the review (T-944, T-1065).
    let waits = try checkedPR("FAILURE", runs: ["SUCCESS": 3], statuses: ["FAILURE": 1], review: "FAILURE", named: name)
    #expect(waits.checks == .passed && waits.checkCount == .init(passed: 3))
    #expect(try checkedPR("FAILURE", runs: ["SUCCESS": 2, "FAILURE": 1], statuses: ["FAILURE": 1], review: "FAILURE",
                          named: name).checks == .failed)
}

@Test(arguments: ["deploy/staging", "vercel/preview", "previewer"])
func githubOtherStatusesStayChecks(_ name: String) throws {
    let failing = try checkedPR("FAILURE", runs: ["SUCCESS": 3], statuses: ["FAILURE": 1], review: "FAILURE", named: name)
    #expect(failing.checks == .failed && failing.checkCount == .init(passed: 3, failed: 1))
}

@Test func githubReviewCheckPastThirtyChecks() throws {
    // 92 checks: the review status is past the first 30 contexts, and every check is counted (T-871).
    let many = try checkedPR("PENDING", runs: ["SUCCESS": 89, "SKIPPED": 3], statuses: ["PENDING": 1], review: "PENDING")
    #expect(many.checks == .passed && many.checkCount == .init(passed: 92))
    let failing = try checkedPR("FAILURE", runs: ["SUCCESS": 40, "FAILURE": 2], statuses: ["PENDING": 1], review: "PENDING")
    #expect(failing.checks == .failed && failing.checkCount == .init(passed: 40, failed: 2))
}

// MARK: Answers

@Test func githubErrors() {
    #expect(throws: GitHubQuery.ParseError.github("Bad credentials")) {
        try GitHubQuery.parse([Data(#"{"errors":[{"message":"Bad credentials"}]}"#.utf8)], linked: [])
    }
    // A timed out query answers `"data": null`: GitHub's message, not "not JSON".
    #expect(throws: GitHubQuery.ParseError.github("Timeout")) {
        try GitHubQuery.parse([Data(#"{"data":null,"errors":[{"message":"Timeout"}]}"#.utf8)], linked: [])
    }
}

@Test func githubSplitAnswersReadAsOne() throws {
    let root = try #require(try JSONSerialization.jsonObject(with: GitHubFixture.poll) as? [String: Any])
    let data = try #require(root["data"] as? [String: Any])
    let pieces = [["viewer", "rateLimit", "review"], ["reviewed"], ["mine"], ["r1"], ["r0"]]
    #expect(Set(pieces.joined()) == Set(data.keys))
    let answers = try pieces.map { keys in try answer(data.filter { keys.contains($0.key) }) }
    let split = try GitHubQuery.parse(answers, linked: GitHubFixture.linked, now: GitHubFixture.reference)
    let whole = try GitHubFixture.snapshot()
    #expect(split.viewer == whole.viewer && split.items == whole.items && !split.items.isEmpty)
}

@Test func githubItemsUpdatedTogetherKeepOneOrder() throws {
    let nodes = (1...6).map { prNode($0, repo: "o/r", extra: ["updatedAt": "2027-01-15T08:00:00Z"]) }
    let snapshot = try GitHubQuery.parse([try answer(["viewer": ["login": "alex"], "mine": ["nodes": nodes]])], linked: [])
    #expect(snapshot.items.map(\.number) == [6, 5, 4, 3, 2, 1])
}

// MARK: Links

@Test func githubLinkRules() throws {
    let output = "Creating pull request for retry-budget into main\n\nhttps://github.com/acme/registry/pull/418\nsee https://github.com/acme/registry/pull/418 and https://github.com/acme/image-sync/issues/77."
    #expect(GitHubLinks.urls(in: output) == ["https://github.com/acme/registry/pull/418", "https://github.com/acme/image-sync/issues/77"])
    let approved = try #require(try GitHubFixture.snapshot().items.first { $0.number == 418 })
    #expect(GitHubLinks.matches(approved, branch: "retry-budget", origin: "acme/registry"))
    #expect(GitHubLinks.matches(approved, branch: "retry-budget", origin: "Acme/registry"))
    #expect(!GitHubLinks.matches(approved, branch: "main", origin: "acme/registry"))
    #expect(!GitHubLinks.matches(approved, branch: "retry-budget", origin: "acme/image-sync"))
    let event = HookEvent(json: Data(#"{"hook_event_name":"PostToolUse","session_id":"s","tool_name":"Bash","tool_input":{"command":"gh pr create --fill"},"tool_response":{"stdout":"https:\/\/github.com\/acme\/registry\/pull\/418\n"}}"#.utf8))
    #expect(event?.pullRequests == ["https://github.com/acme/registry/pull/418"])
    let list = HookEvent(json: Data(#"{"hook_event_name":"PostToolUse","session_id":"s","tool_name":"Bash","tool_input":{"command":"gh pr list"},"tool_response":"https://github.com/a/b/pull/1"}"#.utf8))
    #expect(list?.pullRequests == [])
}

// MARK: Stacks

@Test func aStackSitsWhereItsNewestPRWasWithItsBaseOnTop() {
    // Newest first, as Yours lists them: #82 on #81 on #80.
    let items: [GitHubItem] = [.pr(520, repo: "acme/static-cdn", head: "prefetch"), .pr(82, head: "report", base: "cache"),
                               .pr(418, repo: "acme/registry", head: "retry"), .pr(80, head: "bench"), .pr(81, head: "cache", base: "bench")]
    let stacks = GitHubItem.stacks(items)
    #expect(stacks.map { $0.map(\.number) } == [[520], [80, 81, 82], [418]])
    #expect(items[1].stacked(in: stacks[1])?.number == 81)
    #expect(stacks[1][0].stacked(in: stacks[1]) == nil)
}

@Test func onlyTheSameRepositoryStacks() {
    let items: [GitHubItem] = [.pr(2, repo: "acme/a", head: "two", base: "one"), .pr(1, repo: "acme/b", head: "one")]
    #expect(GitHubItem.stacks(items).map { $0.map(\.number) } == [[2], [1]])
}

@Test func twoPRsOnOneBaseFollowItInNumberOrder() {
    let items: [GitHubItem] = [.pr(12, head: "c", base: "a"), .pr(10, head: "a"), .pr(11, head: "b", base: "a"), .pr(13, head: "d", base: "b")]
    #expect(GitHubItem.stacks(items).map { $0.map(\.number) } == [[10, 11, 13, 12]])
}

@Test func aLoopOfBasesLeavesEachPRAlone() {
    let items: [GitHubItem] = [.pr(1, head: "a", base: "b"), .pr(2, head: "b", base: "a"), .pr(3, head: "c")]
    #expect(GitHubItem.stacks(items).map { $0.map(\.number) } == [[1], [2], [3]])
}

/// A comment's first line with words: a blank first line reads the next (T-1094).
@Test(arguments: [
    ("Looks good", "Looks good"),
    ("   \nSecond line\nthird", "Second line"),
    ("\n\n  Indented  \n", "Indented"),
    ("  \n\t\n", nil),
] as [(String, String?)])
func activityFirstLine(_ body: String, _ expected: String?) {
    #expect(GitHubItem.Activity.firstLine(body) == expected)
}
